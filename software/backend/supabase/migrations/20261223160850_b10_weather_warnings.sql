-- B10 기상청 특보 연동 (PRD S4, 2026-12-24 승인 초안). 설명은 software/backend/docs/B10_특보.md
-- 폭염·한파 특보가 발효 중일 때 집 안이 위험한 온도이면 온도 알림을 기관 단계(agency)로 올린다.
-- 1. 표: 특보 상태(weather_warnings), 조회 상태(weather_fetch_status), 가구의 특보구역 코드(household_warning_regions)
-- 2. 저장: Edge Function `weather`가 기상청 응답을 통째로 바꿔 넣는다 (save_weather_warnings)
-- 3. 조회 예약: 10분마다 pg_net으로 `weather`를 부른다. 기상청 키는 함수 비밀값에만 있고 DB는 기상청을 직접 부르지 않는다
-- 4. 올림 예약: 1분마다 저장된 특보와 열린 온도 알림을 비교한다
-- 수신 트리거(create_alert_from_record), B4 함수, household_status 뷰는 바꾸지 않는다.
-- 조회나 올림이 실패해도 기기 수신과 보호자 알림 생성은 그대로다. 다만 pg_net은 한 묶음의 요청이 모두 끝나야
-- 다음 묶음을 보내므로, 기상청이 응답하지 않으면 그때 생긴 보호자 푸시가 최대 10초쯤 늦을 수 있다.

-- 1. 표. 앱(anon·authenticated)에는 열지 않는다.

-- 지금 저장된 특보. 응답에 있던 것만 남는다 (사라진 특보는 해제로 본다).
-- 특보 중인지는 올림 함수가 정한다: 발효시각이 지났고, fetched_at이 3시간 안이다.
-- region_code: 기상청 특보구역 코드(L과 숫자 7자리) 또는 시험 코드(TEST와 숫자 4자리).
--   시험 코드의 행은 사람이 넣고 지운다. 조회가 지우지 않으며, 넣은 지 3시간이 지나면 같은 규칙으로 효력이 없어진다.
-- level: advisory 주의보, warning 경보, critical 중대경보. 예비특보와 해제는 저장하지 않는다.
create table public.weather_warnings (
  region_code text not null check (region_code ~ '^(L[0-9]{7}|TEST[0-9]{4})$'),
  kind text not null check (kind in ('heat', 'cold')),
  level text not null check (level in ('advisory', 'warning', 'critical')),
  effective_at timestamptz not null,
  fetched_at timestamptz not null default now(),
  primary key (region_code, kind, level, effective_at)
);

-- 조회 상태. 늘 한 행이다. last_error가 비어 있으면 마지막 조회가 성공했다.
create table public.weather_fetch_status (
  id boolean primary key default true check (id),
  last_attempt_at timestamptz,
  last_success_at timestamptz,
  last_error text
);
insert into public.weather_fetch_status default values;

-- 가구의 특보구역 코드. 운영자가 넣는다. 행이 없으면 온도 알림을 올리지 않는다. 주소는 저장하지 않는다.
-- households는 앱이 표 전체를 읽으므로 열을 더하지 않고 표를 나눈다.
create table public.household_warning_regions (
  household_id uuid primary key references public.households (id) on delete cascade,
  region_code text not null check (region_code ~ '^(L[0-9]{7}|TEST[0-9]{4})$')
);

alter table public.weather_warnings enable row level security;
alter table public.weather_fetch_status enable row level security;
alter table public.household_warning_regions enable row level security;

revoke all on table public.weather_warnings, public.weather_fetch_status, public.household_warning_regions
from public, anon, authenticated, service_role;
grant select, insert, delete on table public.weather_warnings to service_role;
grant select, update on table public.weather_fetch_status to service_role;
grant select, insert, update, delete on table public.household_warning_regions to service_role;


-- 2. 조회 결과 저장. Edge Function `weather`(service_role)만 부른다.
-- 정상 응답일 때만 부른다. 한 트랜잭션에서 저장된 특보를 통째로 바꾸고 성공 시각을 적는다. 시험 코드의 행은 둔다.
-- 빈 배열은 "특보 없음"이다. null이나 배열이 아닌 값은 특보 없음으로 보지 않고 거절한다.
create function public.save_weather_warnings(p_warnings jsonb)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if p_warnings is null or pg_catalog.jsonb_typeof(p_warnings) <> 'array' then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  -- 이 행의 잠금으로 겹친 저장이 차례로 돈다.
  update public.weather_fetch_status s
  set last_attempt_at = pg_catalog.now(), last_success_at = pg_catalog.now(), last_error = null
  where s.id;

  delete from public.weather_warnings w where w.region_code not like 'TEST%';

  insert into public.weather_warnings (region_code, kind, level, effective_at)
  select x.region_code, x.kind, x.level, x.effective_at
  from pg_catalog.jsonb_to_recordset(p_warnings)
    as x (region_code text, kind text, level text, effective_at timestamptz)
  on conflict do nothing;
end;
$$;

revoke all on function public.save_weather_warnings(jsonb) from public, anon, authenticated;
grant execute on function public.save_weather_warnings(jsonb) to service_role;


-- 3. 조회 요청. 주소와 호출 비밀값은 푸시(B6)와 같은 Vault 값(project_url, push_webhook_secret)을 쓴다.
-- 값이 없으면 부르지 않는다. 오류는 이 예약 작업의 실행 기록(cron.job_run_details)에만 남는다.
create function private.request_weather_fetch()
returns void
language plpgsql
set search_path = ''
as $$
declare
  base_url text;
  webhook_secret text;
begin
  select s.decrypted_secret into base_url
  from vault.decrypted_secrets s
  where s.name = 'project_url';

  select s.decrypted_secret into webhook_secret
  from vault.decrypted_secrets s
  where s.name = 'push_webhook_secret';

  if base_url is null or webhook_secret is null then
    return;
  end if;

  perform net.http_post(
    url := pg_catalog.rtrim(base_url, '/') || '/functions/v1/weather',
    headers := pg_catalog.jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || webhook_secret
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 10000
  );
end;
$$;

revoke all on function private.request_weather_fetch() from public;


-- 4. 온도 알림 올림.
-- - 대상: 보호자 단계이고 닫히지 않은 온도 알림. 확인한 알림도 올린다 (확인은 B4의 30분 올림만 멈춘다).
--   시험 모드 알림도 같은 규칙이다.
-- - 특보: 폭염은 고온, 한파는 저온에만 맞춘다. 특보구역이 가구의 코드와 같거나 그 상위 코드
--   (앞 4자리 뒤가 0000, 예: L1100200의 상위는 서울 L1100000)이면 해당한다.
--   마지막으로 읽은 지 3시간(임시값)이 지난 특보는 쓰지 않는다.
-- - 올리지 않음: "온도 정상"(temp_normal) 기록이 있거나, 알림 뒤에 잰 마지막 온도가 정상(15.5℃ 초과, 32.5℃ 미만)이다.
--   알림 뒤에 잰 온도가 없으면(끊김, 센서 오류) 정상으로 보지 않고 올린다.
--   알림 뒤인지는 같은 부팅이면 seq로, 다른 부팅이면 잰 시각으로 정한다. 시각이 없는 기록이 한꺼번에 늦게 와도
--   알림보다 먼저 잰 온도를 뒤에 잰 것으로 보지 않는다.
--   마지막 온도도 같은 부팅에서는 seq가 가장 큰 기록이고, 부팅끼리는 그 기록의 잰 시각으로 고른다.
-- - 특보가 해제돼도 이미 올린 알림은 기관 단계로 둔다.
-- 푸시 트리거는 새 알림에만 돌므로 보호자에게 다시 보내지 않는다.
create function private.escalate_temperature_alerts()
returns void
language sql
set search_path = ''
as $$
  with escalated as (
    update public.alerts a
    set stage = 'agency'
    where a.kind in ('temp_high', 'temp_low')
      and a.stage = 'guardian'
      and a.state <> 'closed'
      and exists (
        select 1
        from public.household_warning_regions g
        join public.weather_warnings w
          on w.region_code in (g.region_code, pg_catalog.left(g.region_code, 4) || '0000')
        where g.household_id = a.household_id
          and w.kind = case a.kind when 'temp_high' then 'heat' else 'cold' end
          and w.effective_at <= pg_catalog.now()
          and w.fetched_at > pg_catalog.now() - interval '3 hours'
      )
      and not exists (
        select 1 from public.alert_actions x where x.alert_id = a.id and x.type = 'temp_normal'
      )
      and not coalesce((
        select b.temp_c > 15.5 and b.temp_c < 32.5
        from (
          -- 알림의 발생 시각. 기기 시각이 범위(B3 record_event_at과 같다)를 벗어나면 받은 시각을 쓴다.
          select case
            when a.occurred_at between a.created_at - interval '72 hours' and a.created_at + interval '5 minutes'
            then a.occurred_at
            else a.created_at
          end as at
        ) raised
        cross join lateral (
          -- 부팅마다 마지막으로 잰 온도
          select distinct on (r.boot_id) r.boot_id, r.seq, r.temp_c, r.received_at, measured.at
          from public.records r
          cross join lateral (select private.device_record_at('env', r) as at) measured
          where r.device_id = a.device_id
            and r.received_at >= raised.at - interval '5 minutes'
            and measured.at is not null
          order by r.boot_id, r.seq desc
        ) b
        where case when b.boot_id = a.boot_id then b.seq > a.seq else b.at > raised.at end
        order by b.at desc, b.received_at desc
        limit 1
      ), false)
    returning a.id
  )
  insert into public.alert_actions (alert_id, actor, type, created_at)
  select e.id, 'system', 'notified_agency', pg_catalog.clock_timestamp()
  from escalated e
$$;

revoke all on function private.escalate_temperature_alerts() from public;

-- 예약 작업. 명령에는 키·토큰을 넣지 않는다 (실행 기록에 남는다).
select cron.schedule('b10-fetch-weather-warnings', '*/10 * * * *', 'select private.request_weather_fetch()');
select cron.schedule('b10-escalate-temperature', '* * * * *', 'select private.escalate_temperature_alerts()');
