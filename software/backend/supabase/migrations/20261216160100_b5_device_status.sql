-- B5 기기 상태와 연결 끊김 (I3 제안 4절, 5절 "다시 연결", PRD D5·S5).
-- 1분 예약 작업(pg_cron)이 원본 기록(records)에서 기기마다 지금 상태를 계산해 device_status에 넣고,
-- 끊긴 구간을 device_offline_spans에 기록하고, offline 알림을 만들고 올리고 다시 연결되면 정리한다.
-- 수신 경로(수신 함수와 records 트리거)는 바꾸지 않는다. 이 작업이 실패해도 수신과 B3 알림에는 영향이 없다.
-- 시각은 모두 서버가 받은 시각(received_at) 기준이다 (I3 7절).
--
-- 끊김 단계 (PRD D5). 기준은 마지막 수신 시각이고, 지금 배정이 그 뒤에 시작했으면 배정 시작이다.
--   10분  device_offline_spans에 끊긴 구간을 연다. 가구 상태(household_status)는 이때부터 offline이다
--   1시간 보호자 단계(guardian) offline 알림. occurred_at은 끊기기 전 마지막 수신 시각이다.
--         기기가 확인 중에 끊겼으면 그 확인의 시작 시각을 check_started_at에 남긴다 (2026.12.17 결정, 확인 중 끊김)
--   6시간 기관 단계(agency)로 올리고 시스템 notified_agency 기록을 남긴다. 사람이 이미 닫은 알림은 올리지 않는다
-- 다시 연결 (2026.12.17 결정)
--   열린 offline 알림(과, 이미 닫혔어도 그 기기의 가장 나중 offline 알림)에 시스템 reconnected 기록을 남긴다.
--   그 시각은 끊긴 뒤 처음 받은 기록의 받은 시각이다. 그 가운데 보호자 단계의 open 알림만 사유 device_issue로 닫고
--   시스템 closed 기록을 남긴다. 기관 단계까지 간 알림과 사람이 처리 중인 알림은 사람이 닫는다.
-- 시험 모드 기기의 알림도 같은 경로로 만든다. test_mode는 device_status.test_mode(마지막 묶음)로 채운다.

-- 기기마다 한 행. 앱은 읽기만 한다. 열의 뜻은 I3 4절.
create table public.device_status (
  device_id text primary key references public.devices (device_id) on delete cascade,
  household_id uuid references public.households (id) on delete set null,
  last_seen_at timestamptz,
  last_motion_at timestamptz,
  temp_c numeric(4,1),
  humidity numeric(4,1),
  env_at timestamptz,
  env_simulated boolean,
  sensor_error_at timestamptz,
  check_started_at timestamptz,
  ask_times timestamptz[] not null default '{}',
  fw text,
  test_mode boolean,
  updated_at timestamptz not null default now(),
  activity_at timestamptz
);

create index device_status_household_id_idx on public.device_status (household_id);

-- 끊긴 구간 (I3 4절 "끊김 기록", 10절 24번). 대시보드 D7 연결 띠가 읽는다.
create table public.device_offline_spans (
  id bigint generated always as identity primary key,
  device_id text not null references public.devices (device_id),
  household_id uuid not null references public.households (id) on delete cascade,
  started_at timestamptz not null,
  ended_at timestamptz,
  test_mode boolean not null,
  created_at timestamptz not null default now(),
  constraint device_offline_spans_range check (ended_at >= started_at)
);

-- 한 기기에 열린 구간은 하나뿐이다.
create unique index device_offline_spans_open_key on public.device_offline_spans (device_id) where ended_at is null;
create index device_offline_spans_household_started_idx on public.device_offline_spans (household_id, started_at);

-- 같은 끊김에는 offline 알림 하나. 끊긴 채 기기를 옮기면 새 가구에는 새 알림이 생길 수 있다.
create unique index alerts_offline_key on public.alerts (device_id, household_id, occurred_at) where kind = 'offline';

alter table public.device_status enable row level security;
alter table public.device_offline_spans enable row level security;

revoke all on table public.device_status, public.device_offline_spans from public, anon, authenticated, service_role;
revoke all on sequence public.device_offline_spans_id_seq from public, anon, authenticated;

-- 쓰기는 계산 함수(소유자 postgres로 도는 예약 작업)만 한다. 서버 코드(Edge Function)는 읽기만 한다.
grant select on table public.device_status, public.device_offline_spans to authenticated, service_role;

-- 읽기 정책은 이 표의 household_id로 건다 (I3 4절). devices.household_id로 걸면 기기를 옮긴 직후
-- 다음 계산까지 이전 가구에서 계산한 값이 새 가구에 보인다.
create policy "members read device status of their households"
on public.device_status for select to authenticated
using (household_id in (select private.member_household_ids()));

create policy "members read offline spans of their households"
on public.device_offline_spans for select to authenticated
using (household_id in (select private.member_household_ids()));

-- 기기 상태를 계산하고 끊김을 처리한다. 예약 실행과 운영자의 수동 실행이 겹치면 차례로 돈다.
create function private.refresh_device_status()
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_activity_at timestamptz;
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('private.refresh_device_status'));

  -- A1 예약 작업이 마지막으로 성공한 시각 (I3 4절 activity_at). 실행 기록이 없으면(7일 정리 뒤 등) 이전 값을 둔다.
  -- A1의 스키마와 예약 작업 정의는 바꾸지 않는다.
  select d.end_time
  into v_activity_at
  from cron.job_run_details d
  where d.jobid in (select j.jobid from cron.job j where j.jobname = 'a1-refresh-hourly-activity')
    and d.status = 'succeeded'
  order by d.runid desc
  limit 1;

  -- 1. 기기 상태
  with current_device as (
    -- 기기, 지금 배정(valid_to가 빈 구간), 마지막으로 받은 기록(받은 시각이 같으면 seq가 큰 것)
    select d.device_id, a.household_id, a.valid_from, l.received_at, l.boot_id, l.fw, l.test_mode
    from public.devices d
    left join public.device_assignments a on a.device_id = d.device_id and a.valid_to is null
    left join lateral (
      select r.received_at, r.boot_id, r.fw, r.test_mode
      from public.records r
      where r.device_id = d.device_id
      order by r.received_at desc, r.seq desc
      limit 1
    ) l on true
  ),
  checking as (
    -- 지금 부팅에서 마지막 상태 기록. check_started이고 지금 배정 뒤에 생겼으면 확인 중이다.
    select c.device_id, k.seq,
      case when k.name = 'check_started' and k.at >= c.valid_from then k.at end as started_at
    from current_device c
    cross join lateral (
      select r.name, r.seq, coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) as at
      from public.records r
      where r.device_id = c.device_id
        and r.boot_id = c.boot_id
        and r.type = 'event'
        and r.name in ('check_started', 'check_ok', 'check_ok_late', 'check_no_response', 'button', 'emergency', 'alert_closed')
      order by r.seq desc
      limit 1
    ) k
    where c.household_id is not null
  ),
  sensor as (
    -- 마지막 env 뒤에 온 sht31_error 가운데 첫 기록 (I3 4절 "센서 오류"). 앞뒤는 받은 시각, 같으면 seq로 정한다.
    -- 지금 배정 뒤에 생긴 기록만 본다. 시험 모드 기록도 넣는다.
    select c.device_id, e.at
    from current_device c
    left join lateral (
      select r.received_at, r.seq
      from public.records r
      where r.device_id = c.device_id
        and r.received_at >= c.valid_from - interval '5 minutes'
        and r.type = 'env'
        and coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) >= c.valid_from
      order by r.received_at desc, r.seq desc
      limit 1
    ) v on true
    cross join lateral (
      select coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) as at
      from public.records r
      where r.device_id = c.device_id
        and r.received_at >= coalesce(v.received_at, c.valid_from - interval '5 minutes')
        and (v.received_at is null or (r.received_at, r.seq) > (v.received_at, v.seq))
        and r.type = 'event'
        and r.name = 'sht31_error'
        and coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) >= c.valid_from
      order by r.received_at, r.seq
      limit 1
    ) e
    where c.household_id is not null
  )
  insert into public.device_status as s (
    device_id, household_id, last_seen_at, last_motion_at, temp_c, humidity, env_at, env_simulated,
    sensor_error_at, check_started_at, ask_times, fw, test_mode, updated_at, activity_at
  )
  select c.device_id, c.household_id, c.received_at, m.at, e.temp_c, e.humidity, e.at, e.simulated,
    se.at, k.started_at,
    case when k.started_at is null then '{}'::timestamptz[] else array(
      select coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at)
      from public.records r
      where r.device_id = c.device_id
        and r.boot_id = c.boot_id
        and r.seq > k.seq
        and r.type = 'event'
        and r.name = 'check_ask'
      order by r.seq
    ) end,
    c.fw, c.test_mode, pg_catalog.now(), v_activity_at
  from current_device c
  left join lateral private.latest_device_record(c.device_id, 'motion', c.valid_from) m on c.household_id is not null
  left join lateral private.latest_device_record(c.device_id, 'env', c.valid_from) e on c.household_id is not null
  left join checking k on k.device_id = c.device_id
  left join sensor se on se.device_id = c.device_id
  on conflict (device_id) do update set
    household_id = excluded.household_id,
    last_seen_at = excluded.last_seen_at,
    last_motion_at = excluded.last_motion_at,
    temp_c = excluded.temp_c,
    humidity = excluded.humidity,
    env_at = excluded.env_at,
    env_simulated = excluded.env_simulated,
    sensor_error_at = excluded.sensor_error_at,
    check_started_at = excluded.check_started_at,
    ask_times = excluded.ask_times,
    fw = excluded.fw,
    test_mode = excluded.test_mode,
    updated_at = excluded.updated_at,
    activity_at = coalesce(excluded.activity_at, s.activity_at);

  -- 2. 끊긴 구간 닫기: 구간 시작 뒤에 받은 첫 기록의 받은 시각, 또는 구간의 배정이 끝난 시각 가운데 이른 것.
  --    다시 연결된 뒤 큐에서 온 기록의 발생 시각은 보지 않는다 (받은 시각 기준).
  update public.device_offline_spans p
  set ended_at = x.ended_at
  from (
    select o.id, least(
      (
        select pg_catalog.min(r.received_at)
        from public.records r
        where r.device_id = o.device_id
          and r.received_at > o.started_at
      ),
      (
        select a.valid_to
        from public.device_assignments a
        where a.device_id = o.device_id
          and a.household_id = o.household_id
          and a.valid_from <= o.started_at
          and a.valid_to is not null
          and o.started_at <= a.valid_to
        order by a.valid_from desc
        limit 1
      )
    ) as ended_at
    from public.device_offline_spans o
    where o.ended_at is null
  ) x
  where p.id = x.id
    and x.ended_at is not null;

  -- 3. 끊긴 구간 열기 (10분). 지금 배정이 없거나 기록을 한 번도 받지 않은 기기는 열지 않는다.
  insert into public.device_offline_spans (device_id, household_id, started_at, test_mode)
  select s.device_id, s.household_id, greatest(s.last_seen_at, a.valid_from), s.test_mode
  from public.device_status s
  join public.device_assignments a on a.device_id = s.device_id and a.valid_to is null
  where s.household_id is not null
    and s.last_seen_at is not null
    and greatest(s.last_seen_at, a.valid_from) < pg_catalog.now() - interval '10 minutes'
  on conflict (device_id) where ended_at is null do nothing;

  -- 4. 다시 연결. 끊기기 전 마지막 수신(occurred_at) 뒤에 기록을 받은 offline 알림.
  with candidate as (
    select al.id, al.state, al.stage, al.created_at,
      (
        select pg_catalog.min(r.received_at)
        from public.records r
        where r.device_id = al.device_id
          and r.received_at > al.occurred_at
      ) as reconnected_at
    from public.alerts al
    where al.kind = 'offline'
      and al.device_id is not null
      and al.occurred_at is not null
      and (
        al.state <> 'closed'
        or al.id = (
          select l.id
          from public.alerts l
          where l.kind = 'offline'
            and l.device_id = al.device_id
          order by l.created_at desc, l.alert_no desc
          limit 1
        )
      )
      and not exists (
        select 1 from public.alert_actions x where x.alert_id = al.id and x.type = 'reconnected'
      )
  ),
  reconnected as (
    select c.* from candidate c where c.reconnected_at is not null
  ),
  logged as (
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select c.id, 'system', 'reconnected', greatest(c.reconnected_at, c.created_at)
    from reconnected c
  ),
  closed as (
    -- closed_at은 created_at보다 이르면 안 된다 (B3와 같은 방어).
    update public.alerts al
    set state = 'closed', closed_at = greatest(pg_catalog.now(), al.created_at), close_reason = 'device_issue'
    from reconnected c
    where al.id = c.id
      and c.state = 'open'
      and c.stage = 'guardian'
    returning al.id
  )
  insert into public.alert_actions (alert_id, actor, type, created_at)
  select c.id, 'system', 'closed', pg_catalog.clock_timestamp()
  from closed c;

  -- 5. 끊긴 지 1시간: 보호자 단계 offline 알림
  insert into public.alerts (household_id, kind, stage, test_mode, device_id, occurred_at, last_motion_at, check_started_at)
  select s.household_id, 'offline', 'guardian', s.test_mode, s.device_id, s.last_seen_at, s.last_motion_at, s.check_started_at
  from public.device_status s
  join public.device_assignments a on a.device_id = s.device_id and a.valid_to is null
  where s.household_id is not null
    and s.last_seen_at is not null
    and greatest(s.last_seen_at, a.valid_from) < pg_catalog.now() - interval '1 hour'
  on conflict (device_id, household_id, occurred_at) where kind = 'offline' do nothing;

  -- 6. 끊긴 지 6시간: 기관 단계로 올린다. 30분 올림(B4)은 offline 알림에 쓰지 않는다.
  with escalated as (
    update public.alerts al
    set stage = 'agency'
    from public.device_status s
    join public.device_assignments a on a.device_id = s.device_id and a.valid_to is null
    where al.kind = 'offline'
      and al.stage = 'guardian'
      and al.state <> 'closed'
      and al.device_id = s.device_id
      and al.household_id = s.household_id
      and al.occurred_at = s.last_seen_at
      and greatest(s.last_seen_at, a.valid_from) < pg_catalog.now() - interval '6 hours'
    returning al.id
  )
  insert into public.alert_actions (alert_id, actor, type, created_at)
  select e.id, 'system', 'notified_agency', pg_catalog.clock_timestamp()
  from escalated e;
end;
$$;

revoke all on function private.refresh_device_status() from public;

-- 예약 작업. 명령에는 키·토큰을 넣지 않는다 (실행 기록에 남는다).
select cron.schedule('b5-refresh-device-status', '* * * * *', 'select private.refresh_device_status()');
