-- B4 알림 단계 올림 시험. 실행: supabase test db --workdir software/backend
-- 기준: PRD S2-1, I3 5절 단계 규칙, 2026.12.17 결정 9번(누가 확인하든 멈춘다)·13번(시험 모드도 같은 경로).
-- 알림은 postgres로 직접 넣고 받은 시각(created_at)을 now() 기준으로 정한다. 올림 함수도 같은 now()를 쓴다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

-- 준비 (postgres 권한): 가구 하나에 보호자와 담당자
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000004a1', 'b4-guardian@example.com'),
  ('00000000-0000-0000-0000-0000000004c1', 'b4-staff@example.com');
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000004a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000004c1', 'staff')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values ('10000000-0000-0000-0000-0000000004aa', '시험 가구 B4');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000004a1', '10000000-0000-0000-0000-0000000004aa'),
  ('00000000-0000-0000-0000-0000000004c1', '10000000-0000-0000-0000-0000000004aa');

-- 알림 ID의 끝 두 자리로 경우를 가른다.
--   01 무응답, 31분 전, 아무도 확인 안 함 → 올린다
--   02 무응답, 29분 전 → 아직
--   03 무응답, 40분 전, 보호자가 확인함 → 멈춤
--   04 무응답, 40분 전, 담당자가 확인함 → 멈춤 (누가 확인하든)
--   05 무응답, 40분 전, 상태는 open이지만 확인 기록이 있음 → 멈춤
--   06 무응답, 40분 전, 방문 요청 → 멈춤
--   07 무응답, 40분 전, 닫힘 → 그대로
--   08 고온, 40분 전 → 온도는 B4로 올리지 않는다 (특보 연동 B10 전)
--   09 끊김, 40분 전 → 끊김은 B5가 6시간에 올린다
--   10 비상, 40분 전, 처음부터 기관 단계 → 그대로
--   11 무응답, 31분 전, 시험 모드 → 올린다
insert into public.alerts (id, household_id, kind, stage, state, test_mode, created_at, closed_at, close_reason) values
  ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'open', false, now() - interval '31 minutes', null, null),
  ('40000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'open', false, now() - interval '29 minutes', null, null),
  ('40000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'acknowledged', false, now() - interval '40 minutes', null, null),
  ('40000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'acknowledged', false, now() - interval '40 minutes', null, null),
  ('40000000-0000-0000-0000-000000000005', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'open', false, now() - interval '40 minutes', null, null),
  ('40000000-0000-0000-0000-000000000006', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'visit_requested', false, now() - interval '40 minutes', null, null),
  ('40000000-0000-0000-0000-000000000007', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'closed', false, now() - interval '40 minutes', now() - interval '35 minutes', 'outing'),
  ('40000000-0000-0000-0000-000000000008', '10000000-0000-0000-0000-0000000004aa', 'temp_high', 'guardian', 'open', false, now() - interval '40 minutes', null, null),
  ('40000000-0000-0000-0000-000000000009', '10000000-0000-0000-0000-0000000004aa', 'offline', 'guardian', 'open', false, now() - interval '40 minutes', null, null),
  ('40000000-0000-0000-0000-000000000010', '10000000-0000-0000-0000-0000000004aa', 'emergency', 'agency', 'open', false, now() - interval '40 minutes', null, null),
  ('40000000-0000-0000-0000-000000000011', '10000000-0000-0000-0000-0000000004aa', 'no_response', 'guardian', 'open', true, now() - interval '31 minutes', null, null);

insert into public.alert_actions (alert_id, actor, member_id, type, created_at) values
  ('40000000-0000-0000-0000-000000000003', 'member', '00000000-0000-0000-0000-0000000004a1', 'acknowledged', now() - interval '35 minutes'),
  ('40000000-0000-0000-0000-000000000004', 'member', '00000000-0000-0000-0000-0000000004c1', 'acknowledged', now() - interval '35 minutes'),
  ('40000000-0000-0000-0000-000000000005', 'member', '00000000-0000-0000-0000-0000000004a1', 'acknowledged', now() - interval '35 minutes');


select lives_ok($$ select private.escalate_no_response_alerts() $$, '단계 올림이 돈다');
select lives_ok($$ select private.escalate_no_response_alerts() $$, '단계 올림을 다시 돌려도 오류가 없다');

select results_eq(
  $$
    select right(id::text, 2), stage, state
    from public.alerts where household_id = '10000000-0000-0000-0000-0000000004aa'
    order by id
  $$,
  $$
    values ('01', 'agency', 'open'), ('02', 'guardian', 'open'), ('03', 'guardian', 'acknowledged'),
      ('04', 'guardian', 'acknowledged'), ('05', 'guardian', 'open'), ('06', 'guardian', 'visit_requested'),
      ('07', 'guardian', 'closed'), ('08', 'guardian', 'open'), ('09', 'guardian', 'open'), ('10', 'agency', 'open'),
      ('11', 'agency', 'open')
  $$,
  '30분 동안 아무도 확인하지 않은 보호자 단계 무응답 알림(시험 모드 포함)만 기관 단계로 올린다. 보호자든 담당자든 확인하면 멈춘다'
);

select bag_eq(
  $$
    select right(a.id::text, 2), x.actor, x.member_id
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.household_id = '10000000-0000-0000-0000-0000000004aa' and x.type = 'notified_agency'
  $$,
  $$ values ('01', 'system', null::uuid), ('11', 'system', null) $$,
  '올린 알림마다 시스템 notified_agency 기록이 하나 남는다 (두 번 돌려도 하나)'
);

set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000004a1", "role": "authenticated"}';
select throws_ok(
  $$ select private.escalate_no_response_alerts() $$,
  '42501', null,
  '앱 사용자는 단계 올림 함수를 부르지 못한다'
);
reset role;

select * from finish();
rollback;
