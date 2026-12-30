-- B3 알림 생성 시험. 실행: supabase test db --workdir software/backend
-- 기록은 수신 함수(service_role)처럼 records에 on conflict do nothing으로 넣는다. 대부분 한 행씩 넣고,
-- 4절은 수신 함수처럼 묶음 하나를 한 문장으로 넣는다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다. 개수는 이 시험의 기기로 좁혀 센다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(50);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 기기 b3-dev-a·b3-dev-a2·b3-dev-move·b3-dev-c·b3-dev-late / 가구 B: 기기 b3-dev-b
-- 가구에 등록되지 않은 기기 b3-dev-none
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000003a1', 'b3-guardian-a@example.com');
-- auth.users 트리거가 보호자 행을 만든다. 역할만 맞춘다.
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000003a1', 'guardian')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000003aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000003bb', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000003a1', '10000000-0000-0000-0000-0000000003aa');
insert into public.devices (device_id, token_hash, household_id) values
  ('b3-dev-a', 'test-hash', '10000000-0000-0000-0000-0000000003aa'),
  ('b3-dev-a2', 'test-hash', '10000000-0000-0000-0000-0000000003aa'),
  ('b3-dev-move', 'test-hash', '10000000-0000-0000-0000-0000000003aa'),
  ('b3-dev-b', 'test-hash', '10000000-0000-0000-0000-0000000003bb'),
  ('b3-dev-none', 'test-hash', null),
  ('b3-dev-c', 'test-hash', '10000000-0000-0000-0000-0000000003aa'),
  ('b3-dev-late', 'test-hash', '10000000-0000-0000-0000-0000000003aa');

-- 알림의 가구는 기록이 생긴 시각의 배정으로 정한다. 트리거는 배정을 now()에 열므로, 늦게 도착한 기록(발생 시각이 now()보다
-- 이름)도 가구를 찾게 배정 시작을 7일 앞으로 옮긴다. b3-dev-late는 1시간 전부터 배정된 기기다.
update public.device_assignments set valid_from = now() - interval '7 days'
where device_id like 'b3-dev-%' and device_id <> 'b3-dev-late';
update public.device_assignments set valid_from = now() - interval '1 hour'
where device_id = 'b3-dev-late';

-- 사건 기록 하나를 수신 함수와 같은 모양으로 넣는다.
create function pg_temp.b3_event(device text, boot bigint, seq bigint, name text, t_ms bigint, test_mode boolean)
returns void
language sql
as $$
  insert into public.records (device_id, boot_id, seq, type, name, value, t_ms, test_mode, data)
  values (device, boot, seq, 'event', name, 0, t_ms, test_mode,
    jsonb_build_object('seq', seq, 'type', 'event', 'name', name, 'value', 0, 't_ms', t_ms))
  on conflict (device_id, boot_id, seq) do nothing
$$;

-- 움직임 기록 하나를 넣는다 (시험 모드).
create function pg_temp.b3_motion(device text, boot bigint, seq bigint, value integer, t_ms bigint)
returns void
language sql
as $$
  insert into public.records (device_id, boot_id, seq, type, value, t_ms, test_mode, data)
  values (device, boot, seq, 'motion', value, t_ms, true, '{"type": "motion"}')
  on conflict (device_id, boot_id, seq) do nothing
$$;

-- now()에서 ago만큼 앞선 발생 시각(t_ms, 밀리초).
create function pg_temp.b3_ms(ago interval)
returns bigint
language sql
as $$
  select (extract(epoch from now() - ago) * 1000)::bigint
$$;

select has_trigger('public', 'records', 'records_create_alert', 'records에 알림 생성 트리거가 있다');


-- 1. 알림이 필요한 사건으로 알림을 만든다 (service_role)
set local role service_role;

select pg_temp.b3_event('b3-dev-a', 1, 10, 'emergency', 1795993076293, false);
select results_eq(
  $$
    select household_id, kind, stage, state, test_mode, device_id, boot_id, seq, occurred_at
    from public.alerts where device_id = 'b3-dev-a' and boot_id = 1 and seq = 10
  $$,
  $$
    values ('10000000-0000-0000-0000-0000000003aa'::uuid, 'emergency', 'agency', 'open', false,
      'b3-dev-a', 1::bigint, 10::bigint, to_timestamp(1795993076293 / 1000.0))
  $$,
  'emergency: 기관 단계 비상 알림을 만들고 기록 열쇠와 발생 시각(t_ms)을 남긴다'
);

select pg_temp.b3_event('b3-dev-a', 1, 10, 'emergency', 1795993076299, false);
select is(
  (select count(*) from public.alerts where device_id = 'b3-dev-a' and boot_id = 1 and seq = 10),
  1::bigint,
  '다시 보낸 기록으로는 알림이 다시 생기지 않는다'
);

select pg_temp.b3_event('b3-dev-a', 1, 11, 'check_no_response', 1795993080000, false);
select pg_temp.b3_event('b3-dev-a', 1, 12, 'temp_high', 1795993090000, false);
select pg_temp.b3_event('b3-dev-a', 1, 13, 'temp_low', 1795993100000, false);
select set_eq(
  $$ select seq, kind, stage, state from public.alerts where device_id = 'b3-dev-a' and boot_id = 1 and seq in (11, 12, 13) $$,
  $$ values (11::bigint, 'no_response', 'guardian', 'open'), (12, 'temp_high', 'guardian', 'open'), (13, 'temp_low', 'guardian', 'open') $$,
  'check_no_response·temp_high·temp_low: 보호자 단계 알림을 만든다'
);

select pg_temp.b3_event('b3-dev-a', 1, 16, 'emergency', 1795993110000, false);
select pg_temp.b3_event('b3-dev-a', 2, 1, 'emergency', null, true);
select set_eq(
  $$
    select a.boot_id, a.seq, x.type, x.member_id
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id and x.type <> 'notified_agency'
    where a.device_id = 'b3-dev-a' and a.kind = 'emergency'
  $$,
  $$ values (1::bigint, 10::bigint, 'emergency_repeated', null::uuid), (2, 1, null, null) $$,
  'emergency: 같은 부팅에 열린 비상이 있으면 처리 기록만 남기고, 다른 부팅의 비상은 새 알림을 만든다'
);

select results_eq(
  $$ select test_mode, occurred_at from public.alerts where device_id = 'b3-dev-a' and boot_id = 2 and seq = 1 $$,
  $$ values (true, null::timestamptz) $$,
  '시험 모드 기록의 알림에는 시험 표시가 붙고, 기기가 시각을 못 맞췄으면 발생 시각은 비어 있다'
);

-- b3-dev-a 부팅 7: 비상 1 → 다시 2 → (보호자가 1을 닫음) → 비상 3 → 기기가 알림 상태를 풂 4 → 비상 5
--                  → (보호자가 5를 방금 확인함) → 다시 6. 확인한 지 10분이 지난 비상은 1-1절에서 본다.
select pg_temp.b3_event('b3-dev-a', 7, 1, 'emergency', null, false);
select pg_temp.b3_event('b3-dev-a', 7, 2, 'emergency', null, false);
reset role;
update public.alerts set state = 'closed', closed_at = now(), close_reason = 'false_alarm'
where device_id = 'b3-dev-a' and boot_id = 7 and seq = 1;
set local role service_role;
select pg_temp.b3_event('b3-dev-a', 7, 3, 'emergency', null, false);
select pg_temp.b3_event('b3-dev-a', 7, 4, 'alert_closed', null, false);
select pg_temp.b3_event('b3-dev-a', 7, 5, 'emergency', null, false);
reset role;
update public.alerts set state = 'acknowledged' where device_id = 'b3-dev-a' and boot_id = 7 and seq = 5;
insert into public.alert_actions (alert_id, actor, member_id, type)
select id, 'member', '00000000-0000-0000-0000-0000000003a1', 'acknowledged'
from public.alerts where device_id = 'b3-dev-a' and boot_id = 7 and seq = 5;
set local role service_role;
select pg_temp.b3_event('b3-dev-a', 7, 6, 'emergency', null, false);
select set_eq(
  $$
    select a.seq, a.state, x.type
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id and x.type not in ('notified_agency', 'acknowledged')
    where a.device_id = 'b3-dev-a' and a.boot_id = 7
  $$,
  $$ values (1::bigint, 'closed', 'emergency_repeated'), (3, 'open', null), (5, 'acknowledged', 'emergency_repeated') $$,
  'emergency: 보호자가 닫았거나 기기가 알림 상태를 풀었으면 새 알림을 만들고, 다시 온 비상은 가장 나중 비상 알림(방금 확인함 포함)에 합친다'
);


-- 1-1. 확인만 하고 닫지 않은 비상 (B6_푸시.md 2.4절). 기기 b3-dev-h는 가구 B의 기기다.
-- 부팅마다 비상 1을 만들고 사람이 처리한 뒤(p_ago 전) 비상 2를 누른다.
reset role;
insert into public.devices (device_id, token_hash, household_id) values
  ('b3-dev-h', 'test-hash', '10000000-0000-0000-0000-0000000003bb');
create function pg_temp.b3_handled(p_boot bigint, p_type text, p_ago interval)
returns void
language sql
as $$
  update public.alerts set state = p_type where device_id = 'b3-dev-h' and boot_id = p_boot and seq = 1;
  insert into public.alert_actions (alert_id, actor, member_id, type, created_at)
  select id, 'member', '00000000-0000-0000-0000-0000000003a1', p_type, now() - p_ago
  from public.alerts where device_id = 'b3-dev-h' and boot_id = p_boot and seq = 1
$$;
-- 그 부팅의 비상 알림(seq)과 알림마다 emergency_repeated 수
create function pg_temp.b3_emergencies(p_boot bigint)
returns table (seq bigint, repeated bigint)
language sql
as $$
  select a.seq, (select count(*) from public.alert_actions x where x.alert_id = a.id and x.type = 'emergency_repeated')
  from public.alerts a where a.device_id = 'b3-dev-h' and a.boot_id = p_boot order by a.seq
$$;

select pg_temp.b3_event('b3-dev-h', b, 1, 'emergency', null, false) from generate_series(1, 8) b;
select pg_temp.b3_handled(1, 'acknowledged', '9 minutes 59 seconds');
select pg_temp.b3_handled(2, 'acknowledged', '10 minutes');
select pg_temp.b3_handled(3, 'visit_requested', '9 minutes 59 seconds');
select pg_temp.b3_handled(4, 'visit_requested', '10 minutes');
select pg_temp.b3_handled(5, 'acknowledged', '3 days');
select pg_temp.b3_handled(5, 'visit_requested', '5 minutes');
select pg_temp.b3_handled(6, 'acknowledged', '3 days');
insert into public.alert_actions (alert_id, actor, type)
select id, 'system', 'notified_guardian' from public.alerts where device_id = 'b3-dev-h' and boot_id = 6;
update public.alerts set created_at = now() - interval '3 days' where device_id = 'b3-dev-h' and boot_id = 7;
update public.alerts set state = 'acknowledged' where device_id = 'b3-dev-h' and boot_id = 8;
set local role service_role;
select pg_temp.b3_event('b3-dev-h', b, 2, 'emergency', null, false) from generate_series(1, 8) b;

select results_eq($$ select * from pg_temp.b3_emergencies(1) $$, $$ values (1::bigint, 1::bigint) $$,
  '확인한 지 10분이 안 된 비상에는 합친다');
select results_eq($$ select * from pg_temp.b3_emergencies(2) $$, $$ values (1::bigint, 0::bigint), (2, 0) $$,
  '확인한 지 10분이 지났으면 새 비상 알림을 만든다');
select results_eq($$ select * from pg_temp.b3_emergencies(3) $$, $$ values (1::bigint, 1::bigint) $$,
  '방문을 요청한 지 10분이 안 된 비상에는 합친다');
select results_eq($$ select * from pg_temp.b3_emergencies(4) $$, $$ values (1::bigint, 0::bigint), (2, 0) $$,
  '방문을 요청한 지 10분이 지났으면 새 비상 알림을 만든다');
select results_eq($$ select * from pg_temp.b3_emergencies(5) $$, $$ values (1::bigint, 1::bigint) $$,
  '사람 처리가 여럿이면 마지막 처리부터 10분을 센다');
select results_eq($$ select * from pg_temp.b3_emergencies(6) $$, $$ values (1::bigint, 0::bigint), (2, 0) $$,
  '시스템 기록은 사람 처리로 세지 않는다');
select results_eq($$ select * from pg_temp.b3_emergencies(7) $$, $$ values (1::bigint, 1::bigint) $$,
  '아무도 확인하지 않은 비상에는 오래됐어도 합친다 (B6가 다시 알린다)');
select results_eq($$ select * from pg_temp.b3_emergencies(8) $$, $$ values (1::bigint, 0::bigint), (2, 0) $$,
  '확인됨인데 사람의 처리 기록이 없으면 새 비상 알림을 만든다');
select pg_temp.b3_event('b3-dev-h', 2, 1, 'emergency', null, false);
select pg_temp.b3_event('b3-dev-h', 2, 2, 'emergency', null, false);
select results_eq($$ select * from pg_temp.b3_emergencies(2) $$, $$ values (1::bigint, 0::bigint), (2, 0) $$,
  '기기가 같은 기록을 다시 보내도 새 알림이나 처리 기록이 생기지 않는다');
select pg_temp.b3_event('b3-dev-h', 2, 3, 'emergency', null, false);
select results_eq($$ select * from pg_temp.b3_emergencies(2) $$, $$ values (1::bigint, 0::bigint), (2, 1) $$,
  '새 알림이 생긴 뒤의 누름은 새 알림에 합친다');

-- 미끼 (비상 합치기의 기기·부팅 조건): 같은 가구 다른 기기 b3-dev-a2 부팅 8의 열린 비상 1, b3-dev-a 부팅 2의 열린 비상 1,
-- 다른 기기의 alert_closed(부팅 8의 3), 다른 부팅의 alert_closed(부팅 9의 3), 같은 묶음에서 뒤에 오는 alert_closed(부팅 8의 6)
select pg_temp.b3_event('b3-dev-a2', 8, 1, 'emergency', null, false);
select pg_temp.b3_event('b3-dev-a', 8, 2, 'emergency', null, false);
select pg_temp.b3_event('b3-dev-a2', 8, 3, 'alert_closed', null, false);
select pg_temp.b3_event('b3-dev-a', 9, 3, 'alert_closed', null, false);
select pg_temp.b3_event('b3-dev-a', 8, 4, 'emergency', null, false);
insert into public.records (device_id, boot_id, seq, type, name, value, test_mode, data) values
  ('b3-dev-a', 8, 5, 'event', 'emergency', 0, false, '{"type": "event"}'),
  ('b3-dev-a', 8, 6, 'event', 'alert_closed', 0, false, '{"type": "event"}')
on conflict (device_id, boot_id, seq) do nothing;
select results_eq(
  $$
    select a.device_id, a.seq, count(x.id)
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id and x.type <> 'notified_agency'
    where a.boot_id = 8 and a.device_id in ('b3-dev-a', 'b3-dev-a2')
    group by a.device_id, a.seq
    order by a.device_id, a.seq
  $$,
  $$ values ('b3-dev-a', 2::bigint, 2::bigint), ('b3-dev-a2', 1, 0) $$,
  'emergency: 다른 기기·부팅의 비상 알림과 alert_closed, 같은 묶음에서 뒤에 오는 alert_closed로는 합치기를 바꾸지 않는다'
);

select pg_temp.b3_event('b3-dev-b', 1, 1, 'emergency', (extract(epoch from now()) * 1000)::bigint - 7200000, false);
select ok(
  (select created_at - occurred_at > interval '1 hour' from public.alerts where device_id = 'b3-dev-b' and boot_id = 1 and seq = 1),
  '늦게 도착한 비상도 알림을 만들고, 발생 시각과 받은 시각을 따로 남긴다'
);

select lives_ok(
  $$ select pg_temp.b3_event('b3-dev-b', 9, 1, 'emergency', -9007199254740991, false) $$,
  't_ms가 시각 범위를 벗어나도 기록 저장이 실패하지 않는다'
);
select pg_temp.b3_event('b3-dev-b', 10, 1, 'emergency', 253402300800000, false);
select results_eq(
  $$ select boot_id, kind, occurred_at from public.alerts where device_id = 'b3-dev-b' and boot_id in (9, 10) order by boot_id $$,
  $$ values (9::bigint, 'emergency', null::timestamptz), (10, 'emergency', null) $$,
  't_ms가 시각 범위(0 ~ 9999-12-31)를 벗어나면 발생 시각을 비워 두고 알림은 만든다'
);

select pg_temp.b3_event('b3-dev-none', 1, 1, 'emergency', 1795993076293, false);
select is_empty(
  $$ select id from public.alerts where device_id = 'b3-dev-none' $$,
  '가구에 등록되지 않은 기기의 사건으로는 알림을 만들지 않는다'
);
select isnt_empty(
  $$ select seq from public.records where device_id = 'b3-dev-none' and seq = 1 $$,
  '가구에 등록되지 않은 기기의 기록도 records에는 저장된다'
);

select pg_temp.b3_event('b3-dev-a', 3, 1, 'boot', null, false);
select pg_temp.b3_event('b3-dev-a', 3, 2, 'check_started', null, false);
select pg_temp.b3_event('b3-dev-a', 3, 3, 'check_ok', null, false);
select pg_temp.b3_event('b3-dev-a', 3, 4, 'button', null, false);
select pg_temp.b3_event('b3-dev-a', 3, 5, 'button_ignored_emergency', null, false);
select pg_temp.b3_event('b3-dev-a', 3, 6, 'alert_closed', null, false);
select pg_temp.b3_event('b3-dev-a', 3, 7, 'future_unknown_event', null, false);
insert into public.records (device_id, boot_id, seq, type, value, test_mode, data) values
  ('b3-dev-a', 3, 8, 'button', 1, false, '{"type": "button"}'),
  ('b3-dev-a', 3, 9, 'motion', 1, false, '{"type": "motion"}');
insert into public.records (device_id, boot_id, seq, type, name, test_mode, data) values
  ('b3-dev-a', 3, 10, 'env', 'emergency', false, '{"type": "env"}');
select is_empty(
  $$ select seq from public.alerts where device_id = 'b3-dev-a' and boot_id = 3 $$,
  '알림이 필요 없는 사건, 모르는 사건, event가 아닌 기록으로는 알림을 만들지 않는다'
);


-- 2. temp_normal은 이 기기·가구의 열린 온도 알림에 처리 기록을 남기고, 아무도 처리하지 않은 알림은 닫는다
-- 가구 A의 b3-dev-a: temp_high(1/12) 열림, temp_low(1/13) 확인함, temp_high(5/1) 받은 시각이 나중인 열림,
-- temp_high(5/2) 이미 닫힘
-- 미끼: 같은 가구 A의 다른 기기 b3-dev-a2 temp_high(1/1) 열림, 가구 B의 b3-dev-b temp_high(1/3) 열림
select pg_temp.b3_event('b3-dev-a2', 1, 1, 'temp_high', null, false);
select pg_temp.b3_event('b3-dev-b', 1, 3, 'temp_high', null, false);
reset role;
update public.alerts set state = 'acknowledged' where device_id = 'b3-dev-a' and boot_id = 1 and seq = 13;
insert into public.alerts (household_id, kind, stage, test_mode, device_id, boot_id, seq, created_at) values
  ('10000000-0000-0000-0000-0000000003aa', 'temp_high', 'guardian', false, 'b3-dev-a', 5, 1, now() + interval '1 second');
insert into public.alerts (household_id, kind, stage, test_mode, device_id, boot_id, seq, state, closed_at, close_reason) values
  ('10000000-0000-0000-0000-0000000003aa', 'temp_high', 'guardian', false, 'b3-dev-a', 5, 2, 'closed', now(), 'false_alarm');
set local role service_role;

select pg_temp.b3_event('b3-dev-a', 1, 14, 'temp_normal', 1795993200000, false);

select set_eq(
  $$
    select boot_id, seq, state, close_reason
    from public.alerts where device_id = 'b3-dev-a' and kind in ('temp_high', 'temp_low')
  $$,
  $$
    values (1::bigint, 12::bigint, 'closed', 'normal'), (1, 13, 'acknowledged', null), (5, 1, 'closed', 'normal'),
      (5, 2, 'closed', 'false_alarm')
  $$,
  'temp_normal: 열린 온도 알림은 종료(사유 normal)로 닫고, 확인함 상태의 알림은 사람이 닫도록 두고, 닫힌 알림은 그대로 둔다'
);
select ok(
  (select closed_at = created_at from public.alerts where device_id = 'b3-dev-a' and boot_id = 5 and seq = 1),
  'temp_normal: 받은 시각이 지금보다 늦은 알림도 오류 없이 닫는다 (종료 시각은 받은 시각보다 이르지 않다)'
);
select set_eq(
  $$
    select a.boot_id, a.seq, x.member_id, count(*)
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id in ('b3-dev-a', 'b3-dev-a2', 'b3-dev-b') and x.type = 'temp_normal'
    group by a.boot_id, a.seq, x.member_id
  $$,
  $$ values (1::bigint, 12::bigint, null::uuid, 1::bigint), (1, 13, null, 1), (5, 1, null, 1) $$,
  'temp_normal: 이 기기의 닫히지 않은 온도 알림마다 기기가 남긴 처리 기록(member_id 없음)을 하나씩 남긴다'
);
select set_eq(
  $$
    select a.device_id, a.state, count(x.id)
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id
    where a.device_id in ('b3-dev-a2', 'b3-dev-b') and a.kind in ('temp_high', 'temp_low')
    group by a.device_id, a.state
  $$,
  $$ values ('b3-dev-a2', 'open', 0::bigint), ('b3-dev-b', 'open', 0) $$,
  'temp_normal: 같은 가구의 다른 기기와 다른 가구의 온도 알림은 건드리지 않는다'
);
select set_eq(
  $$ select seq, state from public.alerts where device_id = 'b3-dev-a' and boot_id = 1 and seq in (10, 11) $$,
  $$ values (10::bigint, 'open'), (11, 'open') $$,
  'temp_normal: 비상·무응답 알림은 닫지 않는다'
);

select pg_temp.b3_event('b3-dev-move', 1, 1, 'temp_low', null, false);
select pg_temp.b3_event('b3-dev-move', 1, 2, 'emergency', null, false);
reset role;
update public.devices set household_id = '10000000-0000-0000-0000-0000000003bb' where device_id = 'b3-dev-move';
set local role service_role;
select pg_temp.b3_event('b3-dev-move', 1, 3, 'emergency', null, false);
select pg_temp.b3_event('b3-dev-move', 2, 1, 'temp_normal', null, false);
select set_eq(
  $$
    select a.household_id, a.seq, count(x.id)
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id and x.type <> 'notified_agency'
    where a.device_id = 'b3-dev-move' and a.kind = 'emergency'
    group by a.household_id, a.seq
  $$,
  $$ values ('10000000-0000-0000-0000-0000000003aa'::uuid, 2::bigint, 0::bigint), ('10000000-0000-0000-0000-0000000003bb', 3, 0) $$,
  'emergency: 다른 가구로 옮긴 기기의 비상은 이전 가구의 열린 비상 알림에 합치지 않고 새 가구에 알림을 만든다'
);
select results_eq(
  $$
    select a.household_id, a.state, count(x.id)
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id
    where a.device_id = 'b3-dev-move' and a.kind in ('temp_high', 'temp_low')
    group by a.household_id, a.state
  $$,
  $$ values ('10000000-0000-0000-0000-0000000003aa'::uuid, 'open', 0::bigint) $$,
  'temp_normal: 다른 가구로 옮긴 기기는 이전 가구의 온도 알림을 닫지 않는다'
);


-- 3. check_ok_late는 같은 부팅에서 바로 앞 check_no_response 기록의 알림에만 처리 기록을 남긴다
-- b3-dev-a 부팅 1: 무응답 20(열림) → 다른 사건 21, 움직임 22 → check_ok_late 23
--                  무응답 30(보호자가 닫음) → check_ok_late 31
--                  무응답 40 → check_ok_late 41 → 확인 시작 43 → (무응답 44는 큐가 넘쳐 버려짐) → check_ok_late 45
-- 미끼 (20과 23 사이의 번호, 조건 하나만 빠져도 잡히게): 부팅 1의 무응답 50(뒤에 생김, 먼저 넣음),
-- 같은 기기 부팅 4의 무응답 20·22, 가구 B 기기 부팅 1의 무응답 20·22
select pg_temp.b3_event('b3-dev-a', 1, 20, 'check_no_response', 1795993400000, false);
select pg_temp.b3_event('b3-dev-a', 1, 50, 'check_no_response', 1795993700000, false);
select pg_temp.b3_event('b3-dev-a', 4, 20, 'check_no_response', null, false);
select pg_temp.b3_event('b3-dev-a', 4, 22, 'check_no_response', null, false);
select pg_temp.b3_event('b3-dev-b', 1, 20, 'check_no_response', null, false);
select pg_temp.b3_event('b3-dev-b', 1, 22, 'check_no_response', null, false);
select pg_temp.b3_event('b3-dev-a', 1, 21, 'night', 1795993405000, false);
insert into public.records (device_id, boot_id, seq, type, value, test_mode, data) values
  ('b3-dev-a', 1, 22, 'motion', 1, false, '{"type": "motion"}');
select pg_temp.b3_event('b3-dev-a', 1, 23, 'check_ok_late', 1795993410000, false);
select pg_temp.b3_event('b3-dev-a', 1, 30, 'check_no_response', 1795993500000, false);
reset role;
update public.alerts set state = 'closed', closed_at = now(), close_reason = 'outing'
where device_id = 'b3-dev-a' and boot_id = 1 and seq = 30;
set local role service_role;
select pg_temp.b3_event('b3-dev-a', 1, 31, 'check_ok_late', 1795993600000, false);
select pg_temp.b3_event('b3-dev-a', 1, 40, 'check_no_response', null, false);
select pg_temp.b3_event('b3-dev-a', 1, 41, 'check_ok_late', null, false);
select pg_temp.b3_event('b3-dev-a', 1, 43, 'check_started', null, false);
select pg_temp.b3_event('b3-dev-a', 1, 45, 'check_ok_late', null, false);

select set_eq(
  $$
    select a.device_id, a.boot_id, a.seq, x.member_id, count(*)
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id in ('b3-dev-a', 'b3-dev-b') and x.type = 'check_ok_late'
    group by a.device_id, a.boot_id, a.seq, x.member_id
  $$,
  $$ values ('b3-dev-a', 1::bigint, 20::bigint, null::uuid, 1::bigint), ('b3-dev-a', 1, 30, null, 1), ('b3-dev-a', 1, 40, null, 1) $$,
  'check_ok_late: 같은 부팅에서 바로 앞 무응답 기록의 알림에만, 그 알림이 이미 닫혔어도 하나씩 남기고, 사이에 상태 기록이 있으면 남기지 않는다'
);
select is(
  (select state from public.alerts where device_id = 'b3-dev-a' and boot_id = 1 and seq = 20),
  'open',
  'check_ok_late: 무응답 알림은 닫지 않는다 (종료 사유는 보호자가 정한다)'
);

-- 큐가 넘쳐 사이 기록(3·4)이 버려진 경우. 무응답 1과 check_ok_late 5 사이의 상태 기록마다 부팅 하나:
-- 11 check_ok_late, 12 alert_closed, 13 emergency(비상 알림이 생김), 14 check_started, 15 check_ok, 16 button
select pg_temp.b3_event('b3-dev-a', b, 1, 'check_no_response', null, false) from generate_series(11, 16) b;
select pg_temp.b3_event('b3-dev-a', 11, 2, 'check_ok_late', null, false);
select pg_temp.b3_event('b3-dev-a', 12, 2, 'alert_closed', null, false);
select pg_temp.b3_event('b3-dev-a', 13, 2, 'emergency', null, false);
select pg_temp.b3_event('b3-dev-a', 14, 2, 'check_started', null, false);
select pg_temp.b3_event('b3-dev-a', 15, 2, 'check_ok', null, false);
select pg_temp.b3_event('b3-dev-a', 16, 2, 'button', null, false);
select pg_temp.b3_event('b3-dev-a', b, 5, 'check_ok_late', null, false) from generate_series(11, 16) b;
select results_eq(
  $$
    select a.boot_id, a.seq, a.kind, count(x.id)
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id and x.type = 'check_ok_late'
    where a.device_id = 'b3-dev-a' and a.boot_id between 11 and 16
    group by a.boot_id, a.seq, a.kind
    order by a.boot_id, a.seq
  $$,
  $$
    values (11::bigint, 1::bigint, 'no_response', 1::bigint), (12, 1, 'no_response', 0), (13, 1, 'no_response', 0),
      (13, 2, 'emergency', 0), (14, 1, 'no_response', 0), (15, 1, 'no_response', 0), (16, 1, 'no_response', 0)
  $$,
  'check_ok_late: 무응답 뒤 늦은 응답·알림 해제·비상·확인 시작·응답·버튼 기록이 있으면 그 무응답(과 비상) 알림에 붙지 않는다'
);

select pg_temp.b3_event('b3-dev-b', 2, 5, 'check_ok_late', null, false);
select is(
  (
    select count(*) from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id = 'b3-dev-b' and x.type = 'check_ok_late'
  ),
  0::bigint,
  'check_ok_late: 같은 부팅에 앞선 무응답 기록이 없으면 아무것도 남기지 않는다'
);


-- 4. 수신 함수처럼 묶음 하나를 한 문장으로 넣어도 같은 순서로 처리한다
insert into public.records (device_id, boot_id, seq, type, name, value, test_mode, data) values
  ('b3-dev-a', 6, 1, 'event', 'check_no_response', 0, false, '{"type": "event"}'),
  ('b3-dev-a', 6, 2, 'event', 'check_ok_late', 0, false, '{"type": "event"}'),
  ('b3-dev-a', 6, 3, 'event', 'temp_high', 0, false, '{"type": "event"}'),
  ('b3-dev-a', 6, 4, 'event', 'temp_normal', 0, false, '{"type": "event"}')
on conflict (device_id, boot_id, seq) do nothing;
select set_eq(
  $$
    select a.seq, a.kind, a.state, x.type
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id
    where a.device_id = 'b3-dev-a' and a.boot_id = 6
  $$,
  $$
    values (1::bigint, 'no_response', 'open', 'check_ok_late'), (3, 'temp_high', 'closed', 'temp_normal'),
      (3, 'temp_high', 'closed', 'closed')
  $$,
  '한 문장으로 넣은 묶음: 무응답 뒤 늦은 응답, 고온 뒤 정상 복귀를 차례대로 처리한다'
);


-- 5. B3 보완 (I3 5절): 시스템 처리 기록, 알림의 가구(배정 이력), 알림을 만들 때의 마지막 움직임과 확인 시작 시각
select results_eq(
  $$
    select x.type, x.actor, x.member_id
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id = 'b3-dev-a' and a.boot_id = 1 and a.seq = 10
    order by x.created_at
  $$,
  $$ values ('notified_agency', 'system', null::uuid), ('emergency_repeated', 'system', null) $$,
  'emergency: 새 비상 알림에는 시스템 notified_agency 기록을 하나 남기고, 다시 온 비상에는 남기지 않는다'
);
select results_eq(
  $$
    select x.type, x.actor, x.member_id
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id = 'b3-dev-a' and a.boot_id = 1 and a.seq = 12
    order by x.created_at
  $$,
  $$ values ('temp_normal', 'system', null::uuid), ('closed', 'system', null) $$,
  'temp_normal: 아무도 처리하지 않은 알림을 닫을 때 temp_normal 뒤에 시스템 closed 기록을 남긴다'
);
select is_empty(
  $$
    select x.id
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id like 'b3-dev-%'
      and x.type not in ('acknowledged', 'visit_requested') -- 사람 처리로 시험이 넣은 기록
      and (x.actor is distinct from 'system' or x.member_id is not null)
  $$,
  '트리거가 남긴 처리 기록은 모두 시스템 기록(actor = system, member_id 없음)이다'
);
select is(
  (
    select count(*)
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id = 'b3-dev-a' and a.boot_id = 1 and a.seq = 13 and x.type = 'closed'
  ),
  0::bigint,
  'temp_normal: 확인함 상태라 닫지 않은 알림에는 closed 기록을 남기지 않는다'
);

-- b3-dev-move는 2절에서 now()에 가구 A → B로 옮겼다 (A 구간은 [now() − 7일, now())).
-- 하루 전에 생긴 기록은 이전 가구 A, 발생 시각이 없는(받은 시각 now()) 기록은 새 가구 B의 알림이 된다.
select pg_temp.b3_event('b3-dev-move', 3, 1, 'emergency', pg_temp.b3_ms('1 day'), false);
select pg_temp.b3_event('b3-dev-move', 3, 2, 'temp_high', null, false);
select set_eq(
  $$ select seq, kind, household_id from public.alerts where device_id = 'b3-dev-move' and boot_id = 3 $$,
  $$
    values (1::bigint, 'emergency', '10000000-0000-0000-0000-0000000003aa'::uuid),
      (2, 'temp_high', '10000000-0000-0000-0000-0000000003bb')
  $$,
  '알림의 가구: 기록이 생긴 시각에 기기가 배정돼 있던 가구다 (옮기기 전에 생긴 기록은 이전 가구)'
);

-- b3-dev-late는 1시간 전부터 배정됐다. 2시간 전에 생긴 비상은 배정이 없던 때라 알림을 만들지 않는다.
-- 움직임: 90분 전(배정 전), 50분 전(배정 뒤). 알림의 last_motion_at은 배정 구간 안의 50분 전이다.
select pg_temp.b3_motion('b3-dev-late', 1, 1, 1, pg_temp.b3_ms('90 minutes'));
select pg_temp.b3_motion('b3-dev-late', 1, 2, 1, pg_temp.b3_ms('50 minutes'));
select pg_temp.b3_event('b3-dev-late', 1, 3, 'emergency', pg_temp.b3_ms('2 hours'), false);
select pg_temp.b3_event('b3-dev-late', 1, 4, 'emergency', pg_temp.b3_ms('30 minutes'), false);
select results_eq(
  $$ select seq, last_motion_at from public.alerts where device_id = 'b3-dev-late' order by seq $$,
  $$ values (4::bigint, to_timestamp(pg_temp.b3_ms('50 minutes') / 1000.0)) $$,
  '알림의 가구: 기록이 생긴 시각에 배정이 없으면 알림을 만들지 않고, 마지막 움직임은 배정 구간 안에서만 찾는다'
);

-- b3-dev-c 부팅 1: 움직임 40분 전(1), 20분 전(1), 15분 전(0, 감지 끝), 발생 시각 없음(1) → 확인 시작 10분 전 → 질문 5분 전
-- → 무응답 7. 이어서 확인 시작 8 → 응답 9 → 무응답 10 (사이에 응답이 있어 확인 시작 시각을 비운다)
select pg_temp.b3_motion('b3-dev-c', 1, 1, 1, pg_temp.b3_ms('40 minutes'));
select pg_temp.b3_motion('b3-dev-c', 1, 2, 1, pg_temp.b3_ms('20 minutes'));
select pg_temp.b3_motion('b3-dev-c', 1, 3, 0, pg_temp.b3_ms('15 minutes'));
select pg_temp.b3_motion('b3-dev-c', 1, 4, 1, null);
select pg_temp.b3_event('b3-dev-c', 1, 5, 'check_started', pg_temp.b3_ms('10 minutes'), false);
select pg_temp.b3_event('b3-dev-c', 1, 6, 'check_ask', pg_temp.b3_ms('5 minutes'), false);
select pg_temp.b3_event('b3-dev-c', 1, 7, 'check_no_response', pg_temp.b3_ms('1 minute'), false);
select pg_temp.b3_event('b3-dev-c', 1, 8, 'check_started', null, false);
select pg_temp.b3_event('b3-dev-c', 1, 9, 'check_ok', null, false);
select pg_temp.b3_event('b3-dev-c', 1, 10, 'check_no_response', null, false);
select results_eq(
  $$ select seq, last_motion_at, check_started_at from public.alerts where device_id = 'b3-dev-c' order by seq $$,
  $$
    values (7::bigint, to_timestamp(pg_temp.b3_ms('20 minutes') / 1000.0), to_timestamp(pg_temp.b3_ms('10 minutes') / 1000.0)),
      (10, to_timestamp(pg_temp.b3_ms('20 minutes') / 1000.0), null)
  $$,
  '무응답: last_motion_at은 발생 시각이 있는 마지막 감지 시작(value 1), check_started_at은 바로 앞 상태 기록이 확인 시작일 때만 넣는다'
);

reset role;

select ok(
  (select bool_and(alert_no is not null) and count(distinct alert_no) = count(*) from public.alerts),
  '모든 알림에 서로 다른 짧은 번호(alert_no)가 붙는다'
);


-- 6. 알림의 기록 열쇠 규칙 (postgres)
select throws_ok(
  $$
    insert into public.alerts (household_id, kind, stage, device_id, boot_id)
    values ('10000000-0000-0000-0000-0000000003aa', 'emergency', 'agency', 'b3-dev-a', 1)
  $$,
  '23514', null,
  '기록 열쇠의 boot_id와 seq는 함께 있거나 함께 비어 있어야 한다'
);
select throws_ok(
  $$
    insert into public.alerts (household_id, kind, stage, boot_id, seq)
    values ('10000000-0000-0000-0000-0000000003aa', 'emergency', 'agency', 1, 99)
  $$,
  '23514', null,
  '기록 열쇠가 있으면 기기(device_id)도 있어야 한다'
);
select lives_ok(
  $$ insert into public.alerts (household_id, kind, stage) values ('10000000-0000-0000-0000-0000000003aa', 'offline', 'guardian') $$,
  '기록이 없는 알림(B5의 offline)은 기록 열쇠 없이 만든다'
);
select lives_ok(
  $$
    insert into public.alerts (household_id, kind, stage, device_id)
    values ('10000000-0000-0000-0000-0000000003aa', 'offline', 'guardian', 'b3-dev-a')
  $$,
  '기록이 없는 알림에도 대상 기기(device_id)는 넣을 수 있다'
);
select throws_ok(
  $$
    insert into public.alerts (household_id, kind, stage, device_id, boot_id, seq)
    values ('10000000-0000-0000-0000-0000000003aa', 'emergency', 'agency', 'b3-dev-a', 1, 10)
  $$,
  '23505', null,
  '같은 기록으로 알림을 두 번 만들 수 없다'
);


-- 7. 보호자는 자기 가구 알림을 기록 열쇠와 함께 읽는다 (B2 RLS)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000003a1", "role": "authenticated"}';

select set_eq(
  $$ select device_id, boot_id, seq from public.alerts where kind = 'emergency' $$,
  $$
    values ('b3-dev-a', 1::bigint, 10::bigint), ('b3-dev-a', 2, 1), ('b3-dev-a', 7, 1), ('b3-dev-a', 7, 3), ('b3-dev-a', 7, 5),
      ('b3-dev-a', 8, 2), ('b3-dev-a2', 8, 1), ('b3-dev-a', 13, 2), ('b3-dev-move', 1, 2),
      ('b3-dev-move', 3, 1), ('b3-dev-late', 1, 4)
  $$,
  '보호자 A: 가구 A의 비상 알림만 기록 열쇠와 함께 읽는다'
);

reset role;

select * from finish();
rollback;
