-- B6 비상 버튼을 다시 누르면 다시 알리기 시험 (B6_푸시.md 2.3절). 실행: supabase test db --workdir software/backend
-- 기기 기록(records)을 넣어 B3 트리거가 emergency_repeated를 남기는 것부터 요청과 토큰 잡기까지 본다.
-- 한 트랜잭션 안에서는 now()가 멈춰 있으므로, 시간이 지난 것은 저장된 시각을 앞으로 당겨 만든다.
-- 요청은 커밋되지 않으므로 실제로 나가지 않는다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(47);

-- 준비: 가구 하나, 보호자 둘, 담당자 하나, 기기 하나
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000017a1', 'b6p-guardian-a1@example.com'),
  ('00000000-0000-0000-0000-0000000017a2', 'b6p-guardian-a2@example.com'),
  ('00000000-0000-0000-0000-0000000017c1', 'b6p-staff@example.com');
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000017a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000017a2', 'guardian'),
  ('00000000-0000-0000-0000-0000000017c1', 'staff')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values ('10000000-0000-0000-0000-0000000017aa', '시험 가구');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000017a1', '10000000-0000-0000-0000-0000000017aa'),
  ('00000000-0000-0000-0000-0000000017a2', '10000000-0000-0000-0000-0000000017aa'),
  ('00000000-0000-0000-0000-0000000017c1', '10000000-0000-0000-0000-0000000017aa');
insert into public.push_tokens (token, member_id) values
  ('b6p-a1', '00000000-0000-0000-0000-0000000017a1'),
  ('b6p-a2', '00000000-0000-0000-0000-0000000017a2'),
  ('b6p-staff', '00000000-0000-0000-0000-0000000017c1');
insert into public.devices (device_id, token_hash, household_id) values
  ('b6p-dev', repeat('7', 64), '10000000-0000-0000-0000-0000000017aa');

select vault.create_secret('http://push.test/', 'project_url')
where not exists (select 1 from vault.secrets where name = 'project_url');
select vault.create_secret('b6-test-secret', 'push_webhook_secret')
where not exists (select 1 from vault.secrets where name = 'push_webhook_secret');
select vault.update_secret(id, 'http://push.test/') from vault.secrets where name = 'project_url';
select vault.update_secret(id, 'b6-test-secret') from vault.secrets where name = 'push_webhook_secret';

-- 수신 함수처럼 비상 기록을 넣는다. 시험마다 부팅 번호를 달리해 알림을 나눈다.
create function pg_temp.press(p_boot bigint, p_seq bigint, p_test boolean default false)
returns void language sql as $$
  insert into public.records (device_id, boot_id, seq, type, name, value, test_mode, data)
  values ('b6p-dev', p_boot, p_seq, 'event', 'emergency', 0, p_test, '{"type": "event", "name": "emergency"}')
  on conflict (device_id, boot_id, seq) do nothing
$$;

create function pg_temp.alert_of(p_boot bigint) returns uuid language sql as $$
  select id from public.alerts where device_id = 'b6p-dev' and boot_id = p_boot order by seq desc limit 1
$$;

create function pg_temp.requests(p_boot bigint, p_type text) returns bigint language sql as $$
  select count(*) from net.http_request_queue q
  where convert_from(q.body, 'utf8')::jsonb ->> 'type' = p_type
    and convert_from(q.body, 'utf8')::jsonb -> 'record' ->> 'id' = pg_temp.alert_of(p_boot)::text
$$;

create function pg_temp.repeated_actions(p_boot bigint) returns bigint language sql as $$
  select count(*) from public.alert_actions where alert_id = pg_temp.alert_of(p_boot) and type = 'emergency_repeated'
$$;

-- p만큼 시간이 지난 것으로 한다 (그 알림의 저장된 시각을 모두 앞으로 당긴다)
create function pg_temp.pass(p_boot bigint, p interval) returns void language plpgsql as $$
declare
  target uuid := pg_temp.alert_of(p_boot);
begin
  update public.alerts set created_at = created_at - p where id = target;
  update public.alert_actions set created_at = created_at - p where alert_id = target;
  update public.alert_pushes set next_attempt_at = next_attempt_at - p, repeated_at = repeated_at - p where alert_id = target;
  update public.alert_push_deliveries set claimed_until = claimed_until - p, sent_at = sent_at - p where alert_id = target;
end;
$$;

-- 발송 함수가 토큰을 잡고 모두 보낸 것으로 한다. 잡은 토큰을 준다
create function pg_temp.deliver(p_boot bigint, p_retry boolean) returns text[] language plpgsql as $$
declare
  tokens text[];
begin
  select coalesce(array_agg(t order by t), '{}') into tokens from public.claim_alert_push(pg_temp.alert_of(p_boot), p_retry) t;
  perform public.mark_alert_push_sent(pg_temp.alert_of(p_boot), t) from unnest(tokens) t;
  return tokens;
end;
$$;

-- 보호자가 확인하거나 방문을 요청한다
create function pg_temp.handle(p_boot bigint, p_type text) returns void language sql as $$
  update public.alerts set state = p_type where id = pg_temp.alert_of(p_boot);
  insert into public.alert_actions (alert_id, actor, member_id, type)
  values (pg_temp.alert_of(p_boot), 'member', '00000000-0000-0000-0000-0000000017a1', p_type)
$$;


-- 1. 권한
select ok(
  not has_function_privilege('authenticated', 'private.request_repeated_emergency_push()', 'EXECUTE')
  and not has_function_privilege('anon', 'private.request_repeated_emergency_push()', 'EXECUTE'),
  '앱 사용자는 다시 알리기 트리거 함수를 부르지 못한다'
);
select ok(
  has_table_privilege('service_role', 'public.alert_pushes', 'SELECT')
  and not has_table_privilege('service_role', 'public.alert_pushes', 'INSERT, UPDATE, DELETE'),
  '발송 함수의 역할은 alert_pushes를 읽기만 한다'
);


-- 2. 아무도 확인하지 않은 비상: 이미 받은 휴대폰에도 다시 보낸다
set local role service_role;
select pg_temp.press(1, 1);
reset role;
select is(pg_temp.requests(1, 'INSERT'), 1::bigint, '첫 비상은 첫 푸시를 부른다');
select is(pg_temp.deliver(1, false), array['b6p-a1', 'b6p-a2'], '첫 푸시는 보호자 휴대폰 모두에 간다');
select pg_temp.pass(1, '5 minutes');
select is(pg_temp.deliver(1, true), '{}'::text[], '다시 누르지 않으면 받은 휴대폰에는 다시 보내지 않는다 (2.2절 규칙 그대로)');

set local role service_role;
select lives_ok($$ select pg_temp.press(1, 2) $$, '수신 함수의 역할로 다시 누른 기록을 넣을 수 있다');
reset role;
select is(pg_temp.repeated_actions(1), 1::bigint, '다시 누른 처리 기록은 지금처럼 남는다');
select is(pg_temp.requests(1, 'RETRY'), 1::bigint, '다시 누르면 바로 push 함수를 부른다');
select results_eq(
  $$ select retries::int, next_attempt_at, repeated_at from public.alert_pushes where alert_id = pg_temp.alert_of(1) $$,
  $$ values (0, now() + interval '1 minute', now()) $$,
  '새 차례를 시작하고 1분 뒤 다시 볼 대상으로 둔다'
);
set local role service_role;
select set_eq(
  $$ select public.claim_alert_push((select id from public.alerts where device_id = 'b6p-dev' and boot_id = 1), true) $$,
  array['b6p-a1', 'b6p-a2'],
  '첫 푸시를 받은 휴대폰에도 다시 보낸다 (담당자 토큰은 없다)'
);
select is_empty(
  $$ select public.claim_alert_push((select id from public.alerts where device_id = 'b6p-dev' and boot_id = 1), true) $$,
  '겹친 호출(예약 작업)은 보내는 중인 휴대폰을 잡지 못한다'
);
select lives_ok(
  $$ select public.mark_alert_push_sent((select id from public.alerts where device_id = 'b6p-dev' and boot_id = 1), 'b6p-a1') $$,
  'a1이 다시 받았다'
);
reset role;

-- 일부만 받은 새 차례는 2.2절처럼 못 간 휴대폰에만 다시 보낸다
select pg_temp.pass(1, '1 minute');
select private.retry_alert_pushes();
select is(pg_temp.requests(1, 'RETRY'), 2::bigint, '새 차례에 못 간 휴대폰이 있으면 예약 작업이 다시 부른다');
select is(pg_temp.deliver(1, true), array['b6p-a2'], '새 차례에 이미 받은 휴대폰은 빼고 못 간 휴대폰에만 보낸다');
select pg_temp.pass(1, '10 minutes');
select private.retry_alert_pushes();
select is(pg_temp.requests(1, 'RETRY'), 2::bigint, '모두 받으면 예약 작업은 더 부르지 않는다');
select is(
  (select count(*) from public.alert_actions where alert_id = pg_temp.alert_of(1) and type = 'notified_guardian'), 2::bigint,
  'notified_guardian은 차례마다 한 번 남는다 (첫 푸시, 다시 알리기)'
);


-- 3. 최소 간격 1분과 같은 기록
select pg_temp.press(2, 1);
select pg_temp.press(2, 2);
select is(pg_temp.repeated_actions(2), 1::bigint, '한 묶음에 비상이 둘이면 처리 기록은 남는다');
select is(pg_temp.requests(2, 'RETRY'), 0::bigint, '첫 푸시 뒤 1분이 안 됐으면 다시 부르지 않는다');
select pg_temp.deliver(2, false);
select pg_temp.pass(2, '59 seconds');
select pg_temp.press(2, 3);
select is(pg_temp.requests(2, 'RETRY'), 0::bigint, '첫 푸시 뒤 59초에는 다시 부르지 않는다');
select pg_temp.pass(2, '1 second');
select pg_temp.press(2, 4);
select is(pg_temp.requests(2, 'RETRY'), 1::bigint, '1분이 되면 다시 부른다');
select pg_temp.press(2, 5);
select pg_temp.deliver(2, true);
select pg_temp.pass(2, '59 seconds');
select pg_temp.press(2, 6);
select is(pg_temp.requests(2, 'RETRY'), 1::bigint, '다시 알린 뒤 1분 안에 잇달아 눌러도 부르지 않는다');
select is(pg_temp.deliver(2, true), '{}'::text[], '간격 안에 누른 것으로는 받은 휴대폰을 다시 잡지 않는다');
select is(pg_temp.repeated_actions(2), 5::bigint, '부르지 않아도 누른 기록은 모두 남는다');
select pg_temp.pass(2, '1 minute');
select pg_temp.press(2, 6);
select pg_temp.press(2, 1);
select results_eq(
  $$ select pg_temp.requests(2, 'RETRY'), pg_temp.repeated_actions(2) $$,
  $$ values (1::bigint, 5::bigint) $$,
  '기기가 같은 기록을 다시 보내면 1분이 지났어도 부르지 않고 처리 기록도 늘지 않는다'
);
select pg_temp.press(2, 7);
select is(pg_temp.requests(2, 'RETRY'), 2::bigint, '새로 누르면 또 다시 알린다');


-- 4. 누군가 방금 처리한 알림: 처리 기록만 남긴다
select pg_temp.press(3, 1);
select pg_temp.deliver(3, false);
select pg_temp.pass(3, '5 minutes');
select pg_temp.handle(3, 'acknowledged');
select pg_temp.press(3, 2);
select pg_temp.handle(3, 'visit_requested');
select pg_temp.press(3, 3);
select results_eq(
  $$ select pg_temp.requests(3, 'RETRY'), pg_temp.repeated_actions(3), repeated_at from public.alert_pushes where alert_id = pg_temp.alert_of(3) $$,
  $$ values (0::bigint, 2::bigint, null::timestamptz) $$,
  '방금 확인했거나 방문을 요청한 알림은 처리 기록만 남기고 부르지 않는다'
);
-- 닫힌 알림에는 B3가 처리 기록을 남기지 않는다(새 알림을 만든다). 닫는 것과 겹친 경우를 직접 넣어 본다
update public.alerts set state = 'closed', closed_at = now(), close_reason = 'normal' where id = pg_temp.alert_of(3);
insert into public.alert_actions (alert_id, actor, type) values (pg_temp.alert_of(3), 'system', 'emergency_repeated');
select is(pg_temp.requests(3, 'RETRY'), 0::bigint, '닫힌 알림은 부르지 않는다');
create temp table b6p_closed as select pg_temp.alert_of(3) as id;
select pg_temp.press(3, 4);
select results_eq(
  $$ select pg_temp.alert_of(3) <> (select id from b6p_closed), pg_temp.requests(3, 'INSERT'), pg_temp.requests(3, 'RETRY') $$,
  $$ values (true, 1::bigint, 0::bigint) $$,
  '닫힌 뒤 누르면 지금처럼 새 알림의 첫 푸시로 간다'
);

-- 요청이 간 뒤 누가 확인했다
select pg_temp.press(4, 1);
select pg_temp.deliver(4, false);
select pg_temp.pass(4, '5 minutes');
select pg_temp.press(4, 2);
update public.alerts set state = 'acknowledged' where id = pg_temp.alert_of(4);
select is(pg_temp.requests(4, 'RETRY'), 1::bigint, '열려 있을 때 누른 것은 부른다');
select is(pg_temp.deliver(4, true), '{}'::text[], '보내기 직전에 누가 확인했으면 토큰을 주지 않는다');

-- 확인만 하고 닫지 않은 비상: 10분이 지나 누르면 새 알림의 첫 푸시로 간다 (2.4절)
select pg_temp.press(11, 1);
select pg_temp.deliver(11, false);
select pg_temp.handle(11, 'acknowledged');
select pg_temp.pass(11, '10 minutes');
select pg_temp.press(11, 2);
select results_eq(
  $$ select a.seq, a.state, pg_temp.requests(11, 'INSERT'), pg_temp.requests(11, 'RETRY') from public.alerts a where a.id = pg_temp.alert_of(11) $$,
  $$ values (2::bigint, 'open', 1::bigint, 0::bigint) $$,
  '확인한 지 10분이 지난 비상 뒤에 누르면 새 알림을 만들고 첫 푸시를 부른다'
);
select is(pg_temp.deliver(11, false), array['b6p-a1', 'b6p-a2'], '새 알림의 첫 푸시는 앞 비상을 받은 휴대폰에도 간다');


-- 5. 1시간: 다시 누른 때부터 센다
select pg_temp.press(5, 1);
select pg_temp.deliver(5, false);
select pg_temp.pass(5, '3 hours');
select pg_temp.press(5, 2);
select is(pg_temp.requests(5, 'RETRY'), 1::bigint, '만든 지 1시간이 지난 비상도 다시 누르면 부른다');
select pg_temp.pass(5, '59 minutes');
update public.alert_pushes set next_attempt_at = now() where alert_id = pg_temp.alert_of(5);
select private.retry_alert_pushes();
select is(pg_temp.requests(5, 'RETRY'), 2::bigint, '다시 누른 지 1시간 안이면 예약 작업이 못 간 휴대폰을 다시 부른다');
select pg_temp.pass(5, '1 minute');
update public.alert_pushes set next_attempt_at = now() where alert_id = pg_temp.alert_of(5);
select private.retry_alert_pushes();
select is(pg_temp.requests(5, 'RETRY'), 2::bigint, '다시 누른 지 1시간이 지나면 그만둔다');
select is(pg_temp.deliver(5, true), '{}'::text[], '1시간이 지난 뒤 늦게 온 요청에는 토큰을 주지 않는다');


-- 6. 뒤에 등록된 휴대폰, 시험 알림, 다시 보낼 대상에 없는 알림
select pg_temp.press(6, 1);
select pg_temp.deliver(6, false);
select pg_temp.pass(6, '5 minutes');
insert into public.push_tokens (token, member_id) values ('b6p-a1-new', '00000000-0000-0000-0000-0000000017a1');
select is(pg_temp.deliver(6, true), '{}'::text[], '첫 푸시 뒤에 등록된 휴대폰에는 다시 누르기 전에는 보내지 않는다');
select pg_temp.press(6, 2);
select is(pg_temp.deliver(6, true), array['b6p-a1', 'b6p-a1-new', 'b6p-a2'], '다시 누르면 뒤에 등록된 휴대폰에도 보낸다');
delete from public.push_tokens where token = 'b6p-a1-new';

select pg_temp.press(7, 1, true);
select pg_temp.pass(7, '5 minutes');
select pg_temp.press(7, 2, true);
select results_eq(
  $$ select a.test_mode, pg_temp.requests(7, 'INSERT'), pg_temp.requests(7, 'RETRY') from public.alerts a where a.id = pg_temp.alert_of(7) $$,
  $$ values (true, 1::bigint, 1::bigint) $$,
  '시험 알림도 첫 푸시와 같이 부른다 (보낼지는 발송 함수의 SEND_TEST_MODE_ALERTS가 정한다)'
);

select pg_temp.press(8, 1);
select pg_temp.pass(8, '5 minutes');
delete from public.alert_pushes where alert_id = pg_temp.alert_of(8);
select pg_temp.press(8, 2);
select is(pg_temp.requests(8, 'RETRY'), 1::bigint, '반영 전에 생겨 대상에 없던 비상도 다시 누르면 부른다');
select is(pg_temp.deliver(8, true), array['b6p-a1', 'b6p-a2'], '그 비상도 보호자 휴대폰 모두에 간다');

-- 늦게 도착한 직후에 다시 누름: 보내기가 끝난 토큰은 50초를 기다리지 않는다
select pg_temp.press(12, 1);
select pg_temp.pass(12, '3 minutes');
select is(pg_temp.deliver(12, true), array['b6p-a1', 'b6p-a2'], '첫 푸시가 못 가 다시 보내기로 받았다');
select pg_temp.pass(12, '5 seconds');
select pg_temp.press(12, 2);
select is(pg_temp.deliver(12, true), array['b6p-a1', 'b6p-a2'], '받은 지 5초 뒤에 다시 눌러도 바로 잡아 보낸다');


-- 7. 설정이 없거나 틀려도 기록 저장은 실패하지 않는다
select pg_temp.press(9, 1);
select pg_temp.pass(9, '5 minutes');
select vault.update_secret(id, 'not a url') from vault.secrets where name = 'project_url';
select lives_ok($$ select pg_temp.press(9, 2) $$, '주소가 틀려도 다시 누른 기록은 저장된다');
select vault.update_secret(id, 'http://push.test/') from vault.secrets where name = 'project_url';
select pg_temp.pass(9, '1 minute');
select private.retry_alert_pushes();
select is(pg_temp.requests(9, 'RETRY'), 1::bigint, '바로 부르지 못한 다시 알리기는 1분 뒤 예약 작업이 부른다');

select pg_temp.press(10, 1);
select pg_temp.pass(10, '5 minutes');
alter table public.alert_pushes add constraint b6p_block check (repeated_at is null or alert_id <> pg_temp.alert_of(10)) not valid;
select lives_ok($$ select pg_temp.press(10, 2) $$, '새 차례를 적지 못해도 다시 누른 기록은 저장된다');
select results_eq(
  $$ select pg_temp.repeated_actions(10), pg_temp.requests(10, 'RETRY') $$,
  $$ values (1::bigint, 0::bigint) $$,
  '이때는 처리 기록만 남는다'
);

select * from finish();
rollback;
