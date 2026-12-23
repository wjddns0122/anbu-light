-- B6 푸시 시험. 실행: supabase test db --workdir software/backend
-- 토큰 등록·해제 함수, push_tokens 권한, 새 알림 → pg_net 요청 트리거, 방문 결과 → pg_net 요청 트리거를 본다. FCM 발송은 함수 단위 시험
-- (functions/tests/push-test.ts)에서 본다.
-- 시험 데이터(Vault 비밀값 포함)는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다. pg_net은 커밋된 요청만 보내므로
-- 이 시험은 실제로 요청을 보내지 않는다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(52);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 담당자 A, 기기 b6-dev-a / 보호자 B는 다른 가구 / 사용자 X는 members 행이 없다
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000006a1', 'b6-guardian-a@example.com'),
  ('00000000-0000-0000-0000-0000000006b1', 'b6-guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000006c1', 'b6-staff-a@example.com'),
  ('00000000-0000-0000-0000-0000000006e1', 'b6-no-member-row@example.com');
-- auth.users 트리거가 보호자 행을 만든다. 역할만 맞추고, 사용자 X의 행은 지운다 (운영자가 지운 경우).
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000006a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000006b1', 'guardian'),
  ('00000000-0000-0000-0000-0000000006c1', 'staff')
on conflict (id) do update set role = excluded.role;
delete from public.members where id = '00000000-0000-0000-0000-0000000006e1';
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000006aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000006bb', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000006a1', '10000000-0000-0000-0000-0000000006aa'),
  ('00000000-0000-0000-0000-0000000006c1', '10000000-0000-0000-0000-0000000006aa'),
  ('00000000-0000-0000-0000-0000000006b1', '10000000-0000-0000-0000-0000000006bb');
insert into public.devices (device_id, token_hash, household_id) values
  ('b6-dev-a', 'test-hash', '10000000-0000-0000-0000-0000000006aa');

-- 함수 주소와 호출 비밀값을 시험 값으로 맞춘다. 로컬에 이미 있으면 값만 바꾼다 (끝나면 되돌린다).
select vault.create_secret('http://push.test/', 'project_url')
where not exists (select 1 from vault.secrets where name = 'project_url');
select vault.create_secret('b6-test-secret', 'push_webhook_secret')
where not exists (select 1 from vault.secrets where name = 'push_webhook_secret');
select vault.update_secret(id, 'http://push.test/') from vault.secrets where name = 'project_url';
select vault.update_secret(id, 'b6-test-secret') from vault.secrets where name = 'push_webhook_secret';

-- 이 시험이 넣은 알림에 대한 pg_net 요청 (요청 큐는 postgres로 읽는다)
create function pg_temp.b6_requests(alert uuid)
returns table (method text, url text, auth text, body jsonb)
language sql
as $$
  select q.method, q.url, q.headers ->> 'Authorization', convert_from(q.body, 'utf8')::jsonb
  from net.http_request_queue q
  where convert_from(q.body, 'utf8')::jsonb -> 'record' ->> 'id' = alert::text
$$;


-- 1. 구조와 권한 (postgres)

select has_table('public', 'push_tokens', 'push_tokens 표가 있다');
select has_trigger('public', 'alerts', 'alerts_request_push', 'alerts에 푸시 요청 트리거가 있다');
select ok(
  not has_function_privilege('anon', 'public.register_push_token(text, text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.unregister_push_token(text)', 'EXECUTE'),
  'anon은 토큰 등록·해제 함수를 부르지 못한다'
);
select ok(
  has_function_privilege('authenticated', 'public.register_push_token(text, text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.unregister_push_token(text)', 'EXECUTE'),
  'authenticated는 토큰 등록·해제 함수를 부른다'
);
select ok(
  not has_any_column_privilege('authenticated', 'public.push_tokens', 'SELECT')
  and not has_any_column_privilege('anon', 'public.push_tokens', 'SELECT'),
  '앱 사용자는 push_tokens를 읽지 못한다'
);
select ok(
  not has_function_privilege('authenticated', 'private.request_alert_push()', 'EXECUTE')
  and (select p.prosecdef from pg_proc p where p.oid = 'private.request_alert_push()'::regprocedure),
  '푸시 요청 트리거 함수는 security definer이고 앱 사용자에게 열지 않는다'
);


-- 2. 토큰 등록 (authenticated)
set local role authenticated;

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000006a1", "role": "authenticated"}';
select lives_ok($$ select public.register_push_token('b6-token-1') $$, '보호자 A: 토큰을 등록한다 (platform 기본값 android)');
select lives_ok($$ select public.register_push_token('b6-token-1', 'android') $$, '보호자 A: 같은 토큰을 다시 등록해도 된다');
select lives_ok($$ select public.register_push_token('b6-token-2') $$, '보호자 A: 두 번째 폰의 토큰을 등록한다');
select throws_ok($$ select token from public.push_tokens $$, '42501', null, '보호자 A: push_tokens를 직접 읽지 못한다');
select throws_ok(
  $$ insert into public.push_tokens (token, member_id) values ('b6-direct', '00000000-0000-0000-0000-0000000006a1') $$,
  '42501', null,
  '보호자 A: push_tokens에 직접 넣지 못한다'
);
select throws_ok($$ select public.register_push_token('') $$, 'P0001', 'invalid_input', '빈 토큰은 invalid_input');
select throws_ok($$ select public.register_push_token('b6 token') $$, 'P0001', 'invalid_input', '공백이 있는 토큰은 invalid_input');
select throws_ok(
  $$ select public.register_push_token(repeat('x', 4097)) $$, 'P0001', 'invalid_input', '4096자를 넘는 토큰은 invalid_input'
);
select throws_ok(
  $$ select public.register_push_token('b6-token-3', 'ios') $$, 'P0001', 'invalid_input', 'android가 아닌 platform은 invalid_input'
);

-- 보호자 B가 보호자 A의 토큰 2를 등록하면 (같은 폰에서 다른 사용자로 로그인) B로 옮겨 간다
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000006b1", "role": "authenticated"}';
select lives_ok($$ select public.register_push_token('b6-token-2') $$, '보호자 B: 같은 폰에서 로그인해 토큰을 등록한다');
select lives_ok($$ select public.unregister_push_token('b6-token-1') $$, '보호자 B: 남의 토큰 해제는 오류 없이 아무것도 하지 않는다');

-- members 행이 없는 Auth 사용자
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000006e1", "role": "authenticated"}';
select throws_ok(
  $$ select public.register_push_token('b6-token-x') $$, 'P0001', 'not_member', 'members 행이 없으면 not_member'
);

reset role;

select results_eq(
  $$ select token, member_id, platform from public.push_tokens where token like 'b6-%' order by token $$,
  $$ values
    ('b6-token-1', '00000000-0000-0000-0000-0000000006a1'::uuid, 'android'),
    ('b6-token-2', '00000000-0000-0000-0000-0000000006b1'::uuid, 'android') $$,
  '토큰은 마지막으로 등록한 사용자의 것이고, 다시 등록해도 한 행이며, 남의 해제로 지워지지 않는다'
);

set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000006a1", "role": "authenticated"}';
select lives_ok($$ select public.unregister_push_token('b6-token-1') $$, '보호자 A: 로그아웃할 때 자기 토큰을 해제한다');
reset role;

select is_empty(
  $$ select token from public.push_tokens where token = 'b6-token-1' $$,
  '해제한 토큰은 지워진다'
);

-- anon은 부르지 못한다
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select public.register_push_token('b6-anon') $$, '42501', null, 'anon: 토큰을 등록하지 못한다');
reset role;


-- 3. 새 알림 → Edge Function push 요청
-- 수신 함수(service_role)가 비상 기록을 넣으면 B3 트리거가 알림을 만들고, 그 알림으로 pg_net 요청이 하나 생긴다
set local role service_role;
insert into public.records (device_id, boot_id, seq, type, name, value, t_ms, test_mode, data)
values ('b6-dev-a', 1, 1, 'event', 'emergency', 0, 1795993076293, false, '{"type": "event", "name": "emergency"}');
reset role;

select is(
  (select count(*) from public.alerts where device_id = 'b6-dev-a' and boot_id = 1 and seq = 1),
  1::bigint,
  '비상 기록으로 알림이 생긴다'
);
select results_eq(
  $$
    select method, url, auth, body
    from pg_temp.b6_requests((select id from public.alerts where device_id = 'b6-dev-a' and seq = 1))
  $$,
  $$
    values ('POST', 'http://push.test/functions/v1/push', 'Bearer b6-test-secret',
      jsonb_build_object('type', 'INSERT', 'table', 'alerts', 'schema', 'public',
        'record', jsonb_build_object('id', (select id from public.alerts where device_id = 'b6-dev-a' and seq = 1))))
  $$,
  '새 알림마다 push 함수로 POST 하나를 넣는다 (Vault의 주소·비밀값, 웹훅 모양 본문에 알림 ID만)'
);

-- 알림을 고쳐도(단계 올림, 종료 등) 다시 보내지 않는다
update public.alerts set stage = 'agency', state = 'acknowledged' where device_id = 'b6-dev-a' and seq = 1;
select is(
  (select count(*) from pg_temp.b6_requests((select id from public.alerts where device_id = 'b6-dev-a' and seq = 1))),
  1::bigint,
  '알림을 고쳐도 요청이 늘지 않는다 (새 알림에만 보낸다)'
);

-- 예약 작업처럼 기록 없이 만든 알림(B5의 offline)도 보낸다
insert into public.alerts (id, household_id, kind, stage, test_mode, device_id)
values ('20000000-0000-0000-0000-0000000006f1', '10000000-0000-0000-0000-0000000006aa', 'offline', 'guardian', false, 'b6-dev-a');
select is(
  (select count(*) from pg_temp.b6_requests('20000000-0000-0000-0000-0000000006f1')),
  1::bigint,
  '기록 없이 만든 알림(offline)도 요청을 넣는다'
);

-- Vault에 주소가 없으면 요청 없이 알림만 만든다 (로컬·CI 기본 상태, 클라우드 설정 전)
select vault.update_secret(id, new_name => 'b6_project_url_off') from vault.secrets where name = 'project_url';
select lives_ok(
  $$
    insert into public.alerts (id, household_id, kind, stage, test_mode)
    values ('20000000-0000-0000-0000-0000000006f2', '10000000-0000-0000-0000-0000000006aa', 'no_response', 'guardian', false)
  $$,
  'Vault 설정이 없어도 알림은 만들어진다'
);
select is(
  (select count(*) from pg_temp.b6_requests('20000000-0000-0000-0000-0000000006f2')),
  0::bigint,
  'Vault 설정이 없으면 요청을 넣지 않는다'
);

-- 주소가 틀려도 알림은 남는다 (요청을 넣다 오류가 나면 경고만 남긴다)
select vault.update_secret(id, 'not a url', 'project_url') from vault.secrets where name = 'b6_project_url_off';
select lives_ok(
  $$
    insert into public.alerts (id, household_id, kind, stage, test_mode)
    values ('20000000-0000-0000-0000-0000000006f3', '10000000-0000-0000-0000-0000000006aa', 'temp_high', 'guardian', false)
  $$,
  'Vault의 주소가 틀려도 알림 생성은 실패하지 않는다'
);


-- 4. 방문 결과 → Edge Function push 요청 (I3 9절)
-- 담당자가 "보호자에게 알림"을 켜고 방문 결과를 저장하면 요청 하나를 넣는다. 한 결과에 한 번만 보낸다.
select vault.update_secret(id, 'http://push.test/') from vault.secrets where name = 'project_url';

-- 이 시험이 넣은 방문 결과에 대한 pg_net 요청
create function pg_temp.b6_visit_requests(alert uuid)
returns table (method text, url text, auth text, body jsonb)
language sql
as $$
  select q.method, q.url, q.headers ->> 'Authorization', convert_from(q.body, 'utf8')::jsonb
  from net.http_request_queue q
  where convert_from(q.body, 'utf8')::jsonb ->> 'table' = 'visit_results'
    and convert_from(q.body, 'utf8')::jsonb -> 'record' ->> 'alert_id' = alert::text
$$;

select has_table('public', 'visit_result_pushes', 'visit_result_pushes 표가 있다');
select has_trigger('public', 'visit_results', 'visit_results_request_push', 'visit_results에 푸시 요청 트리거가 있다');
select ok(
  not has_any_column_privilege('authenticated', 'public.visit_result_pushes', 'SELECT')
  and not has_any_column_privilege('anon', 'public.visit_result_pushes', 'SELECT'),
  '앱 사용자는 visit_result_pushes를 읽지 못한다'
);
select ok(
  has_table_privilege('service_role', 'public.visit_result_pushes', 'SELECT')
  and has_table_privilege('service_role', 'public.visit_result_pushes', 'INSERT')
  and has_table_privilege('service_role', 'public.visit_result_pushes', 'DELETE'),
  '발송 함수(service_role)는 보낸 기록을 읽고 넣고 지운다'
);
select ok(
  not has_function_privilege('authenticated', 'private.request_visit_result_push()', 'EXECUTE')
  and (select p.prosecdef from pg_proc p where p.oid = 'private.request_visit_result_push()'::regprocedure),
  '방문 결과 푸시 요청 트리거 함수는 security definer이고 앱 사용자에게 열지 않는다'
);

-- 담당자 A가 offline 알림(06f1)의 결과를 "보호자에게 알림" 없이 넣는다
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000006c1", "role": "authenticated"}';
select lives_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000006f1', 'device_issue', now(), 'self', null, false) $$,
  '담당자 A: 보호자에게 알림을 끄고 방문 결과를 넣는다'
);
reset role;
select is(
  (select count(*) from pg_temp.b6_visit_requests('20000000-0000-0000-0000-0000000006f1')),
  0::bigint,
  '보호자에게 알림이 꺼져 있으면 요청을 넣지 않는다'
);

-- 나중에 켜고 다시 저장하면 그때 보낸다
set local role authenticated;
select lives_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000006f1', 'device_issue', now(), 'self', '메모', true) $$,
  '담당자 A: 보호자에게 알림을 켜고 다시 저장한다'
);
reset role;
select results_eq(
  $$ select method, url, auth, body from pg_temp.b6_visit_requests('20000000-0000-0000-0000-0000000006f1') $$,
  $$
    values ('POST', 'http://push.test/functions/v1/push', 'Bearer b6-test-secret',
      jsonb_build_object('type', 'UPDATE', 'table', 'visit_results', 'schema', 'public',
        'record', jsonb_build_object('alert_id', '20000000-0000-0000-0000-0000000006f1')))
  $$,
  '켜고 다시 저장하면 push 함수로 POST 하나를 넣는다 (본문에 알림 ID만, 메모는 없다)'
);

-- 발송 함수가 보내지 못해 보낸 기록이 없으면, 다시 저장할 때 다시 요청한다
set local role authenticated;
select lives_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000006f1', 'device_issue', now(), 'self', null, true) $$,
  '담당자 A: 보낸 기록이 없는 결과를 다시 저장한다'
);
reset role;
select is(
  (select count(*) from pg_temp.b6_visit_requests('20000000-0000-0000-0000-0000000006f1')),
  2::bigint,
  '아직 보내지 못한 결과는 다시 저장하면 다시 요청한다'
);

-- 발송 함수(service_role)가 보낸 기록을 남긴 뒤에는 다시 저장해도 보내지 않는다
set local role service_role;
select lives_ok(
  $$ insert into public.visit_result_pushes (alert_id) values ('20000000-0000-0000-0000-0000000006f1') $$,
  'service_role: 보낸 기록을 넣는다'
);
set local role authenticated;
select lives_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000006f1', 'normal', now(), 'family', null, true) $$,
  '담당자 A: 이미 보낸 결과를 다시 저장한다'
);
select throws_ok(
  $$ select alert_id from public.visit_result_pushes $$, '42501', null, '담당자 A: visit_result_pushes를 직접 읽지 못한다'
);
reset role;
select is(
  (select count(*) from pg_temp.b6_visit_requests('20000000-0000-0000-0000-0000000006f1')),
  2::bigint,
  '이미 보낸 결과는 다시 저장해도 요청이 늘지 않는다 (한 결과에 한 번)'
);

-- 처음부터 켜고 넣으면 INSERT로 요청한다
set local role authenticated;
select lives_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000006f2', 'outing', now(), 'none', null, true) $$,
  '담당자 A: 다른 알림의 결과를 보호자에게 알림을 켜고 넣는다'
);
reset role;
select results_eq(
  $$ select body ->> 'type' from pg_temp.b6_visit_requests('20000000-0000-0000-0000-0000000006f2') $$,
  $$ values ('INSERT') $$,
  '처음 넣는 결과는 INSERT 요청 하나를 넣는다'
);

-- Vault 설정이 없거나 틀려도 방문 결과 저장은 실패하지 않는다
select vault.update_secret(id, new_name => 'b6_project_url_off') from vault.secrets where name = 'project_url';
set local role authenticated;
select lives_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000006f3', 'normal', now(), 'self', null, true) $$,
  'Vault 설정이 없어도 방문 결과는 저장된다'
);
reset role;
select is(
  (select count(*) from pg_temp.b6_visit_requests('20000000-0000-0000-0000-0000000006f3')),
  0::bigint,
  'Vault 설정이 없으면 방문 결과 요청을 넣지 않는다'
);
select vault.update_secret(id, 'not a url', 'project_url') from vault.secrets where name = 'b6_project_url_off';
set local role authenticated;
select lives_ok(
  $$ select public.submit_visit_result('20000000-0000-0000-0000-0000000006f3', 'normal', now(), 'self', null, true) $$,
  'Vault의 주소가 틀려도 방문 결과 저장은 실패하지 않는다'
);
reset role;

-- 담당자 계정을 지우면 옛 결과의 member_id가 null로 바뀐다 (on delete set null). 이 수정으로는 보내지 않는다.
-- 06f2의 결과는 보호자에게 알림이 켜져 있고 보낸 기록이 없다. 주소를 되돌려, 트리거가 돌면 요청이 생기게 둔다.
select vault.update_secret(id, 'http://push.test/') from vault.secrets where name = 'project_url';
select lives_ok(
  $$ delete from auth.users where id = '00000000-0000-0000-0000-0000000006c1' $$,
  '담당자 A의 계정을 지운다'
);
select results_eq(
  $$ select member_id, notify_guardian from public.visit_results where alert_id = '20000000-0000-0000-0000-0000000006f2' $$,
  $$ values (null::uuid, true) $$,
  '지운 담당자의 방문 결과는 남고 member_id만 null이 된다'
);
select is(
  (select count(*) from pg_temp.b6_visit_requests('20000000-0000-0000-0000-0000000006f2')),
  1::bigint,
  '담당자를 지워 member_id가 null이 되어도 푸시 요청이 생기지 않는다'
);

select * from finish();
rollback;
