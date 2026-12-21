-- B7 방문 요청·결과 시험. 실행: supabase test db --workdir software/backend
-- 기준: I3 제안 5절(visit_results, 처리 기록의 type·actor), 6절(request_visit, submit_visit_result, 오류 키),
-- 10절 2번(보호자도 자기 가구의 방문 결과를 읽는다. 다른 가구 0행), 10절 18번(닫힌 알림에도 결과를 받는다).
-- 권한 형태(b2_tables·b2_rpc)는 b2_rls.test.sql이 본다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(43);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 담당자 A / 가구 B: 보호자 B, 담당자 B / 배정 없는 담당자 C / 가구 없는 사용자 N
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000008a1', 'b7v-guardian-a@example.com'),
  ('00000000-0000-0000-0000-0000000008b1', 'b7v-guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000008c1', 'b7v-staff-a@example.com'),
  ('00000000-0000-0000-0000-0000000008c2', 'b7v-staff-b@example.com'),
  ('00000000-0000-0000-0000-0000000008c3', 'b7v-staff-none@example.com'),
  ('00000000-0000-0000-0000-0000000008d1', 'b7v-no-household@example.com');

-- auth.users 트리거가 보호자 행을 만들므로, 역할만 맞춘다.
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000008c1', 'staff'),
  ('00000000-0000-0000-0000-0000000008c2', 'staff'),
  ('00000000-0000-0000-0000-0000000008c3', 'staff')
on conflict (id) do update set role = excluded.role;

insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000008aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000008bb', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000008a1', '10000000-0000-0000-0000-0000000008aa'),
  ('00000000-0000-0000-0000-0000000008c1', '10000000-0000-0000-0000-0000000008aa'),
  ('00000000-0000-0000-0000-0000000008b1', '10000000-0000-0000-0000-0000000008bb'),
  ('00000000-0000-0000-0000-0000000008c2', '10000000-0000-0000-0000-0000000008bb');

-- 가구 A: V1 보호자 단계 무응답(open), V2 기관 단계 비상(acknowledged), V3 닫힌 알림(normal)
-- 가구 B: VB 기관 단계 비상(open)
insert into public.alerts (id, household_id, kind, stage, state, test_mode, created_at, closed_at, close_reason) values
  ('20000000-0000-0000-0000-0000000008a1', '10000000-0000-0000-0000-0000000008aa', 'no_response', 'guardian', 'open',
    false, now() - interval '1 hour', null, null),
  ('20000000-0000-0000-0000-0000000008a2', '10000000-0000-0000-0000-0000000008aa', 'emergency', 'agency', 'acknowledged',
    false, now() - interval '1 hour', null, null),
  ('20000000-0000-0000-0000-0000000008a3', '10000000-0000-0000-0000-0000000008aa', 'no_response', 'guardian', 'closed',
    false, now() - interval '2 hours', now() - interval '90 minutes', 'normal'),
  ('20000000-0000-0000-0000-0000000008b1', '10000000-0000-0000-0000-0000000008bb', 'emergency', 'agency', 'open',
    false, now() - interval '1 hour', null, null);

-- 가구 B의 결과는 postgres로 넣는다 (가구별 읽기 시험용).
insert into public.visit_results (alert_id, member_id, visited_at, met_with, reason, memo, notify_guardian) values
  ('20000000-0000-0000-0000-0000000008b1', '00000000-0000-0000-0000-0000000008c2', now() - interval '10 minutes',
    'self', 'normal', null, false);


-- 1. request_visit
set local role authenticated;

-- 보호자 A: 보호자 단계 알림에 방문 요청 → visit_requested, 기관 단계로 올림
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}';

select results_eq(
  $$ select state, stage from public.request_visit('20000000-0000-0000-0000-0000000008a1') $$,
  $$ values ('visit_requested'::text, 'agency'::text) $$,
  '보호자 A: 보호자 단계 알림에 방문을 요청하면 visit_requested가 되고 기관 단계로 올라간다'
);
select results_eq(
  $$
    select actor, member_id, type
    from public.alert_actions
    where alert_id = '20000000-0000-0000-0000-0000000008a1'
    order by created_at
  $$,
  $$ values
    ('member'::text, '00000000-0000-0000-0000-0000000008a1'::uuid, 'visit_requested'::text),
    ('system', null, 'notified_agency') $$,
  '보호자 A: 사람 visit_requested 기록과 시스템 notified_agency 기록이 차례로 남는다'
);
select results_eq(
  $$ select state, stage from public.request_visit('20000000-0000-0000-0000-0000000008a1') $$,
  $$ values ('visit_requested'::text, 'agency'::text) $$,
  '보호자 A: 이미 방문 요청한 알림에 다시 부르면 그대로 돌려준다'
);
select is(
  (select count(*)::int from public.alert_actions where alert_id = '20000000-0000-0000-0000-0000000008a1'),
  2,
  '보호자 A: 다시 불러도 처리 기록이 늘지 않는다'
);
select throws_ok(
  $$ select public.request_visit('20000000-0000-0000-0000-0000000008a3') $$,
  'P0001', 'alert_already_closed',
  '닫힌 알림에 방문 요청하면 alert_already_closed'
);
select throws_ok(
  $$ select public.request_visit('20000000-0000-0000-0000-0000000008b1') $$,
  'P0001', 'alert_not_found',
  '보호자 A: 다른 가구 알림에 방문 요청하면 alert_not_found'
);
select throws_ok(
  $$ select public.request_visit('20000000-0000-0000-0000-0000000008ff') $$,
  'P0001', 'alert_not_found',
  '없는 알림이면 alert_not_found'
);

-- 담당자 A: 기관 단계 확인된 알림에 방문 요청 → 단계는 그대로, notified_agency 없음
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c1", "role": "authenticated"}';

select results_eq(
  $$ select state, stage from public.request_visit('20000000-0000-0000-0000-0000000008a2') $$,
  $$ values ('visit_requested'::text, 'agency'::text) $$,
  '담당자 A: acknowledged 알림에 방문을 요청하면 visit_requested가 된다'
);
select results_eq(
  $$ select actor, member_id, type from public.alert_actions where alert_id = '20000000-0000-0000-0000-0000000008a2' $$,
  $$ values ('member'::text, '00000000-0000-0000-0000-0000000008c1'::uuid, 'visit_requested'::text) $$,
  '담당자 A: 이미 기관 단계이면 notified_agency를 다시 남기지 않는다'
);
select throws_ok(
  $$ update public.alerts set state = 'visit_requested' where id = '20000000-0000-0000-0000-0000000008a1' $$,
  '42501', null,
  '담당자 A: 알림 상태를 직접 바꾸지 못한다'
);

-- 배정되지 않은 담당자 C
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c3", "role": "authenticated"}';
select throws_ok(
  $$ select public.request_visit('20000000-0000-0000-0000-0000000008a1') $$,
  'P0001', 'alert_not_found',
  '배정되지 않은 담당자: 방문 요청하면 alert_not_found'
);


-- 2. submit_visit_result 입력 검사
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}';
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal', now(), 'self', '', false) $$,
  'P0001', 'not_staff',
  '보호자가 방문 결과를 넣으면 not_staff'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008d1", "role": "authenticated"}';
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal', now(), 'self', '', false) $$,
  'P0001', 'not_staff',
  '가구 없는 사용자가 방문 결과를 넣으면 not_staff'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c1", "role": "authenticated"}';
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'visited', now(), 'self', '', false) $$,
  'P0001', 'invalid_reason',
  '정해지지 않은 사유는 invalid_reason'
);
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', null, now(), 'self', '', false) $$,
  'P0001', 'invalid_reason',
  '사유가 없으면 invalid_reason'
);
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal', now(), 'friend', '', false) $$,
  'P0001', 'invalid_input',
  '정해지지 않은 met_with는 invalid_input'
);
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal', now(), 'self', repeat('가', 501), false) $$,
  'P0001', 'invalid_input',
  '500자를 넘는 메모는 invalid_input'
);
select throws_ok(
  $$
    select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal',
      now() - interval '61 minutes', 'self', '', false)
  $$,
  'P0001', 'invalid_input',
  '알림이 생기기 전의 방문 시각은 invalid_input'
);
select throws_ok(
  $$
    select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal',
      now() + interval '6 minutes', 'self', '', false)
  $$,
  'P0001', 'invalid_input',
  '지금 + 5분보다 늦은 방문 시각은 invalid_input'
);
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal', null, 'self', '', false) $$,
  'P0001', 'invalid_input',
  '방문 시각이 없으면 invalid_input'
);
select throws_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000008b1', 'normal', now(), 'self', '', false) $$,
  'P0001', 'alert_not_found',
  '담당자 A: 배정되지 않은 가구 B의 알림이면 alert_not_found'
);
select is_empty(
  $$ select alert_id from public.visit_results where alert_id = '20000000-0000-0000-0000-0000000008a1' $$,
  '거절된 입력은 결과를 남기지 않는다'
);


-- 3. submit_visit_result: 열린 알림 (V1, visit_requested)
select results_eq(
  $$
    select alert_id, member_id, visited_at, met_with, reason, memo, notify_guardian
    from public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'hospital',
      now() - interval '30 minutes',
      'family', E'  병원으로 모심\n ', true)
  $$,
  $$ values (
    '20000000-0000-0000-0000-0000000008a1'::uuid, '00000000-0000-0000-0000-0000000008c1'::uuid,
    now() - interval '30 minutes', 'family'::text, 'hospital'::text, '병원으로 모심'::text, true) $$,
  '담당자 A: 방문 결과를 넣고 그 행을 돌려준다 (메모는 앞뒤 공백·줄바꿈을 지운다)'
);
select results_eq(
  $$
    select state, close_reason, closed_at is not null
    from public.alerts where id = '20000000-0000-0000-0000-0000000008a1'
  $$,
  $$ values ('closed'::text, 'hospital'::text, true) $$,
  '열린 알림은 방문 결과의 사유로 닫힌다'
);
select results_eq(
  $$
    select actor, member_id, type
    from public.alert_actions
    where alert_id = '20000000-0000-0000-0000-0000000008a1'
    order by created_at
  $$,
  $$ values
    ('member'::text, '00000000-0000-0000-0000-0000000008a1'::uuid, 'visit_requested'::text),
    ('system', null, 'notified_agency'),
    ('member', '00000000-0000-0000-0000-0000000008c1', 'visit_result'),
    ('member', '00000000-0000-0000-0000-0000000008c1', 'closed') $$,
  '담당자 A의 visit_result와 closed 기록이 차례로 남는다'
);

-- 다시 넣으면 마지막 입력으로 바꾸고, 알림은 다시 닫지 않는다
select results_eq(
  $$
    select met_with, reason, memo, notify_guardian
    from public.submit_visit_result('20000000-0000-0000-0000-0000000008a1', 'normal', now(), 'self', E' \n ', null)
  $$,
  $$ values ('self'::text, 'normal'::text, null::text, false) $$,
  '다시 넣으면 결과를 바꾼다 (빈 메모는 null, notify_guardian이 null이면 false)'
);
select is(
  (select count(*)::int from public.visit_results where alert_id = '20000000-0000-0000-0000-0000000008a1'),
  1,
  '알림마다 결과는 한 행이다'
);
select is(
  (select close_reason from public.alerts where id = '20000000-0000-0000-0000-0000000008a1'),
  'hospital',
  '이미 닫힌 알림의 close_reason은 다시 넣어도 바뀌지 않는다'
);
select results_eq(
  $$
    select type, count(*)::int
    from public.alert_actions
    where alert_id = '20000000-0000-0000-0000-0000000008a1' and actor = 'member'
    group by type
    order by type
  $$,
  $$ values ('closed'::text, 1), ('visit_requested', 1), ('visit_result', 2) $$,
  '다시 넣으면 visit_result만 하나 더 남고 closed는 남지 않는다'
);


-- 4. submit_visit_result: 이미 닫힌 알림 (V3, 10절 18번)
select results_eq(
  $$
    select reason, memo
    from public.submit_visit_result('20000000-0000-0000-0000-0000000008a3', 'false_alarm',
      now() - interval '100 minutes', 'none', '부재', false)
  $$,
  $$ values ('false_alarm'::text, '부재'::text) $$,
  '닫힌 알림에도 방문 결과를 넣는다'
);
select results_eq(
  $$ select state, close_reason from public.alerts where id = '20000000-0000-0000-0000-0000000008a3' $$,
  $$ values ('closed'::text, 'normal'::text) $$,
  '닫힌 알림의 close_reason은 바뀌지 않는다 (두 사유를 대시보드가 함께 보인다)'
);
select results_eq(
  $$ select type from public.alert_actions where alert_id = '20000000-0000-0000-0000-0000000008a3' $$,
  $$ values ('visit_result'::text) $$,
  '닫힌 알림에는 visit_result 기록만 남는다'
);

select throws_ok(
  $$
    insert into public.visit_results (alert_id, member_id, visited_at, met_with, reason)
    values ('20000000-0000-0000-0000-0000000008a2', '00000000-0000-0000-0000-0000000008c1', now(), 'self', 'normal')
  $$,
  '42501', null,
  '담당자 A: visit_results에 직접 쓰지 못한다'
);
select throws_ok(
  $$ delete from public.visit_results where alert_id = '20000000-0000-0000-0000-0000000008a1' $$,
  '42501', null,
  '담당자 A: visit_results를 직접 지우지 못한다'
);


-- 5. 가구별 읽기 (I3 10절 2번)
select set_eq(
  $$ select alert_id from public.visit_results $$,
  array['20000000-0000-0000-0000-0000000008a1', '20000000-0000-0000-0000-0000000008a3']::uuid[],
  '담당자 A: 배정된 가구 A의 결과만 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}';
select set_eq(
  $$ select alert_id from public.visit_results $$,
  array['20000000-0000-0000-0000-0000000008a1', '20000000-0000-0000-0000-0000000008a3']::uuid[],
  '보호자 A: 자기 가구 A의 결과만 읽는다 (가구 B 0행)'
);
select results_eq(
  $$
    select alert_id, member_id, met_with, reason, memo, notify_guardian, created_at is not null
    from public.visit_results
    where alert_id = '20000000-0000-0000-0000-0000000008a3'
  $$,
  $$ values (
    '20000000-0000-0000-0000-0000000008a3'::uuid, '00000000-0000-0000-0000-0000000008c1'::uuid,
    'none'::text, 'false_alarm'::text, '부재'::text, false, true) $$,
  '보호자 A: 대시보드가 읽는 열(메모 포함)을 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008b1", "role": "authenticated"}';
select set_eq(
  $$ select alert_id from public.visit_results $$,
  array['20000000-0000-0000-0000-0000000008b1']::uuid[],
  '보호자 B: 자기 가구 B의 결과만 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c2", "role": "authenticated"}';
select set_eq(
  $$ select alert_id from public.visit_results $$,
  array['20000000-0000-0000-0000-0000000008b1']::uuid[],
  '담당자 B: 배정된 가구 B의 결과만 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c3", "role": "authenticated"}';
select is_empty($$ select alert_id from public.visit_results $$, '배정되지 않은 담당자: 0행');

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008d1", "role": "authenticated"}';
select is_empty($$ select alert_id from public.visit_results $$, '가구 없는 사용자: 0행');

reset role;
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select alert_id from public.visit_results $$, '42501', null, 'anon: visit_results를 읽지 못한다');
select throws_ok(
  $$ select public.request_visit('20000000-0000-0000-0000-0000000008a2') $$,
  '42501', null,
  'anon: request_visit을 부르지 못한다'
);

reset role;

select * from finish();
rollback;
