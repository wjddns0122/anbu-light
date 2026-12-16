-- B3 알림 생성 시험. 실행: supabase test db --workdir software/backend
-- 기록은 수신 함수(service_role)처럼 records에 on conflict do nothing으로 넣는다. 대부분 한 행씩 넣고,
-- 4절은 수신 함수처럼 묶음 하나를 한 문장으로 넣는다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다. 개수는 이 시험의 기기로 좁혀 센다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(32);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 기기 b3-dev-a·b3-dev-a2·b3-dev-move / 가구 B: 기기 b3-dev-b / 가구에 등록되지 않은 기기 b3-dev-none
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
  ('b3-dev-none', 'test-hash', null);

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
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id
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
--                  → (보호자가 5를 확인함) → 다시 6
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
set local role service_role;
select pg_temp.b3_event('b3-dev-a', 7, 6, 'emergency', null, false);
select set_eq(
  $$
    select a.seq, a.state, x.type
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id
    where a.device_id = 'b3-dev-a' and a.boot_id = 7
  $$,
  $$ values (1::bigint, 'closed', 'emergency_repeated'), (3, 'open', null), (5, 'acknowledged', 'emergency_repeated') $$,
  'emergency: 보호자가 닫았거나 기기가 알림 상태를 풀었으면 새 알림을 만들고, 다시 온 비상은 가장 나중 비상 알림(확인함 포함)에 합친다'
);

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
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id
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
    from public.alerts a left join public.alert_actions x on x.alert_id = a.id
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
  $$ values (1::bigint, 'no_response', 'open', 'check_ok_late'), (3, 'temp_high', 'closed', 'temp_normal') $$,
  '한 문장으로 넣은 묶음: 무응답 뒤 늦은 응답, 고온 뒤 정상 복귀를 차례대로 처리한다'
);

reset role;


-- 5. 알림의 기록 열쇠 규칙 (postgres)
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


-- 6. 보호자는 자기 가구 알림을 기록 열쇠와 함께 읽는다 (B2 RLS)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000003a1", "role": "authenticated"}';

select set_eq(
  $$ select device_id, boot_id, seq from public.alerts where kind = 'emergency' $$,
  $$
    values ('b3-dev-a', 1::bigint, 10::bigint), ('b3-dev-a', 2, 1), ('b3-dev-a', 7, 1), ('b3-dev-a', 7, 3), ('b3-dev-a', 7, 5),
      ('b3-dev-a', 8, 2), ('b3-dev-a2', 8, 1), ('b3-dev-a', 13, 2), ('b3-dev-move', 1, 2)
  $$,
  '보호자 A: 가구 A의 비상 알림만 기록 열쇠와 함께 읽는다'
);

reset role;

select * from finish();
rollback;
