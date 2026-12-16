-- 가구 상태 뷰(household_status) 시험. 실행: supabase test db --workdir software/backend
-- 기준: I3 제안 3절 (상태 규칙, 대표 알림, 기기 열이 비는 경우, staff_count·sensor_error_at), 10절 11·12·19번.
-- 기기 상태(device_status)는 예약 작업 대신 postgres로 직접 넣는다. 계산 규칙은 b5 시험이 본다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

-- 준비 (postgres 권한)
-- 가구 71 비상 / 72 알림 / 73 끊김 / 74 다시 연결됨 / 75 확인 중 / 76 정상 / 77 기기 없음 / 78 수신 없음 / 79 기기 두 대
-- 보호자 G(가구 71), 담당자 S(가구 71·72), 가구 없는 사용자 N
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000007a1', 'b7-guardian@example.com'),
  ('00000000-0000-0000-0000-0000000007c1', 'b7-staff@example.com'),
  ('00000000-0000-0000-0000-0000000007d1', 'b7-no-household@example.com');
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000007a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000007c1', 'staff'),
  ('00000000-0000-0000-0000-0000000007d1', 'guardian')
on conflict (id) do update set role = excluded.role;

insert into public.households (id, alias, agency_name)
select ('10000000-0000-0000-0000-0000000000' || n)::uuid, '시험 가구 ' || n, '시험 기관'
from generate_series(71, 79) n;

insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000007a1', '10000000-0000-0000-0000-000000000071'),
  ('00000000-0000-0000-0000-0000000007c1', '10000000-0000-0000-0000-000000000071'),
  ('00000000-0000-0000-0000-0000000007c1', '10000000-0000-0000-0000-000000000072');

insert into public.devices (device_id, token_hash, household_id)
select 'b7-dev-' || n, 'test-hash', ('10000000-0000-0000-0000-0000000000' || n)::uuid
from generate_series(71, 79) n
where n <> 77;
insert into public.devices (device_id, token_hash, household_id) values
  ('b7-dev-79b', 'test-hash', '10000000-0000-0000-0000-000000000079');

-- 기기 상태. 기본은 1분 전 수신, 확인 중 아님. 계산 시각 1분 전, A1 성공 2분 전.
insert into public.device_status (device_id, household_id, last_seen_at, last_motion_at, temp_c, humidity, env_at,
  env_simulated, sensor_error_at, check_started_at, ask_times, fw, test_mode, updated_at, activity_at)
select d.device_id, d.household_id,
  case d.device_id
    when 'b7-dev-73' then now() - interval '20 minutes'
    when 'b7-dev-78' then null
    when 'b7-dev-79' then now() - interval '5 minutes'
    else now() - interval '1 minute'
  end,
  now() - interval '30 minutes', 21.5, 40.0, now() - interval '3 minutes', false,
  case when d.device_id = 'b7-dev-76' then now() - interval '4 minutes' end,
  case when d.device_id = 'b7-dev-75' then now() - interval '8 minutes' end,
  case when d.device_id = 'b7-dev-75' then array[now() - interval '5 minutes', now() - interval '3 minutes'] else '{}' end,
  '0.3.0', false, now() - interval '1 minute', now() - interval '2 minutes'
from public.devices d
where d.device_id like 'b7-dev-%';
update public.device_status
set last_motion_at = null, temp_c = null, humidity = null, env_at = null, env_simulated = null, fw = null, test_mode = null
where device_id = 'b7-dev-78';

-- 알림
insert into public.alerts (id, household_id, kind, stage, state, test_mode, created_at, closed_at, close_reason) values
  -- 71: 열린 무응답(먼저 생김)과 비상 → 비상이 대표
  ('70000000-0000-0000-0000-000000000711', '10000000-0000-0000-0000-000000000071', 'no_response', 'guardian', 'open', false, now() - interval '20 minutes', null, null),
  ('70000000-0000-0000-0000-000000000712', '10000000-0000-0000-0000-000000000071', 'emergency', 'agency', 'acknowledged', false, now() - interval '10 minutes', null, null),
  -- 72: 시험 무응답(먼저 생김)과 실제 고온 → 실제 알림이 대표. 닫힌 비상은 세지 않는다
  ('70000000-0000-0000-0000-000000000721', '10000000-0000-0000-0000-000000000072', 'no_response', 'guardian', 'open', true, now() - interval '20 minutes', null, null),
  ('70000000-0000-0000-0000-000000000722', '10000000-0000-0000-0000-000000000072', 'temp_high', 'guardian', 'open', false, now() - interval '10 minutes', null, null),
  ('70000000-0000-0000-0000-000000000723', '10000000-0000-0000-0000-000000000072', 'emergency', 'agency', 'closed', false, now() - interval '30 minutes', now() - interval '25 minutes', 'false_alarm'),
  -- 73: 기관 단계 끊김 알림
  ('70000000-0000-0000-0000-000000000731', '10000000-0000-0000-0000-000000000073', 'offline', 'agency', 'open', false, now() - interval '5 minutes', null, null),
  -- 74: 다시 연결된 뒤 사람이 처리 중인 끊김 알림
  ('70000000-0000-0000-0000-000000000741', '10000000-0000-0000-0000-000000000074', 'offline', 'guardian', 'acknowledged', false, now() - interval '2 hours', null, null),
  -- 76: 닫힌 알림만
  ('70000000-0000-0000-0000-000000000761', '10000000-0000-0000-0000-000000000076', 'temp_low', 'guardian', 'closed', false, now() - interval '2 hours', now() - interval '1 hour', 'normal');


-- 1. 권한과 모양 (postgres)
select ok(
  (select c.reloptions && array['security_invoker=on', 'security_invoker=true'] from pg_class c where c.oid = 'public.household_status'::regclass),
  'household_status는 security_invoker 뷰다'
);

select results_eq(
  $$
    select right(household_id::text, 2), status, status_rank, open_alert_count, agency_alert_count, staff_count
    from public.household_status where alias like '시험 가구 7%'
    order by household_id
  $$,
  $$
    values ('71', 'emergency', 1, 2, 1, 1), ('72', 'alert', 2, 2, 0, 1), ('73', 'offline', 3, 1, 1, 0),
      ('74', 'normal', 5, 1, 0, 0), ('75', 'checking', 4, 0, 0, 0), ('76', 'normal', 5, 0, 0, 0),
      ('77', 'offline', 3, 0, 0, 0), ('78', 'offline', 3, 0, 0, 0), ('79', 'normal', 5, 0, 0, 0)
  $$,
  '상태 규칙: 비상 > 알림 > 끊김(10분, 기기 없음, 수신 없음) > 확인 중 > 정상. 다시 연결된 뒤 남은 끊김 알림만으로는 끊김이 아니다. 닫힌 알림은 세지 않는다'
);

select results_eq(
  $$
    select right(household_id::text, 2), right(open_alert_id::text, 3), open_alert_kind, open_alert_stage, open_alert_state,
      open_alert_test_mode
    from public.household_status where alias like '시험 가구 7%' and open_alert_id is not null
    order by household_id
  $$,
  $$
    values ('71', '712', 'emergency', 'agency', 'acknowledged', false), ('72', '722', 'temp_high', 'guardian', 'open', false),
      ('73', '731', 'offline', 'agency', 'open', false), ('74', '741', 'offline', 'guardian', 'acknowledged', false)
  $$,
  '대표 알림: 종류 순서(비상 → 무응답·온도 → 끊김), 그 안에서 실제 알림을 먼저 고른다'
);

select results_eq(
  $$
    select device_id, status_at, last_seen_at, check_started_at, ask_count, sensor_error_at
    from public.household_status where household_id = '10000000-0000-0000-0000-000000000075'
  $$,
  $$
    values ('b7-dev-75', now() - interval '2 minutes', now() - interval '1 minute', now() - interval '8 minutes', 2,
      null::timestamptz)
  $$,
  '확인 중: check_started_at과 물어본 횟수, status_at은 계산 시각과 A1 성공 시각 가운데 이른 것'
);

select results_eq(
  $$
    select right(household_id::text, 2), device_id, status_at, last_seen_at, temp_c, ask_count, sensor_error_at
    from public.household_status where household_id in (
      '10000000-0000-0000-0000-000000000076', '10000000-0000-0000-0000-000000000077', '10000000-0000-0000-0000-000000000078')
    order by household_id
  $$,
  $$
    values ('76', 'b7-dev-76', now() - interval '2 minutes', now() - interval '1 minute', 21.5::numeric(4,1), 0,
        now() - interval '4 minutes'),
      ('77', null, null, null, null, null, null),
      ('78', 'b7-dev-78', now() - interval '2 minutes', null, null, null, null)
  $$,
  '기기 열: 정상 기기는 ask_count 0과 센서 오류 시각, 기기 없는 가구는 모두 null, 수신 없는 기기는 device_id와 status_at만'
);

select results_eq(
  $$ select device_id, last_seen_at from public.household_status where household_id = '10000000-0000-0000-0000-000000000079' $$,
  $$ values ('b7-dev-79b', now() - interval '1 minute') $$,
  '기기가 여러 대이면 마지막 수신이 가장 늦은 기기 하나를 쓴다'
);

-- 기기를 옮긴 직후: 새 가구의 device_status 행이 아직 없으면 기기 열이 비고 끊김으로 보인다 (I3 3절)
update public.device_status set household_id = '10000000-0000-0000-0000-000000000072' where device_id = 'b7-dev-76';
select results_eq(
  $$ select device_id, status, status_at, last_seen_at from public.household_status where household_id = '10000000-0000-0000-0000-000000000076' $$,
  $$ values ('b7-dev-76', 'offline', null::timestamptz, null::timestamptz) $$,
  'device_status.household_id가 이 가구가 아니면 그 행을 쓰지 않는다 (옮긴 직후 다음 계산 전)'
);
update public.device_status set household_id = '10000000-0000-0000-0000-000000000076' where device_id = 'b7-dev-76';


-- 2. 읽기 (B2 규칙)
set local role authenticated;

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}';
select results_eq(
  $$ select household_id, status, staff_count, device_id from public.household_status $$,
  $$ values ('10000000-0000-0000-0000-000000000071'::uuid, 'emergency', 1, 'b7-dev-71') $$,
  '보호자: 자기 가구의 행만 읽고, 담당자 수와 기기를 함께 본다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007c1", "role": "authenticated"}';
select results_eq(
  $$ select household_id, status, open_alert_count from public.household_status order by status_rank, agency_alert_count desc $$,
  $$ values ('10000000-0000-0000-0000-000000000071'::uuid, 'emergency', 2), ('10000000-0000-0000-0000-000000000072', 'alert', 2) $$,
  '담당자: 배정된 가구의 행만 읽는다 (정렬은 status_rank, agency_alert_count)'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007d1", "role": "authenticated"}';
select is_empty($$ select household_id from public.household_status $$, '가구 없는 사용자: household_status 0행');

reset role;
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select household_id from public.household_status $$, '42501', null, 'anon: household_status를 읽지 못한다');
reset role;

-- 3. 열 이름 (I3 3절의 표와 같은 순서)
select results_eq(
  $$
    select array_agg(a.attname::text collate "default" order by a.attnum)
    from pg_attribute a
    where a.attrelid = 'public.household_status'::regclass and a.attnum > 0 and not a.attisdropped
  $$,
  $$
    values (array['household_id', 'alias', 'agency_name', 'staff_count', 'status', 'status_rank', 'status_at',
      'open_alert_id', 'open_alert_kind', 'open_alert_stage', 'open_alert_state', 'open_alert_created_at',
      'open_alert_occurred_at', 'open_alert_test_mode', 'open_alert_count', 'agency_alert_count', 'device_id',
      'last_seen_at', 'last_motion_at', 'temp_c', 'humidity', 'env_at', 'env_simulated', 'check_started_at',
      'ask_count', 'sensor_error_at'])
  $$,
  'household_status의 열은 I3 3절(I3 보완 포함)의 표와 같다'
);
select col_type_is('public', 'household_status', 'staff_count', 'integer', 'staff_count는 정수다');

select * from finish();
rollback;
