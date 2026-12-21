-- B9 QR 기기 등록 시험. 실행: supabase test db --workdir software/backend
-- 기기 추가(토큰·등록 코드를 해시만 저장), register_device(I3 6절 "QR 등록 코드 (B9)"),
-- 등록 코드 다시 만들기, 기기 이동(열린 알림이 있으면 거절, I3 10절 21번)을 본다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(49);

-- 준비 (postgres 권한)
-- 보호자 G1·G2, 담당자 S, members 행이 없는 Auth 사용자 N
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000009a1', 'b9-guardian-1@example.com'),
  ('00000000-0000-0000-0000-0000000009a2', 'b9-guardian-2@example.com'),
  ('00000000-0000-0000-0000-0000000009c1', 'b9-staff@example.com'),
  ('00000000-0000-0000-0000-0000000009e1', 'b9-no-member-row@example.com');
update public.members set role = 'staff' where id = '00000000-0000-0000-0000-0000000009c1';
delete from public.members where id = '00000000-0000-0000-0000-0000000009e1';

-- 운영자 함수가 돌려준 원래 값. 앱 역할로 바꾼 뒤에도 시험이 읽을 수 있게 연다.
create temp table b9_codes (device_id text primary key, device_token text, claim_code text, qr text);
grant select on b9_codes to authenticated;
grant select, insert on b9_codes to service_role;


-- 1. 기기 추가 (운영자)

insert into b9_codes select * from private.add_device('b9-dev-a');

select ok(
  (select device_token ~ '^[0-9a-f]{64}$' and claim_code ~ '^[A-HJ-NP-Z2-9]{16}$'
     and qr = 'anbu-light://device/b9-dev-a?c=' || claim_code
   from b9_codes where device_id = 'b9-dev-a'),
  '기기 추가는 토큰(16진수 64자), 등록 코드(16자, 0·1·I·O 없음), QR 문자열을 돌려준다'
);
select ok(
  (select d.token_hash = encode(sha256(convert_to(c.device_token, 'UTF8')), 'hex')
     and d.claim_code_hash = encode(sha256(convert_to(c.claim_code, 'UTF8')), 'hex')
     and d.household_id is null and d.claim_code_used_at is null
   from public.devices d join b9_codes c using (device_id)
   where d.device_id = 'b9-dev-a'),
  '서버에는 토큰과 등록 코드의 SHA-256 해시만 들어가고, 기기는 아직 가구에 없다'
);
select is_empty(
  $$
    select 1
    from public.devices d join b9_codes c using (device_id)
    where strpos(row_to_json(d)::text, c.device_token) > 0
       or strpos(row_to_json(d)::text, c.claim_code) > 0
  $$,
  'devices 행 어디에도 토큰과 등록 코드의 원래 값이 없다'
);
select isnt(
  (select claim_code from private.reissue_claim_code('b9-dev-a')),
  (select claim_code from b9_codes where device_id = 'b9-dev-a'),
  '등록 코드는 부를 때마다 무작위로 새로 만든다'
);
-- 위에서 바꾼 코드를 되돌린다 (이후 시험은 b9_codes의 코드를 쓴다).
update public.devices
set claim_code_hash = encode(sha256(convert_to((select claim_code from b9_codes where device_id = 'b9-dev-a'), 'UTF8')), 'hex')
where device_id = 'b9-dev-a';

select throws_ok($$ select private.add_device('b9-dev-a') $$, 'P0001', 'device_exists', '이미 있는 기기 ID면 device_exists');
select throws_ok($$ select private.add_device('b9 dev') $$, 'P0001', 'invalid_input', '기기 ID 모양이 틀리면 invalid_input');
select throws_ok($$ select private.add_device(null) $$, 'P0001', 'invalid_input', '기기 ID가 없으면 invalid_input');

-- 관리자 권한(service_role)으로도 부를 수 있다
set local role service_role;
select lives_ok(
  $$ insert into b9_codes select * from private.add_device('b9-dev-b') $$,
  'service_role은 기기 추가를 부를 수 있다'
);
reset role;

select is_empty(
  $$
    select r.role_name, f.fn
    from unnest(array['anon', 'authenticated']::name[]) as r(role_name)
    cross join unnest(array[
      'private.add_device(text)', 'private.reissue_claim_code(text)', 'private.move_device(text, uuid)',
      'private.new_claim_code()', 'private.claim_code_hash(text)', 'private.device_token_hash(text)',
      'private.claim_qr(text, text)'
    ]::regprocedure[]) as f(fn)
    where has_function_privilege(r.role_name, f.fn, 'EXECUTE')
  $$,
  'anon·authenticated는 운영자 함수와 도우미를 실행하지 못한다'
);
select ok(
  has_function_privilege('authenticated', 'public.register_device(text, text, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.register_device(text, text, text)', 'EXECUTE'),
  'register_device는 authenticated만 부른다'
);
select is_empty(
  $$
    select c.column_name
    from (values ('claim_code_hash'), ('claim_code_used_at'), ('token_hash')) as c(column_name)
    where has_column_privilege('authenticated', 'public.devices', c.column_name, 'SELECT')
  $$,
  '앱은 등록 코드 해시·사용 시각·토큰 해시 열을 읽지 못한다'
);


-- 2. register_device 거절

set local role authenticated;

-- 담당자, members 행 없는 사용자
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000009c1", "role": "authenticated"}';
select throws_ok(
  $$ select public.register_device('b9-dev-a', (select claim_code from b9_codes where device_id = 'b9-dev-a'), '시험 가구') $$,
  'P0001', 'not_guardian', '담당자가 부르면 코드가 맞아도 not_guardian'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000009e1", "role": "authenticated"}';
select throws_ok(
  $$ select public.register_device('b9-dev-a', (select claim_code from b9_codes where device_id = 'b9-dev-a'), '시험 가구') $$,
  'P0001', 'not_guardian', 'members 행이 없으면 not_guardian'
);

-- 보호자 G1
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000009a1", "role": "authenticated"}';
select throws_ok(
  $$ select public.register_device('b9-dev-none', 'ABCDEFGHJKLMNPQR', '시험 가구') $$,
  'P0001', 'claim_failed', '없는 기기면 claim_failed'
);
select throws_ok(
  $$ select public.register_device('b9-dev-a', 'ABCDEFGHJKLMNPQR', '시험 가구') $$,
  'P0001', 'claim_failed', '있는 기기에 틀린 코드면 없는 기기와 같은 claim_failed'
);
select throws_ok(
  $$ select public.register_device('b9-dev-a', null, '시험 가구') $$,
  'P0001', 'claim_failed', '코드가 없으면 claim_failed'
);
select throws_ok(
  $$ select public.register_device('b9-dev-a', (select claim_code from b9_codes where device_id = 'b9-dev-a'), '  ') $$,
  'P0001', 'invalid_input', '가구 별칭이 비면 invalid_input'
);
select throws_ok(
  $$ select public.register_device('b9-dev-a', (select claim_code from b9_codes where device_id = 'b9-dev-a'), repeat('가', 31)) $$,
  'P0001', 'invalid_input', '가구 별칭이 30자를 넘으면 invalid_input'
);
select is_empty(
  $$ select 1 from public.household_members where member_id = '00000000-0000-0000-0000-0000000009a1' $$,
  '거절된 등록은 가구를 만들지 않는다'
);


-- 3. 등록 성공

-- 라벨에 4자씩 끊어 인쇄한 코드를 소문자로 넣어도 맞는다
create temp table b9_result as
select public.register_device(
  'b9-dev-a',
  lower(regexp_replace((select claim_code from b9_codes where device_id = 'b9-dev-a'), '(....)(?!$)', '\1-', 'g')),
  ' 시험 가구 A '
) as household_id;
grant select on b9_result to public;

select isnt((select household_id from b9_result), null, '등록에 성공하면 새 가구 ID를 돌려준다');
select results_eq(
  $$ select alias, agency_name from public.households where id = (select household_id from b9_result) $$,
  $$ values ('시험 가구 A', null::text) $$,
  '가구를 만든다 (별칭 앞뒤 공백은 뺀다). 보호자는 그 가구를 읽는다'
);
select results_eq(
  $$ select member_id from public.household_members where household_id = (select household_id from b9_result) $$,
  $$ values ('00000000-0000-0000-0000-0000000009a1'::uuid) $$,
  '호출자를 그 가구의 보호자로 연결한다'
);
select results_eq(
  $$ select device_id, household_id from public.devices where device_id = 'b9-dev-a' $$,
  $$ values ('b9-dev-a', (select household_id from b9_result)) $$,
  '기기를 그 가구에 연결한다'
);
select results_eq(
  $$ select household_id, valid_to from public.device_assignments $$,
  $$ values ((select household_id from b9_result), null::timestamptz) $$,
  '배정 이력에 그 가구의 열린 구간이 하나 생긴다 (보호자는 자기 가구 이력만 읽는다)'
);
select results_eq(
  $$ select device_id, staff_count from public.household_status where household_id = (select household_id from b9_result) $$,
  $$ values ('b9-dev-a', 0) $$,
  '등록 직후 가구에는 담당자가 없다 (staff_count 0, I3 10절 19번)'
);


-- 4. 등록 코드는 한 번만 쓴다

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000009a2", "role": "authenticated"}';
select throws_ok(
  $$ select public.register_device('b9-dev-a', (select claim_code from b9_codes where device_id = 'b9-dev-a'), '다른 가구') $$,
  'P0001', 'device_taken', '쓴 코드로 다시 부르면 코드가 맞으므로 device_taken'
);
select throws_ok(
  $$ select public.register_device('b9-dev-a', 'ABCDEFGHJKLMNPQR', '다른 가구') $$,
  'P0001', 'claim_failed', '연결된 기기라도 코드가 틀리면 claim_failed (비어 있는지 알 수 없다)'
);
select is_empty(
  $$ select 1 from public.household_members where member_id = '00000000-0000-0000-0000-0000000009a2' $$,
  '다른 보호자는 이미 연결된 기기의 가구에 들어가지 못한다'
);

reset role;
select isnt(
  (select claim_code_used_at from public.devices where device_id = 'b9-dev-a'), null,
  '등록에 성공하면 코드 사용 시각이 남는다'
);


-- 5. 기기 이동 (운영자)

-- 다른 가구 C (기기 b9-dev-b를 운영자가 옮겨 둔다)
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000009cc', '시험 가구 C'),
  ('10000000-0000-0000-0000-0000000009dd', '시험 가구 D');

select throws_ok($$ select private.move_device('b9-dev-none', null) $$, 'P0001', 'device_not_found', '없는 기기면 device_not_found');
select throws_ok(
  $$ select private.move_device('b9-dev-b', '10000000-0000-0000-0000-0000000009ff') $$,
  'P0001', 'household_not_found', '없는 가구면 household_not_found'
);
select is(
  private.move_device('b9-dev-b', '10000000-0000-0000-0000-0000000009cc'),
  '10000000-0000-0000-0000-0000000009cc'::uuid,
  '빈 기기를 가구 C로 옮긴다'
);
select isnt(
  (select claim_code_used_at from public.devices where device_id = 'b9-dev-b'), null,
  '옮기면 그 기기의 등록 코드는 무효가 된다'
);
select throws_ok(
  $$ select private.move_device('b9-dev-a', '10000000-0000-0000-0000-0000000009cc') $$,
  'P0001', 'household_has_device', '다른 기기가 있는 가구로는 옮기지 못한다 (가구당 기기 하나)'
);

-- 이전 가구에 그 기기의 열린 알림이 있으면 거절한다
insert into public.alerts (id, household_id, kind, stage, test_mode, device_id) values
  ('20000000-0000-0000-0000-0000000009a1', (select household_id from b9_result), 'offline', 'agency', false, 'b9-dev-a');
select throws_ok(
  $$ select private.move_device('b9-dev-a', '10000000-0000-0000-0000-0000000009dd') $$,
  'P0001', 'device_has_open_alerts', '이전 가구에 그 기기의 열린 알림이 있으면 이동을 거절한다'
);
select throws_ok(
  $$ select private.move_device('b9-dev-a', null) $$,
  'P0001', 'device_has_open_alerts', '가구에서 뗄 때도 열린 알림이 있으면 거절한다'
);
select results_eq(
  $$ select household_id from public.devices where device_id = 'b9-dev-a' $$,
  $$ select household_id from b9_result $$,
  '거절하면 기기는 그대로다'
);

-- 사람이 알림을 닫은 뒤에는 옮긴다
update public.alerts
set state = 'closed', closed_at = now(), close_reason = 'device_issue'
where id = '20000000-0000-0000-0000-0000000009a1';
select is(
  private.move_device('b9-dev-a', '10000000-0000-0000-0000-0000000009dd'),
  '10000000-0000-0000-0000-0000000009dd'::uuid,
  '열린 알림을 닫으면 가구 D로 옮긴다'
);
select results_eq(
  $$
    select household_id, valid_to is null
    from public.device_assignments
    where device_id = 'b9-dev-a'
    order by valid_from, valid_to nulls last
  $$,
  $$ values ((select household_id from b9_result), false), ('10000000-0000-0000-0000-0000000009dd'::uuid, true) $$,
  '배정 이력은 이전 가구 구간을 닫고 새 가구 구간을 연다'
);
select is(
  private.move_device('b9-dev-a', '10000000-0000-0000-0000-0000000009dd'),
  '10000000-0000-0000-0000-0000000009dd'::uuid,
  '같은 가구로 옮기면 아무것도 바꾸지 않는다'
);
select is(
  (select count(*)::int from public.device_assignments where device_id = 'b9-dev-a'),
  2,
  '같은 가구로 옮겨도 배정 이력은 늘지 않는다'
);
select is(private.move_device('b9-dev-a', null), null, '가구에서 뗀다');
select is(
  (select count(*)::int from public.device_assignments where device_id = 'b9-dev-a' and valid_to is null),
  0,
  '떼면 열린 배정 구간이 없다'
);


-- 6. 뗀 기기는 같은 라벨로 다시 등록하지 못하고, 새 코드로만 등록한다

set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000009a2", "role": "authenticated"}';
select throws_ok(
  $$ select public.register_device('b9-dev-a', (select claim_code from b9_codes where device_id = 'b9-dev-a'), '다른 가구') $$,
  'P0001', 'claim_failed', '뗀 기기에 이미 쓴 코드를 넣으면 claim_failed'
);
reset role;

delete from b9_codes where device_id = 'b9-dev-a';
insert into b9_codes (device_id, claim_code, qr) select * from private.reissue_claim_code('b9-dev-a');
select is(
  (select claim_code_used_at from public.devices where device_id = 'b9-dev-a'), null,
  '새 코드를 만들면 사용 시각을 비운다'
);
select throws_ok($$ select private.reissue_claim_code('b9-dev-none') $$, 'P0001', 'device_not_found', '없는 기기의 코드는 만들지 못한다');

set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000009a2", "role": "authenticated"}';
create temp table b9_result2 as
select public.register_device('b9-dev-a', (select claim_code from b9_codes where device_id = 'b9-dev-a'), '시험 가구 E') as household_id;
grant select on b9_result2 to public;
select results_eq(
  $$ select h.alias, d.device_id from public.households h join public.devices d on d.household_id = h.id $$,
  $$ values ('시험 가구 E', 'b9-dev-a') $$,
  '새 코드로는 다른 보호자가 등록한다. 그 보호자는 새 가구와 기기만 읽는다'
);

-- 이전 보호자 G1은 이전 가구와 그 기간의 배정 이력을 계속 읽고, 새 가구는 읽지 못한다
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000009a1", "role": "authenticated"}';
select results_eq(
  $$ select household_id, valid_to is null from public.device_assignments $$,
  $$ values ((select household_id from b9_result), false) $$,
  '이전 보호자는 자기 가구의 닫힌 배정 구간만 읽는다'
);
select is_empty(
  $$ select 1 from public.devices where device_id = 'b9-dev-a' $$,
  '이전 보호자는 옮긴 기기를 읽지 못한다'
);
reset role;

select * from finish();
rollback;
