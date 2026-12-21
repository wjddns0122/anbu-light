-- I3 "12.17 전" 시험. 실행: supabase test db --workdir software/backend
-- 로그인 뒤 members 행(auth.users 트리거), update_my_profile, member_phones·update_my_phone(I3 10절 1번의 (가)(나)(다)),
-- ack_alert·close_alert(I3 5·6절), alert_actions의 actor·type 제약을 본다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(48);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A1·A2, 담당자 A / 가구 B: 보호자 B, 담당자 B / 배정 없는 담당자 C / 가구 없는 사용자 N
-- 사용자 X: members 행을 운영자가 지운 Auth 사용자
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000007a1', 'i3-guardian-a1@example.com'),
  ('00000000-0000-0000-0000-0000000007a2', 'i3-guardian-a2@example.com'),
  ('00000000-0000-0000-0000-0000000007b1', 'i3-guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000007c1', 'i3-staff-a@example.com'),
  ('00000000-0000-0000-0000-0000000007c2', 'i3-staff-b@example.com'),
  ('00000000-0000-0000-0000-0000000007c3', 'i3-staff-none@example.com'),
  ('00000000-0000-0000-0000-0000000007d1', 'i3-no-household@example.com'),
  ('00000000-0000-0000-0000-0000000007e1', 'i3-no-member-row@example.com');


-- 1. 로그인 뒤 members 행 (auth.users 트리거)

select has_trigger('auth', 'users', 'on_auth_user_created_create_member', 'auth.users에 members 행 트리거가 있다');
select results_eq(
  $$
    select id, role, display_name
    from public.members
    where id in ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007e1')
    order by id
  $$,
  $$ values
    ('00000000-0000-0000-0000-0000000007a1'::uuid, 'guardian', null::text),
    ('00000000-0000-0000-0000-0000000007e1', 'guardian', null) $$,
  '새 Auth 사용자마다 보호자 members 행이 생기고 이름은 비어 있다'
);

-- 운영자가 담당자로 바꾸고 가구를 배정한다
update public.members set role = 'staff'
where id in ('00000000-0000-0000-0000-0000000007c1', '00000000-0000-0000-0000-0000000007c2',
             '00000000-0000-0000-0000-0000000007c3');
delete from public.members where id = '00000000-0000-0000-0000-0000000007e1';

insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000007aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000007bb', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000007a1', '10000000-0000-0000-0000-0000000007aa'),
  ('00000000-0000-0000-0000-0000000007a2', '10000000-0000-0000-0000-0000000007aa'),
  ('00000000-0000-0000-0000-0000000007c1', '10000000-0000-0000-0000-0000000007aa'),
  ('00000000-0000-0000-0000-0000000007b1', '10000000-0000-0000-0000-0000000007bb'),
  ('00000000-0000-0000-0000-0000000007c2', '10000000-0000-0000-0000-0000000007bb');

insert into public.alerts (id, household_id, kind, stage, test_mode) values
  ('20000000-0000-0000-0000-0000000007a1', '10000000-0000-0000-0000-0000000007aa', 'no_response', 'guardian', false),
  ('20000000-0000-0000-0000-0000000007a3', '10000000-0000-0000-0000-0000000007aa', 'offline', 'agency', false),
  ('20000000-0000-0000-0000-0000000007b1', '10000000-0000-0000-0000-0000000007bb', 'emergency', 'agency', false);


-- 2. update_my_profile
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}';

select is(
  (select display_name from public.update_my_profile('  보호자1  ')),
  '보호자1',
  '보호자 A1: 앞뒤 공백을 지우고 이름을 바꾼다'
);
select is(
  (select display_name from public.update_my_profile('')),
  null,
  '보호자 A1: 빈 문자열이면 이름을 지운다'
);
select throws_ok(
  $$ select public.update_my_profile(repeat('가', 31)) $$, 'P0001', 'invalid_input', '30자를 넘는 이름은 invalid_input'
);
select throws_ok(
  $$ update public.members set display_name = '직접' where id = '00000000-0000-0000-0000-0000000007a1' $$,
  '42501', null,
  '보호자 A1: members를 직접 고치지 못한다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007e1", "role": "authenticated"}';
select throws_ok(
  $$ select public.update_my_profile('이름') $$, 'P0001', 'not_member', 'members 행이 없으면 not_member'
);


-- 3. member_phones·update_my_phone (I3 10절 1번)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}';
select is(
  (select phone from public.update_my_phone('010-1234-5678')),
  '01012345678',
  '보호자 A1: 숫자만 남겨 저장한다'
);
select throws_ok($$ select public.update_my_phone('123-4567') $$, 'P0001', 'invalid_input', '0으로 시작하지 않으면 invalid_input');
select throws_ok($$ select public.update_my_phone('010-1234-56789') $$, 'P0001', 'invalid_input', '12자리면 invalid_input');
select throws_ok($$ select public.update_my_phone('번호') $$, 'P0001', 'invalid_input', '숫자가 없으면 invalid_input');
select throws_ok(
  $$ insert into public.member_phones (member_id, phone) values ('00000000-0000-0000-0000-0000000007a1', '01000000000') $$,
  '42501', null,
  '(다) 보호자 A1: member_phones에 직접 쓰지 못한다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a2", "role": "authenticated"}';
select is((select phone from public.update_my_phone('02 123 4567')), '021234567', '보호자 A2: 9자리 번호를 저장한다');

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007b1", "role": "authenticated"}';
select is((select phone from public.update_my_phone('01099990000')), '01099990000', '보호자 B: 번호를 저장한다');

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007c1", "role": "authenticated"}';
select throws_ok(
  $$ select public.update_my_phone('01011112222') $$, 'P0001', 'not_guardian', '(다) 담당자가 부르면 not_guardian'
);
select set_eq(
  $$ select member_id, phone from public.member_phones $$,
  $$ values
    ('00000000-0000-0000-0000-0000000007a1'::uuid, '01012345678'),
    ('00000000-0000-0000-0000-0000000007a2', '021234567') $$,
  '(나) 담당자 A: 배정된 가구 A의 보호자 번호만 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007c2", "role": "authenticated"}';
select set_eq(
  $$ select member_id from public.member_phones $$,
  array['00000000-0000-0000-0000-0000000007b1']::uuid[],
  '(나) 담당자 B: 가구 B의 보호자 번호만 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007c3", "role": "authenticated"}';
select is_empty($$ select member_id from public.member_phones $$, '(나) 배정되지 않은 담당자: 0행');

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007d1", "role": "authenticated"}';
select is_empty($$ select member_id from public.member_phones $$, '(나) 가구 없는 사용자: 0행');

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}';
select set_eq(
  $$ select member_id from public.member_phones $$,
  array['00000000-0000-0000-0000-0000000007a1']::uuid[],
  '(가) 보호자 A1: 자기 행 1행만 읽고 같은 가구 보호자 A2의 행은 읽지 못한다'
);
select ok(
  (select p is null from public.update_my_phone('') p),
  '보호자 A1: 빈 문자열이면 번호를 지우고 null을 돌려준다'
);
select is_empty($$ select member_id from public.member_phones $$, '보호자 A1: 지운 뒤 자기 행이 없다');

reset role;
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select member_id from public.member_phones $$, '42501', null, '(나) anon: member_phones를 읽지 못한다');
select throws_ok($$ select public.ack_alert('20000000-0000-0000-0000-0000000007a1') $$, '42501', null, 'anon: ack_alert를 부르지 못한다');
reset role;


-- 4. ack_alert (I3 6절: 사람마다 한 번, state는 open일 때만 바꾼다)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}';

select is(
  (select state from public.ack_alert('20000000-0000-0000-0000-0000000007a1')),
  'acknowledged',
  '보호자 A1: 열린 알림을 확인하면 acknowledged가 된다'
);
select lives_ok($$ select public.ack_alert('20000000-0000-0000-0000-0000000007a1') $$, '보호자 A1: 다시 눌러도 안전하다');

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007c1", "role": "authenticated"}';
select is(
  (select state from public.ack_alert('20000000-0000-0000-0000-0000000007a1')),
  'acknowledged',
  '담당자 A: 이미 확인된 알림도 확인할 수 있고 상태는 그대로다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007b1", "role": "authenticated"}';
select throws_ok(
  $$ select public.ack_alert('20000000-0000-0000-0000-0000000007a1') $$, 'P0001', 'alert_not_found',
  '보호자 B: 다른 가구의 알림은 alert_not_found'
);
select throws_ok(
  $$ select public.ack_alert('20000000-0000-0000-0000-0000000007ff') $$, 'P0001', 'alert_not_found',
  '없는 알림은 alert_not_found'
);
reset role;

select results_eq(
  $$
    select actor, member_id, type from public.alert_actions
    where alert_id = '20000000-0000-0000-0000-0000000007a1' order by member_id
  $$,
  $$ values
    ('member', '00000000-0000-0000-0000-0000000007a1'::uuid, 'acknowledged'),
    ('member', '00000000-0000-0000-0000-0000000007c1'::uuid, 'acknowledged') $$,
  '확인 기록은 사람마다 하나다 (보호자 A1 두 번, 담당자 A 한 번 → 2행, actor는 member)'
);


-- 5. close_alert (먼저 닫은 사람 기준, outing 포함)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a2", "role": "authenticated"}';

select throws_ok(
  $$ select public.close_alert('20000000-0000-0000-0000-0000000007a1', 'bogus') $$, 'P0001', 'invalid_reason',
  '모르는 사유는 invalid_reason'
);
select throws_ok(
  $$ select public.close_alert('20000000-0000-0000-0000-0000000007a1', null) $$, 'P0001', 'invalid_reason',
  '사유가 없으면 invalid_reason'
);
select results_eq(
  $$ select state, close_reason, closed_at is not null from public.close_alert('20000000-0000-0000-0000-0000000007a1', 'outing') $$,
  $$ values ('closed', 'outing', true) $$,
  '보호자 A2: 외출(outing)로 닫는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007c1", "role": "authenticated"}';
select results_eq(
  $$ select state, close_reason from public.close_alert('20000000-0000-0000-0000-0000000007a1', 'normal') $$,
  $$ values ('closed', 'outing') $$,
  '담당자 A: 이미 닫힌 알림은 바꾸지 않고 그대로 돌려준다 (먼저 닫은 사람 기준)'
);
select is(
  (select state from public.ack_alert('20000000-0000-0000-0000-0000000007a1')),
  'closed',
  '닫힌 알림을 확인해도 상태가 바뀌지 않는다'
);
select is(
  (select close_reason from public.close_alert('20000000-0000-0000-0000-0000000007a3', 'device_issue')),
  'device_issue',
  '담당자 A: 기관 단계 offline 알림을 사람이 닫는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}';
select throws_ok(
  $$ update public.alerts set state = 'closed' where id = '20000000-0000-0000-0000-0000000007b1' $$,
  '42501', null,
  '앱 사용자는 alerts를 직접 고치지 못한다'
);
select throws_ok(
  $$ select public.close_alert('20000000-0000-0000-0000-0000000007b1', 'normal') $$, 'P0001', 'alert_not_found',
  '보호자 A1: 다른 가구의 알림은 닫지 못한다'
);
reset role;

select results_eq(
  $$
    select actor, member_id, type from public.alert_actions
    where alert_id = '20000000-0000-0000-0000-0000000007a1' and type = 'closed'
  $$,
  $$ values ('member', '00000000-0000-0000-0000-0000000007a2'::uuid, 'closed') $$,
  '종료 기록은 먼저 닫은 사람 하나만 남고 actor는 member다'
);
select is(
  (select count(*) from public.alert_actions
   where alert_id = '20000000-0000-0000-0000-0000000007a1' and type = 'acknowledged'),
  2::bigint,
  '닫힌 알림을 확인해도 확인 기록이 늘지 않는다'
);
select is(
  (select state from public.alerts where id = '20000000-0000-0000-0000-0000000007b1'),
  'open',
  '다른 가구의 알림은 그대로다'
);


-- 6. alert_actions의 actor·type 제약 (postgres)
select throws_ok(
  $$ insert into public.alert_actions (alert_id, actor, type) values ('20000000-0000-0000-0000-0000000007b1', 'system', 'acknowledged') $$,
  '23514', null,
  '시스템은 acknowledged를 남기지 못한다'
);
select throws_ok(
  $$
    insert into public.alert_actions (alert_id, actor, member_id, type)
    values ('20000000-0000-0000-0000-0000000007b1', 'member', '00000000-0000-0000-0000-0000000007b1', 'notified_guardian')
  $$,
  '23514', null,
  '사람은 notified_guardian을 남기지 못한다'
);
select throws_ok(
  $$
    insert into public.alert_actions (alert_id, actor, member_id, type)
    values ('20000000-0000-0000-0000-0000000007b1', 'system', '00000000-0000-0000-0000-0000000007b1', 'closed')
  $$,
  '23514', null,
  '시스템 기록에는 member_id가 없다'
);
select throws_ok(
  $$ insert into public.alert_actions (alert_id, actor, type) values ('20000000-0000-0000-0000-0000000007b1', 'system', 'escalate') $$,
  '23514', null,
  '정해진 type 밖의 값은 넣지 못한다'
);
select throws_ok(
  $$
    insert into public.alert_actions (alert_id, actor, member_id, type) values
      ('20000000-0000-0000-0000-0000000007b1', 'member', '00000000-0000-0000-0000-0000000007b1', 'acknowledged'),
      ('20000000-0000-0000-0000-0000000007b1', 'member', '00000000-0000-0000-0000-0000000007b1', 'acknowledged')
  $$,
  '23505', null,
  '같은 사람의 확인 기록은 한 알림에 하나다'
);
insert into public.alert_actions (alert_id, type)
values ('20000000-0000-0000-0000-0000000007b1', 'notified_guardian');
select is(
  (select actor from public.alert_actions
   where alert_id = '20000000-0000-0000-0000-0000000007b1' and type = 'notified_guardian'),
  'system',
  'actor를 적지 않은 기록(B3 트리거)은 system이다'
);
select lives_ok(
  $$
    insert into public.alert_actions (alert_id, actor, member_id, type)
    values ('20000000-0000-0000-0000-0000000007b1', 'member', null, 'closed')
  $$,
  '사람 기록은 사용자를 지운 뒤(member_id null)에도 남을 수 있다'
);

select * from finish();
rollback;
