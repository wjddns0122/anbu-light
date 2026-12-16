-- B3 보완 (I3 제안 5절, 12절 "이어서" 행).
-- 1. alerts에 화면이 쓰는 열을 더한다: alert_no(짧은 번호), last_motion_at(알림을 만들 때의 마지막 움직임),
--    check_started_at(무응답 알림의 확인 시작 시각).
-- 2. 알림의 가구를 배정 이력 규칙으로 바꾼다 (2026.12.16 결정). 기록이 생긴 시각에 기기가 배정돼 있던 가구다.
--    그 시각에 배정이 없으면 알림을 만들지 않는다. A1 집계(설계 6절)와 같은 규칙이다.
-- 3. 새 비상 알림에 시스템 notified_agency 기록을 남긴다 (기관 단계가 되어 대시보드에 위험으로 보인다).
-- 4. temp_normal로 알림을 자동으로 닫을 때 시스템 closed 기록을 남긴다 (2026.12.16 결정).
-- 시스템이 남기는 처리 기록은 actor = 'system'이고 member_id가 비어 있다.
-- 처리 기록의 created_at은 clock_timestamp()로 넣는다. 한 문장에서 남긴 기록(temp_normal 뒤 closed)이 같은 시각으로 겹치지 않게 한다.

-- 짧은 번호. 번호 방식(전체 순번·가구별 번호 등)은 I3 10절 22번에서 정한다. 그때까지 I3의 안대로 전체 순번이다.
-- identity 열의 시퀀스는 nextval 권한 검사를 거치지 않으므로 앱 역할에 시퀀스 권한을 열지 않는다.
alter table public.alerts
  add column alert_no bigint generated always as identity,
  add column last_motion_at timestamptz,
  add column check_started_at timestamptz,
  add constraint alerts_alert_no_key unique (alert_no);

revoke all on sequence public.alerts_alert_no_seq from public, anon, authenticated;

-- 기기별 최근 기록(마지막 수신, 마지막 움직임·온습도 등)을 받은 시각 순서로 찾을 때 쓴다 (2026.12.17 결정).
-- 기기별 마지막 수신 시각 열은 따로 두지 않고 이 색인으로 찾는다.
create index records_device_received_at_idx on public.records (device_id, received_at);

-- 기록의 발생 시각. t_ms가 [받은 시각 − 72시간, 받은 시각 + 5분] 안일 때만 정하고, 아니면 null이다 (A1 설계 4.2절, I3 4절).
-- 범위를 먼저 확인하므로 극단값에서 to_timestamp가 오류를 내지 않는다.
create function private.record_event_at(p_t_ms bigint, p_received_at timestamptz)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case
    when p_t_ms >= extract(epoch from p_received_at - interval '72 hours') * 1000
     and p_t_ms <= extract(epoch from p_received_at + interval '5 minutes') * 1000
    then pg_catalog.to_timestamp(p_t_ms / 1000.0)
  end
$$;

revoke all on function private.record_event_at(bigint, timestamptz) from public;

-- 아래 latest_device_record가 쓰는 기록의 시각. p_kind에 맞지 않거나 시각을 정할 수 없으면 null이다.
create function private.device_record_at(p_kind text, r public.records)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case
    when p_kind = 'motion' and r.type = 'motion' and r.value = 1 then
      private.record_event_at(r.t_ms, r.received_at)
    when p_kind = 'env' and r.type = 'env'
      and r.temp_c between -40 and 125 and r.humidity between 0 and 100 then
      coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at)
  end
$$;

-- 기기의 기록 가운데 p_kind에 맞고 시각이 [p_from, p_to)인 것 중 시각이 가장 늦은 기록 하나 (I3 4절 계산 규칙).
--   motion        움직임 감지 시작(value 1). 시각은 발생 시각이고, 발생 시각이 없으면 뺀다. 시험 모드 기록도 넣는다
--   env           온습도. 온도 -40~125, 습도 0~100을 벗어난 기록은 건너뛴다. 시각은 발생 시각, 없으면 받은 시각
-- 위 시각은 언제나 [받은 시각 − 72시간, 받은 시각 + 5분] 안이다. 그래서 조건에 맞는 기록 가운데 가장 늦게 받은 기록의
-- 받은 시각 − 72시간 5분보다 먼저 받은 기록은 답이 될 수 없다. 이 성질로 기기의 오래된 기록을 모두 읽지 않는다.
create function private.latest_device_record(
  p_device_id text,
  p_kind text,
  p_from timestamptz,
  p_to timestamptz default null
)
returns table (at timestamptz, temp_c numeric(4,1), humidity numeric(4,1), simulated boolean)
language sql
stable
set search_path = ''
as $$
  select k.at, k.temp_c::numeric(4,1), k.humidity::numeric(4,1), k.simulated
  from (
    select r.received_at
    from public.records r
    cross join lateral (select private.device_record_at(p_kind, r) as at) t
    where r.device_id = p_device_id
      and r.received_at >= p_from - interval '5 minutes'
      and t.at >= p_from
      and (p_to is null or t.at < p_to)
    order by r.received_at desc
    limit 1
  ) newest
  cross join lateral (
    select t.at, r.temp_c, r.humidity, r.simulated, r.received_at, r.seq
    from public.records r
    cross join lateral (select private.device_record_at(p_kind, r) as at) t
    where r.device_id = p_device_id
      and r.received_at >= greatest(p_from - interval '5 minutes', newest.received_at - interval '72 hours 5 minutes')
      and t.at >= p_from
      and (p_to is null or t.at < p_to)
  ) k
  order by k.at desc, k.received_at desc, k.seq desc
  limit 1
$$;

revoke all on function private.device_record_at(text, public.records) from public;
revoke all on function private.latest_device_record(text, text, timestamptz, timestamptz) from public;

-- 알림 트리거는 수신 함수 역할(service_role)로 돈다. 트리거 함수 자체는 실행 권한을 검사하지 않지만,
-- 그 안에서 부르는 private 함수는 schema 사용 권한과 실행 권한을 검사한다. 앱 역할에는 열지 않는다.
grant usage on schema private to service_role;
grant execute on function
  private.record_event_at(bigint, timestamptz),
  private.device_record_at(text, public.records),
  private.latest_device_record(text, text, timestamptz, timestamptz)
to service_role;

-- 사건별 처리 (B3 마이그레이션의 설명에 아래를 더한다)
--   가구      기록이 생긴 시각(발생 시각, 없으면 받은 시각)에 기기가 배정돼 있던 가구 (device_assignments).
--             그 시각에 배정이 없으면 알림을 만들지 않는다
--   새 알림   last_motion_at에 그 배정 구간 안에서 기기의 마지막 움직임 시각을 넣는다.
--             무응답 알림의 check_started_at에는 같은 부팅에서 바로 앞 상태 기록이 check_started일 때 그 시각을 넣는다
--             (발생 시각, 없으면 받은 시각). 사이에 다른 상태 기록이 있으면 비워 둔다
--   emergency 새 비상 알림에 시스템 notified_agency 기록을 남긴다. 다시 온 비상(emergency_repeated)에는 남기지 않는다
--   temp_normal 아무도 처리하지 않은 알림을 닫을 때 시스템 closed 기록을 함께 남긴다
create or replace function private.create_alert_from_record()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  record_at timestamptz := coalesce(private.record_event_at(new.t_ms, new.received_at), new.received_at);
  assignment public.device_assignments%rowtype;
  record_kind text;
  last_emergency public.alerts%rowtype;
  new_alert_id uuid;
  check_record record;
begin
  select a.*
  into assignment
  from public.device_assignments a
  where a.device_id = new.device_id
    and a.valid_from <= record_at
    and (a.valid_to is null or record_at < a.valid_to);

  if assignment.household_id is null then
    return null;
  end if;

  if new.name = 'emergency' then
    select a.*
    into last_emergency
    from public.alerts a
    where a.device_id = new.device_id
      and a.boot_id = new.boot_id
      and a.kind = 'emergency'
      and a.seq < new.seq
    order by a.seq desc
    limit 1;

    if last_emergency.id is not null
      and last_emergency.household_id = assignment.household_id
      and last_emergency.state <> 'closed'
      and not exists (
        select 1
        from public.records r
        where r.device_id = new.device_id
          and r.boot_id = new.boot_id
          and r.seq > last_emergency.seq
          and r.seq < new.seq
          and r.type = 'event'
          and r.name = 'alert_closed'
      )
    then
      insert into public.alert_actions (alert_id, actor, type, created_at)
      values (last_emergency.id, 'system', 'emergency_repeated', pg_catalog.clock_timestamp());
      return null;
    end if;
  end if;

  if new.name in ('emergency', 'check_no_response', 'temp_high', 'temp_low') then
    record_kind := case new.name when 'check_no_response' then 'no_response' else new.name end;

    if record_kind = 'no_response' then
      select r.name, r.t_ms, r.received_at
      into check_record
      from public.records r
      where r.device_id = new.device_id
        and r.boot_id = new.boot_id
        and r.seq < new.seq
        and r.type = 'event'
        and r.name in ('check_started', 'check_ok', 'check_ok_late', 'check_no_response', 'button', 'emergency', 'alert_closed')
      order by r.seq desc
      limit 1;
    end if;

    insert into public.alerts (
      household_id, kind, stage, test_mode, device_id, boot_id, seq, occurred_at, last_motion_at, check_started_at
    )
    values (
      assignment.household_id,
      record_kind,
      case when record_kind = 'emergency' then 'agency' else 'guardian' end,
      new.test_mode,
      new.device_id,
      new.boot_id,
      new.seq,
      -- 0 ~ 9999-12-31T23:59:59.999Z 밖의 값은 시각으로 바꾸지 않는다. 기록 하나 때문에 묶음 전체가 실패하지 않게 한다.
      case when new.t_ms between 0 and 253402300799999 then pg_catalog.to_timestamp(new.t_ms / 1000.0) end,
      (select l.at from private.latest_device_record(new.device_id, 'motion', assignment.valid_from, assignment.valid_to) l),
      case when check_record.name = 'check_started' then
        coalesce(private.record_event_at(check_record.t_ms, check_record.received_at), check_record.received_at)
      end
    )
    on conflict (device_id, boot_id, seq) do nothing
    returning id into new_alert_id;

    if new_alert_id is not null and record_kind = 'emergency' then
      insert into public.alert_actions (alert_id, actor, type, created_at)
      values (new_alert_id, 'system', 'notified_agency', pg_catalog.clock_timestamp());
    end if;

  elsif new.name = 'temp_normal' then
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select a.id, 'system', 'temp_normal', pg_catalog.clock_timestamp()
    from public.alerts a
    where a.device_id = new.device_id
      and a.household_id = assignment.household_id
      and a.kind in ('temp_high', 'temp_low')
      and a.state <> 'closed';

    -- closed_at은 created_at보다 이르면 안 된다. 동시에 들어온 요청에서는 now()(트랜잭션 시작 시각)가 더 이를 수 있다.
    with closed as (
      update public.alerts a
      set state = 'closed', closed_at = greatest(pg_catalog.now(), a.created_at), close_reason = 'normal'
      where a.device_id = new.device_id
        and a.household_id = assignment.household_id
        and a.kind in ('temp_high', 'temp_low')
        and a.state = 'open'
      returning a.id
    )
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select c.id, 'system', 'closed', pg_catalog.clock_timestamp()
    from closed c;

  elsif new.name = 'check_ok_late' then
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select a.id, 'system', 'check_ok_late', pg_catalog.clock_timestamp()
    from public.alerts a
    where a.device_id = new.device_id
      and a.boot_id = new.boot_id
      and a.kind = 'no_response'
      and a.seq = (
        select r.seq
        from public.records r
        where r.device_id = new.device_id
          and r.boot_id = new.boot_id
          and r.seq < new.seq
          and r.type = 'event'
          and r.name in ('check_no_response', 'check_started', 'check_ok', 'check_ok_late', 'button', 'emergency', 'alert_closed')
        order by r.seq desc
        limit 1
      );
  end if;

  return null;
end;
$$;
