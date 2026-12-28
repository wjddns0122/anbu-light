-- 생활 시간 설정(B14) 시험. 실행: supabase test db --workdir software/backend
-- 기준: software/backend/docs/B14_생활_시간_설정.md
-- household_settings 제약과 기본값, update_household_settings(앱), 읽기 정책과 household_settings_effective,
-- ingest_response의 settings(I2), 부재 중 연결 끊김(B5) 알림 멈춤을 본다.
-- 권한 형태(b2_tables·b2_rpc)는 b2_rls.test.sql이 본다. 수신 함수가 settings를 그대로 전하는지는 functions/tests/ingest-test.ts가 본다.
-- 한 트랜잭션 안이라 now()는 끝까지 같은 값이다. 시간이 지난 상태는 시각 열을 now() 기준으로 바꿔 만든다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다. 개수는 이 시험의 가구·기기(b14-)로 좁혀 센다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(88);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 담당자 SA / 가구 B: 보호자 B, 담당자 SB / 가구 없음: 사용자 N
-- 가구 C: 제약 시험용 (구성원 없음) / 가구 D·E·F: 연결 끊김 시험용
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000014a1', 'b14-guardian-a@example.com'),
  ('00000000-0000-0000-0000-0000000014c1', 'b14-staff-a@example.com'),
  ('00000000-0000-0000-0000-0000000014b1', 'b14-guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000014c2', 'b14-staff-b@example.com'),
  ('00000000-0000-0000-0000-0000000014d1', 'b14-no-household@example.com');
-- auth.users 트리거(I3)가 보호자 행을 만든다. 담당자만 역할을 바꾼다.
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000014c1', 'staff'),
  ('00000000-0000-0000-0000-0000000014c2', 'staff')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000014aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000014bb', '시험 가구 B'),
  ('10000000-0000-0000-0000-0000000014cc', '시험 가구 C'),
  ('10000000-0000-0000-0000-0000000014dd', '시험 가구 D'),
  ('10000000-0000-0000-0000-0000000014ee', '시험 가구 E'),
  ('10000000-0000-0000-0000-0000000014ff', '시험 가구 F');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000014a1', '10000000-0000-0000-0000-0000000014aa'),
  ('00000000-0000-0000-0000-0000000014c1', '10000000-0000-0000-0000-0000000014aa'),
  ('00000000-0000-0000-0000-0000000014b1', '10000000-0000-0000-0000-0000000014bb'),
  ('00000000-0000-0000-0000-0000000014c2', '10000000-0000-0000-0000-0000000014bb');
insert into public.devices (device_id, token_hash, household_id) values
  ('b14-dev-a', 'test-hash', '10000000-0000-0000-0000-0000000014aa'),
  ('b14-dev-b', 'test-hash', '10000000-0000-0000-0000-0000000014bb'),
  ('b14-dev-none', 'test-hash', null),
  ('b14-off-d', 'test-hash', '10000000-0000-0000-0000-0000000014dd'),
  ('b14-off-e', 'test-hash', '10000000-0000-0000-0000-0000000014ee'),
  ('b14-off-f', 'test-hash', '10000000-0000-0000-0000-0000000014ff');

-- update_household_settings가 돌려주는 값 (household_settings_effective의 한 행과 같은 키)
create function pg_temp.b14_settings(
  household uuid, night_from time, night_to time, idle integer, away timestamptz, updated_at timestamptz, updated_by uuid
)
returns jsonb
language sql
as $$
  select jsonb_build_object(
    'household_id', household, 'night_from', night_from, 'night_to', night_to, 'idle_limit_min', idle,
    'away_until', away, 'updated_at', updated_at, 'updated_by', updated_by
  )
$$;

-- 바뀐 기록의 before_values·after_values
create function pg_temp.b14_values(night_from time, night_to time, idle integer, away timestamptz)
returns jsonb
language sql
as $$
  select jsonb_build_object('night_from', night_from, 'night_to', night_to, 'idle_limit_min', idle, 'away_until', away)
$$;

-- I2 응답의 settings
create function pg_temp.b14_device(night_from_min integer, night_to_min integer, idle integer, away bigint)
returns jsonb
language sql
as $$
  select jsonb_build_object(
    'night_from_min', night_from_min, 'night_to_min', night_to_min, 'idle_limit_min', idle, 'away_until', away
  )
$$;


-- 1. 표의 기본값과 제약 (postgres, 가구 C)
insert into public.household_settings (household_id) values ('10000000-0000-0000-0000-0000000014cc');
select is(
  (select row(s.night_from, s.night_to, s.idle_limit_min, s.away_until)::text
   from public.household_settings s where s.household_id = '10000000-0000-0000-0000-0000000014cc'),
  (select row(e.night_from, e.night_to, e.idle_limit_min, e.away_until)::text
   from private.household_settings_of(null) e),
  '표의 기본값과 행이 없을 때의 실제 값(household_settings_of)이 같다 (22:00~07:00, 480분, 부재 없음)'
);
select is(
  (select row(e.night_from, e.night_to, e.idle_limit_min, e.away_until, e.updated_at, e.updated_by)::text
   from private.household_settings_of('10000000-0000-0000-0000-0000000014bb') e),
  row(time '22:00', time '07:00', 480::smallint, null::timestamptz, null::timestamptz, null::uuid)::text,
  '행이 없는 가구는 기본값이고 바꾼 시각·사람은 null이다'
);
delete from public.household_settings where household_id = '10000000-0000-0000-0000-0000000014cc';

select throws_ok(
  $$ insert into public.household_settings (household_id, night_from) values ('10000000-0000-0000-0000-0000000014cc', '22:05') $$,
  '23514', null, '제약: 시각은 10분 단위다 (22:05 거절)'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, night_to) values ('10000000-0000-0000-0000-0000000014cc', '07:00:30') $$,
  '23514', null, '제약: 초가 있으면 거절한다'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, night_from, night_to)
     values ('10000000-0000-0000-0000-0000000014cc', '24:00', '07:00') $$,
  '23514', null, '제약: 24:00은 거절한다'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, night_from, night_to)
     values ('10000000-0000-0000-0000-0000000014cc', '23:00', '01:50') $$,
  '23514', null, '제약: 밤 길이 2시간 50분 (자정 넘김) 거절'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, night_from, night_to)
     values ('10000000-0000-0000-0000-0000000014cc', '18:00', '08:10') $$,
  '23514', null, '제약: 밤 길이 14시간 10분 거절'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, night_from, night_to)
     values ('10000000-0000-0000-0000-0000000014cc', '22:00', '22:00') $$,
  '23514', null, '제약: 시작과 끝이 같으면 (0시간) 거절'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, idle_limit_min) values ('10000000-0000-0000-0000-0000000014cc', 300) $$,
  '23514', null, '제약: 확인 시작은 240·360·480·720만'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, away_until, updated_at)
     values ('10000000-0000-0000-0000-0000000014cc', now(), now()) $$,
  '23514', null, '제약: 부재 끝은 저장한 때보다 뒤다'
);
select throws_ok(
  $$ insert into public.household_settings (household_id, away_until, updated_at)
     values ('10000000-0000-0000-0000-0000000014cc', now() + interval '30 days 1 second', now()) $$,
  '23514', null, '제약: 부재 끝은 저장한 때부터 30일 안이다'
);
select lives_ok(
  $$ insert into public.household_settings (household_id, night_from, night_to, idle_limit_min, away_until)
     values ('10000000-0000-0000-0000-0000000014cc', '23:00', '02:00', 240, now() + interval '30 days') $$,
  '제약 경계: 밤 3시간(23:00~02:00)과 30일 부재는 받는다'
);
select lives_ok(
  $$ update public.household_settings set night_from = '18:00', night_to = '08:00', idle_limit_min = 480
     where household_id = '10000000-0000-0000-0000-0000000014cc' $$,
  '제약 경계: 밤 14시간(18:00~08:00)은 받는다 (확인 8시간)'
);
select throws_ok(
  $$ update public.household_settings set night_from = '19:00', night_to = '07:00', idle_limit_min = 720
     where household_id = '10000000-0000-0000-0000-0000000014cc' $$,
  '23514', null, '제약: 밤 12시간 + 확인 12시간은 거절 (밤이 시작할 때 확인이 와서 시작되지 않는다)'
);
select lives_ok(
  $$ update public.household_settings set night_from = '19:10', night_to = '07:00', idle_limit_min = 720
     where household_id = '10000000-0000-0000-0000-0000000014cc' $$,
  '제약 경계: 밤 11시간 50분 + 확인 12시간은 받는다'
);
select lives_ok(
  $$ update public.household_settings set night_from = '01:00', night_to = '08:00', idle_limit_min = 360
     where household_id = '10000000-0000-0000-0000-0000000014cc' $$,
  '제약 경계: 자정을 넘지 않는 밤(01:00~08:00)도 받는다'
);


-- 2. update_household_settings 권한
select ok(
  has_function_privilege('authenticated', 'public.update_household_settings(uuid, time, time, integer, timestamptz)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.update_household_settings(uuid, time, time, integer, timestamptz)', 'EXECUTE'),
  'update_household_settings는 로그인한 앱 사용자만 부른다 (anon 불가)'
);

set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014b1", "role": "authenticated"}';
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null) $$,
  'P0001', 'not_member',
  '보호자 B: 다른 가구 A에는 not_member'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014c2", "role": "authenticated"}';
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null) $$,
  'P0001', 'not_member',
  '담당자 SB: 배정되지 않은 가구 A에는 not_member'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014d1", "role": "authenticated"}';
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null) $$,
  'P0001', 'not_member',
  '가구 없는 사용자 N: not_member'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014a1", "role": "authenticated"}';
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014cc', '23:00', '06:00', 360, null) $$,
  'P0001', 'not_member',
  '보호자 A: 구성원이 없는 가구 C에도 not_member'
);


-- 3. update_household_settings 값 검사 (보호자 A)
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', null, '06:00', 360, null) $$,
  'P0001', 'invalid_input', '시작 시각이 없으면 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', null, null) $$,
  'P0001', 'invalid_input', '확인 시작이 없으면 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '22:05', '06:00', 360, null) $$,
  'P0001', 'invalid_input', '10분 단위가 아니면 invalid_input (22:05)'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '22:00', '06:00:30', 360, null) $$,
  'P0001', 'invalid_input', '초가 있으면 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '24:00', '06:00', 360, null) $$,
  'P0001', 'invalid_input', '24:00은 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '01:50', 360, null) $$,
  'P0001', 'invalid_input', '밤 길이 3시간 미만은 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '18:00', '08:10', 360, null) $$,
  'P0001', 'invalid_input', '밤 길이 14시간 초과는 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '22:00', '22:00', 360, null) $$,
  'P0001', 'invalid_input', '시작과 끝이 같으면 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 300, null) $$,
  'P0001', 'invalid_input', '확인 시작이 240·360·480·720이 아니면 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '19:00', '07:00', 720, null) $$,
  'P0001', 'invalid_input', '밤 12시간 + 확인 12시간은 invalid_input (무응답 확인이 시작되지 않는다)'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '18:00', '08:00', 720, null) $$,
  'P0001', 'invalid_input', '밤 14시간 + 확인 12시간은 invalid_input'
);
select throws_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360,
       now() + interval '30 days 1 second') $$,
  'P0001', 'invalid_input', '부재 끝이 지금부터 30일보다 뒤면 invalid_input'
);
reset role;
select is(
  (select count(*)::int from public.household_settings s where s.household_id = '10000000-0000-0000-0000-0000000014aa')
    + (select count(*)::int from public.household_settings_changes c where c.household_id = '10000000-0000-0000-0000-0000000014aa'),
  0,
  '오류가 난 호출은 설정 행도 바뀐 기록도 만들지 않았다'
);


-- 4. 저장과 바뀐 기록 (가구 A)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014a1", "role": "authenticated"}';
select is(
  public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null),
  pg_temp.b14_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null, now(),
    '00000000-0000-0000-0000-0000000014a1'),
  '보호자 A: 저장하고 저장 뒤 실제 값(바꾼 시각·사람 포함)을 돌려준다'
);
select is(
  public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null),
  pg_temp.b14_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null, now(),
    '00000000-0000-0000-0000-0000000014a1'),
  '같은 값으로 다시 부르면 (재시도) 같은 값을 돌려준다'
);

-- 배정된 담당자도 바꾼다. 부재 끝의 초 아래는 버린다.
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014c1", "role": "authenticated"}';
select is(
  public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360,
    now() + interval '2 days 0.7 seconds'),
  pg_temp.b14_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360,
    date_trunc('second', now() + interval '2 days 0.7 seconds'), now(), '00000000-0000-0000-0000-0000000014c1'),
  '배정된 담당자 SA: 부재를 켜고, 부재 끝은 초 단위로 저장한다'
);

-- 지난 시각으로 부재를 보내면 부재 없음으로 저장한다 (부재 끝내기).
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014a1", "role": "authenticated"}';
select is(
  public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, now() - interval '1 hour')
    -> 'away_until',
  'null'::jsonb,
  '보호자 A: 지난 시각의 부재 끝은 null(부재 없음)로 저장한다'
);
reset role;

select results_eq(
  $$
    select c.changed_by, c.changed_at, c.before_values, c.after_values
    from public.household_settings_changes c
    where c.household_id = '10000000-0000-0000-0000-0000000014aa'
    order by c.id
  $$,
  $$ values
    ('00000000-0000-0000-0000-0000000014a1'::uuid, now(),
      pg_temp.b14_values('22:00', '07:00', 480, null), pg_temp.b14_values('23:00', '06:00', 360, null)),
    ('00000000-0000-0000-0000-0000000014c1'::uuid, now(),
      pg_temp.b14_values('23:00', '06:00', 360, null),
      pg_temp.b14_values('23:00', '06:00', 360, date_trunc('second', now() + interval '2 days 0.7 seconds'))),
    ('00000000-0000-0000-0000-0000000014a1'::uuid, now(),
      pg_temp.b14_values('23:00', '06:00', 360, date_trunc('second', now() + interval '2 days 0.7 seconds')),
      pg_temp.b14_values('23:00', '06:00', 360, null)) $$,
  '바뀐 기록: 값이 바뀐 호출마다 한 행 (처음은 기본값에서). 같은 값 재시도는 남기지 않는다'
);
select is(
  (select row(s.night_from, s.night_to, s.idle_limit_min, s.away_until, s.updated_at, s.updated_by)::text
   from public.household_settings s where s.household_id = '10000000-0000-0000-0000-0000000014aa'),
  row(time '23:00', time '06:00', 360::smallint, null::timestamptz, now(), '00000000-0000-0000-0000-0000000014a1'::uuid)::text,
  '표에는 마지막으로 저장한 값과 바꾼 사람이 있다'
);


-- 5. 읽기 (RLS와 household_settings_effective)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014a1", "role": "authenticated"}';
select set_eq(
  $$ select household_id from public.household_settings $$,
  array['10000000-0000-0000-0000-0000000014aa']::uuid[],
  '보호자 A: household_settings는 가구 A만'
);
select is(
  (select count(*)::int from public.household_settings_changes),
  3,
  '보호자 A: 가구 A의 바뀐 기록 3개를 읽는다'
);
select results_eq(
  $$ select to_jsonb(e) from public.household_settings_effective e $$,
  $$ values (pg_temp.b14_settings('10000000-0000-0000-0000-0000000014aa', '23:00', '06:00', 360, null, now(),
       '00000000-0000-0000-0000-0000000014a1')) $$,
  '보호자 A: household_settings_effective는 가구 A 한 행이고, 열은 update_household_settings가 돌려주는 값과 같다'
);
select throws_ok(
  $$ insert into public.household_settings (household_id) values ('10000000-0000-0000-0000-0000000014bb') $$,
  '42501', null, '보호자 A: 표에 직접 넣지 못한다'
);
select throws_ok(
  $$ update public.household_settings set idle_limit_min = 240 $$,
  '42501', null, '보호자 A: 표를 직접 바꾸지 못한다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014c1", "role": "authenticated"}';
select set_eq(
  $$ select household_id from public.household_settings_effective $$,
  array['10000000-0000-0000-0000-0000000014aa']::uuid[],
  '배정된 담당자 SA: 가구 A의 실제 값을 읽는다'
);
select is(
  (select count(*)::int from public.household_settings_changes),
  3,
  '배정된 담당자 SA: 가구 A의 바뀐 기록을 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014b1", "role": "authenticated"}';
select is_empty(
  $$ select household_id from public.household_settings $$,
  '보호자 B: 가구 B에는 행이 없고, 가구 A의 행은 보이지 않는다'
);
select is_empty(
  $$ select id from public.household_settings_changes $$,
  '보호자 B: 가구 A의 바뀐 기록은 보이지 않는다'
);
select results_eq(
  $$ select household_id, night_from, night_to, idle_limit_min, away_until, updated_at, updated_by
     from public.household_settings_effective $$,
  $$ values ('10000000-0000-0000-0000-0000000014bb'::uuid, time '22:00', time '07:00', 480::smallint,
       null::timestamptz, null::timestamptz, null::uuid) $$,
  '보호자 B: 행이 없는 가구 B는 기본값으로 보인다'
);
select is(
  (select row(e.night_from, e.night_to, e.idle_limit_min)::text
   from private.household_settings_of('10000000-0000-0000-0000-0000000014aa') e),
  row(time '22:00', time '07:00', 480::smallint)::text,
  '보호자 B: household_settings_of에 가구 A를 넣어도 A의 값은 보이지 않는다 (RLS, 기본값만)'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014d1", "role": "authenticated"}';
select is_empty(
  $$ select household_id from public.household_settings_effective $$,
  '가구 없는 사용자 N: household_settings_effective는 0행'
);

set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select household_id from public.household_settings $$, '42501', null, 'anon: household_settings를 읽지 못한다');
select throws_ok($$ select household_id from public.household_settings_effective $$, '42501', null, 'anon: household_settings_effective를 읽지 못한다');
select throws_ok($$ select id from public.household_settings_changes $$, '42501', null, 'anon: household_settings_changes를 읽지 못한다');
reset role;


-- 6. I2 응답의 settings (수신 함수 = service_role)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014a1", "role": "authenticated"}';
-- 가구 A: 23:30~06:10 (자정 넘김), 12시간, 3일 부재
select lives_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014aa', '23:30', '06:10', 720,
       now() + interval '3 days') $$,
  '보호자 A: 자정을 넘는 밤과 부재를 저장한다'
);
reset role;
-- 가구 B: 자정을 넘지 않는 밤 01:00~08:00 (운영자가 넣은 행)
insert into public.household_settings (household_id, night_from, night_to, idle_limit_min)
values ('10000000-0000-0000-0000-0000000014bb', '01:00', '08:00', 240);

set local role service_role;
select is(
  public.ingest_response('b14-dev-a', 1, '{}'::bigint[]) -> 'settings',
  pg_temp.b14_device(1410, 370, 720, extract(epoch from date_trunc('second', now() + interval '3 days'))::bigint),
  '가구 A의 기기: 23:30~06:10은 1410·370분, 확인 시작 720분, 부재 끝은 유닉스 초(정수)'
);
select is(
  jsonb_typeof(public.ingest_response('b14-dev-a', 1, '{}'::bigint[]) -> 'settings' -> 'away_until'),
  'number',
  'away_until은 숫자다 (문자열이 아니다)'
);
select is(
  public.ingest_response('b14-dev-b', 1, '{}'::bigint[]) -> 'settings',
  pg_temp.b14_device(60, 480, 240, null),
  '가구 B의 기기: 자정을 넘지 않는 밤 01:00~08:00은 60·480분, 부재가 없으면 null'
);
select is(
  public.ingest_response('b14-dev-none', 1, '{}'::bigint[]) -> 'settings',
  pg_temp.b14_device(1320, 420, 480, null),
  '가구가 없는 기기: 기본값 (22:00~07:00 = 1320·420분, 480분, null)'
);
select is(
  public.ingest_response('b14-off-e', 1, '{}'::bigint[], 0) -> 'settings',
  pg_temp.b14_device(1320, 420, 480, null),
  '설정 행이 없는 가구의 기기: 기본값 (voice_version과 상관없이 늘 넣는다)'
);
reset role;

-- 부재 끝이 지나면 (저장은 2시간 전, 끝은 1분 전) null을 준다.
update public.household_settings
set updated_at = now() - interval '2 hours', away_until = now() - interval '1 minute'
where household_id = '10000000-0000-0000-0000-0000000014aa';
set local role service_role;
select is(
  public.ingest_response('b14-dev-a', 1, '{}'::bigint[]) -> 'settings',
  pg_temp.b14_device(1410, 370, 720, null),
  '부재 끝이 지나면 away_until은 null이다 (밤·확인 시작은 그대로)'
);
reset role;
select is(
  (select e.away_until from private.household_settings_of('10000000-0000-0000-0000-0000000014aa') e),
  null::timestamptz,
  '지난 부재는 실제 값(household_settings_effective)에서도 null이다'
);


-- 7. 부재 중 연결 끊김 (B5)
-- b14-off-d: 가구 D, 2시간 끊김, 부재 중 / b14-off-e: 가구 E, 2시간 끊김, 집에 계심 (비교)
-- b14-off-f: 가구 F, 7시간 끊김, 부재 전에 생긴 보호자 단계 offline 알림이 있음, 부재 중
update public.device_assignments set valid_from = now() - interval '30 days' where device_id like 'b14-off-%';
insert into public.records (device_id, boot_id, seq, type, name, value, test_mode, fw, received_at, data) values
  ('b14-off-d', 1, 1, 'motion', null, 0, false, '0.7.0', now() - interval '2 hours', '{"seq": 1, "type": "motion"}'),
  ('b14-off-e', 1, 1, 'motion', null, 0, false, '0.7.0', now() - interval '2 hours', '{"seq": 1, "type": "motion"}'),
  ('b14-off-f', 1, 1, 'motion', null, 0, false, '0.7.0', now() - interval '7 hours', '{"seq": 1, "type": "motion"}');
insert into public.alerts (household_id, kind, stage, test_mode, device_id, occurred_at, created_at)
values ('10000000-0000-0000-0000-0000000014ff', 'offline', 'guardian', false, 'b14-off-f',
  now() - interval '7 hours', now() - interval '6 hours');
insert into public.household_settings (household_id, away_until) values
  ('10000000-0000-0000-0000-0000000014dd', now() + interval '1 day'),
  ('10000000-0000-0000-0000-0000000014ff', now() + interval '1 day');

select lives_ok($$ select private.refresh_device_status() $$, '부재 중에도 기기 상태 계산이 돈다');
select results_eq(
  $$
    select a.device_id, a.stage
    from public.alerts a
    where a.kind = 'offline' and a.device_id like 'b14-off-%'
    order by a.device_id
  $$,
  $$ values ('b14-off-e'::text, 'guardian'::text), ('b14-off-f', 'guardian') $$,
  '부재 중인 가구 D에는 offline 알림(보호자 푸시)을 만들지 않고, 집에 계신 가구 E에는 만든다. F의 알림은 기관 단계로 올리지 않는다'
);
select is_empty(
  $$
    select x.id from public.alert_actions x
    join public.alerts a on a.id = x.alert_id
    where a.device_id = 'b14-off-f' and x.type = 'notified_agency'
  $$,
  '부재 중인 가구 F: 기관 단계 알림 기록(notified_agency)이 없다'
);
select results_eq(
  $$
    select h.household_id, h.status, h.open_alert_id is null
    from public.household_status h
    where h.household_id = '10000000-0000-0000-0000-0000000014dd'
  $$,
  $$ values ('10000000-0000-0000-0000-0000000014dd'::uuid, 'offline'::text, true) $$,
  '부재 중인 가구 D의 상태 표시는 그대로 끊김(offline)이다 (알림만 없다)'
);
select is(
  (select count(*)::int from public.device_offline_spans p where p.device_id = 'b14-off-d' and p.ended_at is null),
  1,
  '부재 중에도 끊긴 구간(device_offline_spans)은 기록한다'
);

-- 부재가 끝난 지 1분 (저장은 3시간 전). 끊긴 시간은 부재가 끝난 때부터 센다 (2026-12-27 팀장 결정).
update public.household_settings
set updated_at = now() - interval '3 hours', away_until = now() - interval '1 minute'
where household_id in ('10000000-0000-0000-0000-0000000014dd', '10000000-0000-0000-0000-0000000014ff');
select lives_ok($$ select private.refresh_device_status() $$, '부재가 끝난 지 1분: 기기 상태 계산');
select results_eq(
  $$
    select a.device_id, a.stage
    from public.alerts a
    where a.kind = 'offline' and a.device_id like 'b14-off-%'
    order by a.device_id
  $$,
  $$ values ('b14-off-e'::text, 'guardian'::text), ('b14-off-f', 'guardian') $$,
  '부재가 끝난 지 1분: 2시간 끊긴 D에도 아직 알리지 않고, 7시간 끊긴 F도 기관 단계로 올리지 않는다'
);
select is_empty(
  $$
    select x.id from public.alert_actions x
    join public.alerts a on a.id = x.alert_id
    where a.device_id = 'b14-off-f' and x.type = 'notified_agency'
  $$,
  '부재가 끝난 지 1분: F에 notified_agency가 없다'
);

-- 부재가 끝난 지 61분: D에 보호자 단계 알림. F는 부재 끝부터 6시간이 안 됐다.
update public.household_settings
set away_until = now() - interval '61 minutes'
where household_id in ('10000000-0000-0000-0000-0000000014dd', '10000000-0000-0000-0000-0000000014ff');
select lives_ok($$ select private.refresh_device_status() $$, '부재가 끝난 지 61분: 기기 상태 계산');
select results_eq(
  $$
    select a.device_id, a.stage
    from public.alerts a
    where a.kind = 'offline' and a.device_id like 'b14-off-%'
    order by a.device_id
  $$,
  $$ values ('b14-off-d'::text, 'guardian'::text), ('b14-off-e', 'guardian'), ('b14-off-f', 'guardian') $$,
  '부재가 끝난 지 1시간이 넘으면 아직 끊겨 있는 D에 보호자 단계 알림을 만든다. F는 아직 보호자 단계다'
);

-- F: 부재가 끝난 지 6시간 1분. 기관 단계로 올린다.
update public.household_settings
set updated_at = now() - interval '8 hours', away_until = now() - interval '6 hours 1 minute'
where household_id = '10000000-0000-0000-0000-0000000014ff';
select lives_ok($$ select private.refresh_device_status() $$, '부재가 끝난 지 6시간 1분: 기기 상태 계산');
select results_eq(
  $$
    select a.device_id, a.stage
    from public.alerts a
    where a.kind = 'offline' and a.device_id like 'b14-off-%'
    order by a.device_id
  $$,
  $$ values ('b14-off-d'::text, 'guardian'::text), ('b14-off-e', 'guardian'), ('b14-off-f', 'agency') $$,
  '부재가 끝나고 6시간이 지나면 F의 알림을 기관 단계로 올린다'
);
select is(
  (select count(*)::int from public.alert_actions x
   join public.alerts a on a.id = x.alert_id
   where a.device_id = 'b14-off-f' and x.type = 'notified_agency' and x.actor = 'system'),
  1,
  '부재가 끝난 가구 F: 기관 단계로 올리며 시스템 notified_agency를 남긴다'
);

-- 가구 G: 2시간 끊김, 부재 중. 보호자 A가 앱에서 부재를 일찍 끝낸다.
insert into public.households (id, alias) values ('10000000-0000-0000-0000-0000000014ab', '시험 가구 G');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000014a1', '10000000-0000-0000-0000-0000000014ab');
insert into public.devices (device_id, token_hash, household_id) values
  ('b14-off-g', 'test-hash', '10000000-0000-0000-0000-0000000014ab');
update public.device_assignments set valid_from = now() - interval '30 days' where device_id = 'b14-off-g';
insert into public.records (device_id, boot_id, seq, type, name, value, test_mode, fw, received_at, data) values
  ('b14-off-g', 1, 1, 'motion', null, 0, false, '0.7.0', now() - interval '2 hours', '{"seq": 1, "type": "motion"}');
insert into public.household_settings (household_id, away_until) values
  ('10000000-0000-0000-0000-0000000014ab', now() + interval '1 day');
select lives_ok($$ select private.refresh_device_status() $$, '가구 G 부재 중: 기기 상태 계산');
select is_empty(
  $$ select a.id from public.alerts a where a.device_id = 'b14-off-g' $$,
  '가구 G 부재 중: 알림이 없다'
);

set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014a1", "role": "authenticated"}';
select lives_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014ab', '22:00', '07:00', 480, null) $$,
  '보호자가 부재를 일찍 끝낸다 ("집에 오셨어요")'
);
reset role;
select results_eq(
  $$ select hs.away_until, hs.away_ended_at from public.household_settings hs
     where hs.household_id = '10000000-0000-0000-0000-0000000014ab' $$,
  $$ values (null::timestamptz, now()) $$,
  '일찍 끝내면 away_until을 비우고 끝낸 때를 away_ended_at에 남긴다'
);
select lives_ok($$ select private.refresh_device_status() $$, '부재를 일찍 끝낸 직후: 기기 상태 계산');
select is_empty(
  $$ select a.id from public.alerts a where a.device_id = 'b14-off-g' $$,
  '부재를 일찍 끝낸 직후에는 2시간 끊겨 있어도 알리지 않는다 (끝낸 때부터 센다)'
);

-- 끝 시각이 지나 저절로 끝난 부재(30분 전) 뒤에 다른 값을 바꿔도 끝난 시각을 잃지 않는다.
update public.household_settings
set updated_at = now() - interval '3 hours', away_until = now() - interval '30 minutes', away_ended_at = null
where household_id = '10000000-0000-0000-0000-0000000014ab';
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000014a1", "role": "authenticated"}';
select lives_ok(
  $$ select public.update_household_settings('10000000-0000-0000-0000-0000000014ab', '23:00', '07:00', 480, null) $$,
  '부재가 저절로 끝난 뒤 주무시는 시간을 바꾼다'
);
reset role;
select is(
  (select hs.away_ended_at from public.household_settings hs where hs.household_id = '10000000-0000-0000-0000-0000000014ab'),
  now() - interval '30 minutes',
  '저절로 끝난 부재의 끝 시각을 away_ended_at에 옮겨 둔다'
);
select lives_ok($$ select private.refresh_device_status() $$, '부재가 끝난 지 30분: 기기 상태 계산');
select is_empty(
  $$ select a.id from public.alerts a where a.device_id = 'b14-off-g' $$,
  '부재가 끝난 지 30분: 아직 알리지 않는다'
);
update public.household_settings
set away_ended_at = now() - interval '61 minutes'
where household_id = '10000000-0000-0000-0000-0000000014ab';
select lives_ok($$ select private.refresh_device_status() $$, '부재가 끝난 지 61분 (G): 기기 상태 계산');
select results_eq(
  $$ select a.stage from public.alerts a where a.device_id = 'b14-off-g' and a.kind = 'offline' $$,
  $$ values ('guardian'::text) $$,
  '부재가 끝난 지 1시간이 넘으면 G에 보호자 단계 알림을 만든다'
);

select * from finish();
rollback;
