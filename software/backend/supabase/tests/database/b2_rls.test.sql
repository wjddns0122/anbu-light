-- B2 접근 제어 시험. 실행: supabase test db --workdir software/backend
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(61);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 담당자 A, 담당자 AB / 가구 B: 보호자 B, 담당자 AB / 가구 없음: 사용자 N
-- members 행이 없는 Auth 사용자: 사용자 X
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'guardian-a@example.com'),
  ('00000000-0000-0000-0000-0000000000b1', 'guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000000c1', 'staff-a@example.com'),
  ('00000000-0000-0000-0000-0000000000c2', 'staff-ab@example.com'),
  ('00000000-0000-0000-0000-0000000000d1', 'no-household@example.com'),
  ('00000000-0000-0000-0000-0000000000e1', 'no-member-row@example.com');

insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000000a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000000b1', 'guardian'),
  ('00000000-0000-0000-0000-0000000000c1', 'staff'),
  ('00000000-0000-0000-0000-0000000000c2', 'staff'),
  ('00000000-0000-0000-0000-0000000000d1', 'guardian');

insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-00000000000a', '시험 가구 A'),
  ('10000000-0000-0000-0000-00000000000b', '시험 가구 B');

insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-00000000000b'),
  ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000b');

insert into public.devices (device_id, token_hash, household_id) values
  ('rls-dev-a', 'test-hash', '10000000-0000-0000-0000-00000000000a'),
  ('rls-dev-b', 'test-hash', '10000000-0000-0000-0000-00000000000b'),
  ('rls-dev-none', 'test-hash', null);

insert into public.alerts (id, household_id, kind, stage) values
  ('20000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-00000000000a', 'no_response', 'guardian'),
  ('20000000-0000-0000-0000-00000000000b', '10000000-0000-0000-0000-00000000000b', 'emergency', 'agency');

-- member_id가 빈 행은 예약 작업 같은 시스템이 남긴 처리 이력이다.
insert into public.alert_actions (id, alert_id, member_id, type) values
  ('30000000-0000-0000-0000-0000000000a1', '20000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', 'ack'),
  ('30000000-0000-0000-0000-0000000000a0', '20000000-0000-0000-0000-00000000000a', null, 'escalate'),
  ('30000000-0000-0000-0000-0000000000b1', '20000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-0000000000b1', 'ack'),
  ('30000000-0000-0000-0000-0000000000b0', '20000000-0000-0000-0000-00000000000b', null, 'escalate');

insert into public.voice_messages (household_id, version, storage_path) values
  ('10000000-0000-0000-0000-00000000000a', 1, 'rls-test/a/1.wav'),
  ('10000000-0000-0000-0000-00000000000b', 1, 'rls-test/b/1.wav');

-- 원본 기록은 행이 있어도 앱 사용자에게 권한 오류가 나야 한다.
insert into public.records (device_id, boot_id, seq, type, test_mode, data) values
  ('rls-dev-a', 1, 1, 'event', true, '{"type": "event"}');
insert into public.rejected_records (device_id, data) values
  ('rls-dev-a', '{"bad": true}');

-- 권한 시험 대상. public에 표나 뷰를 새로 만들면 여기에 넣고 권한을 확인한다.
create temp table b2_tables (tbl regclass primary key);
insert into b2_tables values
  ('public.households'), ('public.members'), ('public.household_members'),
  ('public.devices'), ('public.alerts'), ('public.alert_actions'),
  ('public.voice_messages'), ('public.records'), ('public.rejected_records');


-- 1. 권한 (postgres로 확인)

select is_empty(
  $$
    select c.oid::regclass::text
    from pg_class c
    where c.relnamespace = 'public'::regnamespace
      and c.relkind in ('r', 'p', 'v', 'm', 'f')
      and c.oid not in (select tbl from b2_tables)
  $$,
  'public의 표와 뷰가 모두 권한 시험 대상에 있다'
);

select is_empty(
  $$
    select t.tbl::text
    from b2_tables t
    where has_any_column_privilege('anon', t.tbl::oid, 'SELECT')
  $$,
  'anon은 시험 대상 표의 어느 열도 읽을 권한이 없다'
);

select is_empty(
  $$
    select r.role_name, t.tbl::text, p.privilege
    from unnest(array['anon', 'authenticated']::name[]) as r(role_name)
    cross join b2_tables t
    cross join unnest(array['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) as p(privilege)
    where case
      when p.privilege in ('INSERT', 'UPDATE', 'REFERENCES') then has_any_column_privilege(r.role_name, t.tbl::oid, p.privilege)
      else has_table_privilege(r.role_name, t.tbl::oid, p.privilege)
    end
  $$,
  'anon·authenticated는 시험 대상 표에 읽기 말고는 권한이 없다 (INSERT·UPDATE·DELETE·TRUNCATE·REFERENCES·TRIGGER·MAINTAIN)'
);

select has_sequence('public', 'rejected_records_id_seq', 'rejected_records 번호 시퀀스가 있다');

select is_empty(
  $$
    select r.role_name, c.oid::regclass::text, p.privilege
    from pg_class c
    cross join unnest(array['anon', 'authenticated']::name[]) as r(role_name)
    cross join unnest(array['USAGE', 'SELECT', 'UPDATE']) as p(privilege)
    where c.relkind = 'S'
      and c.relnamespace = 'public'::regnamespace
      and has_sequence_privilege(r.role_name, c.oid, p.privilege)
  $$,
  'anon·authenticated는 public의 시퀀스를 쓰지 못한다 (rejected_records_id_seq 포함)'
);

select ok(
  not has_any_column_privilege('authenticated', 'public.records', 'SELECT')
  and not has_any_column_privilege('authenticated', 'public.rejected_records', 'SELECT'),
  'authenticated는 원본 기록(records, rejected_records)을 읽을 권한이 없다'
);

select set_eq(
  $$
    select a.attname::text
    from pg_attribute a
    where a.attrelid = 'public.devices'::regclass
      and a.attnum > 0
      and not a.attisdropped
      and has_column_privilege('authenticated', 'public.devices', a.attnum, 'SELECT')
  $$,
  array['device_id', 'household_id', 'created_at'],
  'authenticated가 읽을 수 있는 devices 열은 device_id, household_id, created_at뿐이다'
);

select ok(
  not has_schema_privilege('anon', 'private', 'USAGE')
  and not has_function_privilege('anon', 'private.member_household_ids()', 'EXECUTE'),
  'anon은 private schema와 가구 찾기 함수를 쓰지 못한다'
);

select ok(
  (
    select p.prosecdef and p.proconfig = array['search_path=""']
    from pg_proc p
    where p.oid = 'private.member_household_ids()'::regprocedure
  ),
  '가구 찾기 함수는 security definer이고 search_path를 비워 둔다'
);

select is_empty(
  $$
    select c.oid::regclass::text
    from pg_class c
    join b2_tables t on t.tbl = c.oid
    where c.relkind in ('r', 'p')
      and not c.relrowsecurity
  $$,
  '시험 대상 표는 모두 RLS가 켜져 있다'
);

select is_empty(
  $$
    select tablename::text, policyname::text
    from pg_policies
    where schemaname = 'public'
      and (cmd <> 'SELECT' or roles <> array['authenticated']::name[])
  $$,
  'public의 정책은 모두 authenticated의 읽기 정책이다'
);


-- 2. 수신 함수(service_role)는 B2 뒤에도 그대로 동작한다
set local role service_role;

select isnt_empty(
  $$ select token_hash from public.devices where device_id = 'rls-dev-a' $$,
  'service_role: 기기 토큰 해시를 읽는다'
);

select lives_ok(
  $$
    insert into public.records (device_id, boot_id, seq, type, test_mode, data)
    values ('rls-dev-a', 1, 2, 'event', true, '{"type": "event"}')
    on conflict (device_id, boot_id, seq) do nothing
    returning seq
  $$,
  'service_role: records에 기록을 넣는다'
);

select lives_ok(
  $$ insert into public.rejected_records (device_id, data) values ('rls-dev-a', '{"bad": true}') $$,
  'service_role: 시퀀스 권한을 닫은 뒤에도 rejected_records에 넣는다'
);

reset role;


-- 3. 로그인하지 않은 사용자 (anon)
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';

select throws_ok($$ select id from public.households $$, '42501', null, 'anon: households를 읽지 못한다');
select throws_ok($$ select device_id from public.devices $$, '42501', null, 'anon: devices를 읽지 못한다');
select throws_ok($$ select seq from public.records $$, '42501', null, 'anon: records를 읽지 못한다');
select throws_ok(
  $$ select last_value from public.rejected_records_id_seq $$,
  '42501', null,
  'anon: rejected_records 번호 시퀀스를 읽지 못한다'
);

reset role;


-- 4. 로그인한 앱 사용자 (authenticated)
set local role authenticated;

-- 보호자 A
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000a']::uuid[],
  '보호자 A: households는 가구 A만'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000a1'::uuid, '10000000-0000-0000-0000-00000000000a'::uuid),
    ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a') $$,
  '보호자 A: household_members는 가구 A의 연결 3개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000c1',
        '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '보호자 A: members는 자기와 가구 A의 담당자 2명'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-a'],
  '보호자 A: devices는 가구 A의 기기만 (미배정 기기 제외)'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000a']::uuid[],
  '보호자 A: alerts는 가구 A만'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000a1', '30000000-0000-0000-0000-0000000000a0']::uuid[],
  '보호자 A: alert_actions는 가구 A 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values ('10000000-0000-0000-0000-00000000000a'::uuid, 1) $$,
  '보호자 A: voice_messages는 가구 A만'
);

select throws_ok($$ select token_hash from public.devices $$, '42501', null, '보호자 A: token_hash 열은 읽지 못한다');
select throws_ok($$ select * from public.devices $$, '42501', null, '보호자 A: devices를 select *로 읽으면 거부된다');
select throws_ok($$ select seq from public.records $$, '42501', null, '보호자 A: records를 읽지 못한다');
select throws_ok($$ select id from public.rejected_records $$, '42501', null, '보호자 A: rejected_records를 읽지 못한다');
select throws_ok(
  $$ update public.alerts set state = 'acknowledged' where id = '20000000-0000-0000-0000-00000000000a' $$,
  '42501', null,
  '보호자 A: 알림 상태를 직접 바꾸지 못한다'
);
select throws_ok(
  $$
    insert into public.household_members (member_id, household_id)
    values ('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-00000000000b')
  $$,
  '42501', null,
  '보호자 A: 다른 가구에 자기를 연결하지 못한다'
);
select throws_ok(
  $$ delete from public.alert_actions where alert_id = '20000000-0000-0000-0000-00000000000a' $$,
  '42501', null,
  '보호자 A: 처리 이력을 지우지 못한다'
);

-- 보호자 B
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000b1", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000b']::uuid[],
  '보호자 B: households는 가구 B만'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000b1'::uuid, '10000000-0000-0000-0000-00000000000b'::uuid),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000b') $$,
  '보호자 B: household_members는 가구 B의 연결 2개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '보호자 B: members는 자기와 가구 B의 담당자 1명'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-b'],
  '보호자 B: devices는 가구 B의 기기만'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000b']::uuid[],
  '보호자 B: alerts는 가구 B만'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000b1', '30000000-0000-0000-0000-0000000000b0']::uuid[],
  '보호자 B: alert_actions는 가구 B 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values ('10000000-0000-0000-0000-00000000000b'::uuid, 1) $$,
  '보호자 B: voice_messages는 가구 B만'
);

-- 담당자 A (가구 A만 배정)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000c1", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000a']::uuid[],
  '담당자 A: households는 배정된 가구 A만'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000a1'::uuid, '10000000-0000-0000-0000-00000000000a'::uuid),
    ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a') $$,
  '담당자 A: household_members는 가구 A의 연결 3개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000c1',
        '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '담당자 A: members는 가구 A의 구성원 3명'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-a'],
  '담당자 A: devices는 가구 A의 기기만'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000a']::uuid[],
  '담당자 A: alerts는 가구 A만'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000a1', '30000000-0000-0000-0000-0000000000a0']::uuid[],
  '담당자 A: alert_actions는 가구 A 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values ('10000000-0000-0000-0000-00000000000a'::uuid, 1) $$,
  '담당자 A: voice_messages는 가구 A만'
);

-- 담당자 AB (가구 A·B 배정)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000c2", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-00000000000b']::uuid[],
  '담당자 AB: households는 배정된 가구 A·B'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000a1'::uuid, '10000000-0000-0000-0000-00000000000a'::uuid),
    ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-00000000000b'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000b') $$,
  '담당자 AB: household_members는 가구 A·B의 연결 5개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000b1',
        '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '담당자 AB: members는 가구 A·B의 구성원 4명 (가구 없는 사용자 제외)'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-a', 'rls-dev-b'],
  '담당자 AB: devices는 가구 A·B의 기기 (미배정 기기 제외)'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000a', '20000000-0000-0000-0000-00000000000b']::uuid[],
  '담당자 AB: alerts는 가구 A·B'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000a1', '30000000-0000-0000-0000-0000000000a0',
        '30000000-0000-0000-0000-0000000000b1', '30000000-0000-0000-0000-0000000000b0']::uuid[],
  '담당자 AB: alert_actions는 가구 A·B 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values
    ('10000000-0000-0000-0000-00000000000a'::uuid, 1),
    ('10000000-0000-0000-0000-00000000000b', 1) $$,
  '담당자 AB: voice_messages는 가구 A·B'
);

-- 가구 없음: 사용자 N (members 행은 있다)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';

select is_empty($$ select id from public.households $$, '가구 없는 사용자: households 0행');
select is_empty($$ select member_id from public.household_members $$, '가구 없는 사용자: household_members 0행');
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000d1']::uuid[],
  '가구 없는 사용자: members는 자기 행만'
);
select is_empty($$ select device_id from public.devices $$, '가구 없는 사용자: devices 0행');
select is_empty($$ select id from public.alerts $$, '가구 없는 사용자: alerts 0행');
select is_empty($$ select id from public.alert_actions $$, '가구 없는 사용자: alert_actions 0행');
select is_empty($$ select household_id from public.voice_messages $$, '가구 없는 사용자: voice_messages 0행');

-- members 행이 없는 Auth 사용자: 사용자 X
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000e1", "role": "authenticated"}';

select is_empty(
  $$
    select 'households'::text, id::text from public.households
    union all select 'members', id::text from public.members
    union all select 'household_members', member_id::text from public.household_members
    union all select 'devices', device_id from public.devices
    union all select 'alerts', id::text from public.alerts
    union all select 'alert_actions', id::text from public.alert_actions
    union all select 'voice_messages', storage_path from public.voice_messages
  $$,
  'members 행이 없는 Auth 사용자: 7개 표 모두 0행'
);

reset role;

select * from finish();
rollback;
