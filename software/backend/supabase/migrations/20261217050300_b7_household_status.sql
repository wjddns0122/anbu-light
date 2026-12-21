-- 가구 상태 뷰 (I3 제안 3절, B7). 보호자 앱 홈(F3)·가구 고르기와 대시보드 D2·D3·D8이 읽는다.
-- 가구마다 한 행이다. security_invoker로 만들어 호출자의 RLS를 그대로 따른다.
-- 그래서 보호자와 담당자는 자기 가구(담당자는 배정된 가구)의 행만 본다 (B2).
--
-- 상태 규칙 (위에서부터 먼저 맞는 것, PRD 8장 순서 = status_rank)
--   1 emergency  열린 emergency 알림이 있다 (단계 상관없음)
--   2 alert      열린 no_response·temp_high·temp_low 알림이 있다
--   3 offline    기기가 없거나, 수신 기록이 없거나, 마지막 수신이 10분보다 오래되었다 (PRD D5).
--                수신 시각으로만 정한다. 다시 연결된 뒤 남은 offline 알림만으로는 offline이 되지 않는다
--   4 checking   기기가 본인 확인 중이다 (check_started_at이 있다)
--   5 normal     그 밖
-- 시험 알림도 상태를 정한다. 화면은 open_alert_test_mode로 "시험"을 함께 보인다.
-- 대표 알림: 종류(emergency → no_response·temp_high·temp_low → offline), 기관 단계, 실제 알림(시험 아님),
--   먼저 생긴 알림 순서로 하나를 고른다.
-- 기기: 그 가구의 devices 가운데 마지막 수신이 가장 늦은 기기 하나 (수신 없는 기기는 뒤, 같으면 device_id 순서).
--   기기 열은 그 기기의 device_status 가운데 household_id가 이 가구인 행에서 가져온다 (I3 4절 읽기 정책).
create view public.household_status
with (security_invoker = on)
as
select
  h.id as household_id,
  h.alias,
  h.agency_name,
  coalesce(st.staff_count, 0) as staff_count,
  case
    when oa.emergency_count > 0 then 'emergency'
    when oa.alert_count > 0 then 'alert'
    when dv.last_seen_at is null or dv.last_seen_at < pg_catalog.now() - interval '10 minutes' then 'offline'
    when dv.check_started_at is not null then 'checking'
    else 'normal'
  end as status,
  case
    when oa.emergency_count > 0 then 1
    when oa.alert_count > 0 then 2
    when dv.last_seen_at is null or dv.last_seen_at < pg_catalog.now() - interval '10 minutes' then 3
    when dv.check_started_at is not null then 4
    else 5
  end as status_rank,
  least(dv.updated_at, dv.activity_at) as status_at,
  rep.id as open_alert_id,
  rep.kind as open_alert_kind,
  rep.stage as open_alert_stage,
  rep.state as open_alert_state,
  rep.created_at as open_alert_created_at,
  rep.occurred_at as open_alert_occurred_at,
  rep.test_mode as open_alert_test_mode,
  coalesce(oa.open_count, 0) as open_alert_count,
  coalesce(oa.agency_count, 0) as agency_alert_count,
  dv.device_id,
  dv.last_seen_at,
  dv.last_motion_at,
  dv.temp_c,
  dv.humidity,
  dv.env_at,
  dv.env_simulated,
  dv.check_started_at,
  case
    when dv.last_seen_at is null then null
    when dv.check_started_at is not null then pg_catalog.cardinality(dv.ask_times)
    else 0
  end as ask_count,
  dv.sensor_error_at
from public.households h
left join lateral (
  select pg_catalog.count(*)::integer as staff_count
  from public.household_members hm
  join public.members m on m.id = hm.member_id
  where hm.household_id = h.id
    and m.role = 'staff'
) st on true
left join lateral (
  select
    pg_catalog.count(*)::integer as open_count,
    (pg_catalog.count(*) filter (where a.stage = 'agency'))::integer as agency_count,
    (pg_catalog.count(*) filter (where a.kind = 'emergency'))::integer as emergency_count,
    (pg_catalog.count(*) filter (where a.kind in ('no_response', 'temp_high', 'temp_low')))::integer as alert_count
  from public.alerts a
  where a.household_id = h.id
    and a.state <> 'closed'
) oa on true
left join lateral (
  select a.id, a.kind, a.stage, a.state, a.created_at, a.occurred_at, a.test_mode
  from public.alerts a
  where a.household_id = h.id
    and a.state <> 'closed'
  order by
    case a.kind when 'emergency' then 1 when 'offline' then 3 else 2 end,
    (a.stage = 'agency') desc,
    a.test_mode,
    a.created_at,
    a.id
  limit 1
) rep on true
left join lateral (
  select d.device_id, s.last_seen_at, s.last_motion_at, s.temp_c, s.humidity, s.env_at, s.env_simulated,
    s.check_started_at, s.ask_times, s.sensor_error_at, s.updated_at, s.activity_at
  from public.devices d
  left join public.device_status s on s.device_id = d.device_id and s.household_id = h.id
  where d.household_id = h.id
  order by s.last_seen_at desc nulls last, d.device_id
  limit 1
) dv on true;

revoke all on table public.household_status from public, anon, authenticated, service_role;
grant select on table public.household_status to authenticated, service_role;
