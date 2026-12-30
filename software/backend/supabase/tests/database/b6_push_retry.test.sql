-- B6 알림 푸시 다시 보내기 시험 (B6_푸시.md 2.2절). 실행: supabase test db --workdir software/backend
-- 예약 작업(private.retry_alert_pushes)이 부르는 때와 부르지 않는 때, 토큰 잡기(claim_alert_push)와 보냄 적기
-- (mark_alert_push_sent)를 본다. FCM 응답 처리는 functions/tests/push-test.ts가 본다.
-- 한 트랜잭션 안에서는 now()가 멈춰 있으므로, 시간이 지난 것은 저장된 시각을 앞으로 당겨 만든다.
-- 요청은 커밋되지 않으므로 실제로 나가지 않는다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(48);

-- 준비: 가구 A(보호자 A1·A2, 담당자), 가구 B(보호자 B, 토큰 없음)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000016a1', 'b6r-guardian-a1@example.com'),
  ('00000000-0000-0000-0000-0000000016a2', 'b6r-guardian-a2@example.com'),
  ('00000000-0000-0000-0000-0000000016b1', 'b6r-guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000016c1', 'b6r-staff@example.com');
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000016a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000016a2', 'guardian'),
  ('00000000-0000-0000-0000-0000000016b1', 'guardian'),
  ('00000000-0000-0000-0000-0000000016c1', 'staff')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000016aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000016bb', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000016a1', '10000000-0000-0000-0000-0000000016aa'),
  ('00000000-0000-0000-0000-0000000016a2', '10000000-0000-0000-0000-0000000016aa'),
  ('00000000-0000-0000-0000-0000000016c1', '10000000-0000-0000-0000-0000000016aa'),
  ('00000000-0000-0000-0000-0000000016b1', '10000000-0000-0000-0000-0000000016bb');
insert into public.push_tokens (token, member_id) values
  ('b6r-a1', '00000000-0000-0000-0000-0000000016a1'),
  ('b6r-a2', '00000000-0000-0000-0000-0000000016a2'),
  ('b6r-staff', '00000000-0000-0000-0000-0000000016c1');

select vault.create_secret('http://push.test/', 'project_url')
where not exists (select 1 from vault.secrets where name = 'project_url');
select vault.create_secret('b6-test-secret', 'push_webhook_secret')
where not exists (select 1 from vault.secrets where name = 'push_webhook_secret');
select vault.update_secret(id, 'http://push.test/') from vault.secrets where name = 'project_url';
select vault.update_secret(id, 'b6-test-secret') from vault.secrets where name = 'push_webhook_secret';

create function pg_temp.new_alert(p_id uuid, p_kind text default 'emergency', p_household uuid default '10000000-0000-0000-0000-0000000016aa')
returns void language sql as $$
  insert into public.alerts (id, household_id, kind, stage, test_mode) values (p_id, p_household, p_kind, 'guardian', false)
$$;

-- 그 알림의 다시 보내기 요청 수
create function pg_temp.retry_requests(p_id uuid) returns bigint language sql as $$
  select count(*) from net.http_request_queue q
  where convert_from(q.body, 'utf8')::jsonb ->> 'type' = 'RETRY'
    and convert_from(q.body, 'utf8')::jsonb -> 'record' ->> 'id' = p_id::text
$$;

-- 다음 시각이 된 것으로 하고(잡아 둔 시간도 지났다) 예약 작업을 돌린 뒤, 늘어난 요청 수를 준다
create function pg_temp.tick(p_id uuid) returns bigint language plpgsql as $$
declare
  before bigint := pg_temp.retry_requests(p_id);
begin
  update public.alert_pushes set next_attempt_at = now() where alert_id = p_id;
  update public.alert_push_deliveries set claimed_until = now() where alert_id = p_id;
  perform private.retry_alert_pushes();
  return pg_temp.retry_requests(p_id) - before;
end;
$$;


-- 1. 구조와 권한
select ok(
  not has_any_column_privilege('authenticated', 'public.alert_pushes', 'SELECT')
  and not has_any_column_privilege('authenticated', 'public.alert_push_deliveries', 'SELECT')
  and not has_any_column_privilege('anon', 'public.alert_pushes', 'SELECT')
  and not has_any_column_privilege('anon', 'public.alert_push_deliveries', 'SELECT'),
  '앱 사용자는 다시 보내기 표를 읽지 못한다'
);
select ok(
  not has_function_privilege('authenticated', 'private.post_alert_push(text, uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'private.retry_alert_pushes()', 'EXECUTE')
  and not has_function_privilege('authenticated', 'private.pending_alert_push_tokens(uuid)', 'EXECUTE'),
  '앱 사용자는 다시 보내기 함수를 부르지 못한다'
);
select results_eq(
  $$ select schedule::text, command::text, active from cron.job where jobname = 'b6-retry-alert-pushes' $$,
  $$ values ('* * * * *', 'select private.retry_alert_pushes()', true) $$,
  '1분마다 도는 예약 작업이 있다'
);


-- 2. 간격과 1시간
select pg_temp.new_alert('20000000-0000-0000-0000-000000001601');
select results_eq(
  $$ select retries::int, next_attempt_at from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001601' $$,
  $$ values (0, now() + interval '1 minute') $$,
  '새 알림은 1분 뒤 다시 볼 대상으로 적힌다'
);
select private.retry_alert_pushes();
select is(pg_temp.retry_requests('20000000-0000-0000-0000-000000001601'), 0::bigint, '1분이 되기 전에는 다시 부르지 않는다');

-- 함수가 아예 불리지 않은 경우(pg_net 오류, 5xx): 잡은 토큰이 없다
select is(pg_temp.tick('20000000-0000-0000-0000-000000001601'), 1::bigint, '아무 기록이 없으면(함수에 닿지 못함) 1분 뒤 다시 부른다');
select results_eq(
  $$
    select q.url, q.headers ->> 'Authorization', convert_from(q.body, 'utf8')::jsonb
    from net.http_request_queue q
    where convert_from(q.body, 'utf8')::jsonb ->> 'type' = 'RETRY'
      and convert_from(q.body, 'utf8')::jsonb -> 'record' ->> 'id' = '20000000-0000-0000-0000-000000001601'
  $$,
  $$ values ('http://push.test/functions/v1/push', 'Bearer b6-test-secret',
    '{"type": "RETRY", "table": "alerts", "schema": "public", "record": {"id": "20000000-0000-0000-0000-000000001601"}}'::jsonb) $$,
  '첫 호출과 같은 주소·비밀값으로 부르고 type만 RETRY다'
);
select private.retry_alert_pushes();
select is(pg_temp.retry_requests('20000000-0000-0000-0000-000000001601'), 1::bigint, '예약 작업이 겹쳐 돌아도 같은 때에 한 번만 부른다');

create temp table b6r_gaps (n int, gap interval);
do $$
begin
  insert into b6r_gaps select 1, next_attempt_at - date_trunc('minute', now()) from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001601';
  for n in 2..6 loop
    perform pg_temp.tick('20000000-0000-0000-0000-000000001601');
    insert into b6r_gaps select n, next_attempt_at - date_trunc('minute', now()) from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001601';
  end loop;
end $$;
select results_eq(
  $$ select extract(epoch from gap)::int / 60 from b6r_gaps order by n $$,
  $$ values (2), (4), (8), (10), (10), (10) $$,
  '간격은 2·4·8분으로 늘고 10분을 넘지 않는다'
);

-- 한 시간 내내 실패한 알림. 예약 작업이 분마다 돌므로 첫 차례는 만든 지 1~2분 사이다. 그 양 끝에서 시작해,
-- 차례마다 created_at을 앞으로 당겨 그만둘 때까지 부른 때(만든 지 몇 분)를 모은다.
select pg_temp.new_alert('20000000-0000-0000-0000-000000001621');
select pg_temp.new_alert('20000000-0000-0000-0000-000000001622');
create temp table b6r_calls (first_minute int, minute int);
do $$
declare
  target uuid;
  age interval;
begin
  for start_minute in 1..2 loop
    target := ('20000000-0000-0000-0000-00000000162' || start_minute)::uuid;
    age := start_minute * interval '1 minute';
    loop
      update public.alerts set created_at = now() - age where id = target;
      exit when pg_temp.tick(target) = 0;
      insert into b6r_calls values (start_minute, extract(epoch from age)::int / 60);
      select age + (p.next_attempt_at - date_trunc('minute', now())) into age from public.alert_pushes p where p.alert_id = target;
    end loop;
  end loop;
end $$;
select results_eq(
  $$ select first_minute, count(*)::int, max(minute) > 50 and max(minute) < 60 from b6r_calls group by first_minute order by first_minute $$,
  $$ values (1, 8, true), (2, 8, true) $$,
  '한 시간 동안 8번 부르고, 마지막은 만든 지 50분 뒤 1시간 전이다'
);

update public.alerts set created_at = now() - interval '59 minutes' where id = '20000000-0000-0000-0000-000000001601';
select is(pg_temp.tick('20000000-0000-0000-0000-000000001601'), 1::bigint, '만든 지 59분이면 다시 부른다');
update public.alerts set created_at = now() - interval '1 hour' where id = '20000000-0000-0000-0000-000000001601';
select is(pg_temp.tick('20000000-0000-0000-0000-000000001601'), 0::bigint, '만든 지 1시간이 지나면 그만둔다');
set local role service_role;
select is_empty(
  $$ select public.claim_alert_push('20000000-0000-0000-0000-000000001601', true) $$,
  '1시간이 지난 뒤 늦게 도착한 다시 보내기 요청에는 토큰을 주지 않는다'
);
reset role;

-- 모든 종류
select pg_temp.new_alert('20000000-0000-0000-0000-000000001611', 'no_response');
select pg_temp.new_alert('20000000-0000-0000-0000-000000001612', 'temp_high');
select pg_temp.new_alert('20000000-0000-0000-0000-000000001613', 'temp_low');
select pg_temp.new_alert('20000000-0000-0000-0000-000000001614', 'offline');
select results_eq(
  $$
    select pg_temp.tick(('20000000-0000-0000-0000-00000000161' || n)::uuid) from generate_series(1, 4) n
  $$,
  $$ values (1::bigint), (1), (1), (1) $$,
  '비상 말고 다른 종류의 알림도 다시 부른다'
);


-- 3. 토큰 잡기: 겹친 호출, 도중에 멈춤, 일부만 받음
select pg_temp.new_alert('20000000-0000-0000-0000-000000001602');
set local role service_role;
select set_eq(
  $$ select public.claim_alert_push('20000000-0000-0000-0000-000000001602', false) $$,
  array['b6r-a1', 'b6r-a2'],
  '첫 푸시는 보호자 토큰을 모두 잡는다 (담당자 토큰은 없다)'
);
select is_empty(
  $$ select public.claim_alert_push('20000000-0000-0000-0000-000000001602', true) $$,
  '보내는 중인 토큰은 겹친 다시 보내기가 잡지 못한다'
);
select is_empty(
  $$ select public.claim_alert_push('20000000-0000-0000-0000-000000001602', false) $$,
  '같은 첫 요청이 두 번 와도 잡지 못한다'
);
reset role;
update public.alert_pushes set next_attempt_at = now() where alert_id = '20000000-0000-0000-0000-000000001602';
select private.retry_alert_pushes();
select results_eq(
  $$ select pg_temp.retry_requests(alert_id), retries::int from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001602' $$,
  $$ values (0::bigint, 0) $$,
  '보내는 중이면 예약 작업은 부르지 않고 횟수도 세지 않는다'
);

-- a1만 받고 함수가 멈췄거나 a2가 실패했다
set local role service_role;
select lives_ok(
  $$ select public.mark_alert_push_sent('20000000-0000-0000-0000-000000001602', 'b6r-a1') $$, 'a1에 보냈다고 적는다'
);
reset role;
select is(pg_temp.tick('20000000-0000-0000-0000-000000001602'), 1::bigint, '일부 휴대폰에만 갔으면 다시 부른다');
-- 그사이 새 토큰이 등록됐다 (받은 휴대폰의 바뀐 토큰일 수 있다)
insert into public.push_tokens (token, member_id) values ('b6r-a1-new', '00000000-0000-0000-0000-0000000016a1');
-- a1은 로그아웃했다가 같은 토큰으로 다시 로그인했다
delete from public.push_tokens where token = 'b6r-a1';
insert into public.push_tokens (token, member_id) values ('b6r-a1', '00000000-0000-0000-0000-0000000016a1');
set local role service_role;
select set_eq(
  $$ select public.claim_alert_push('20000000-0000-0000-0000-000000001602', true) $$,
  array['b6r-a2'],
  '못 간 휴대폰만 다시 잡는다 (받은 휴대폰은 다시 등록해도, 뒤에 생긴 토큰은 받은 사람이 있으면 뺀다)'
);
select lives_ok(
  $$ select public.mark_alert_push_sent('20000000-0000-0000-0000-000000001602', 'b6r-a2') $$, 'a2에 보냈다고 적는다'
);
select lives_ok(
  $$ select public.mark_alert_push_sent('20000000-0000-0000-0000-000000001602', 'b6r-a2') $$, '같은 결과를 두 번 적어도 된다'
);
reset role;
select results_eq(
  $$ select actor, member_id, count(*) from public.alert_actions
     where alert_id = '20000000-0000-0000-0000-000000001602' and type = 'notified_guardian' group by actor, member_id $$,
  $$ values ('system', null::uuid, 1::bigint) $$,
  '휴대폰이 여럿이고 나눠 보내도 notified_guardian은 알림에 한 번만 남는다'
);
select is(pg_temp.tick('20000000-0000-0000-0000-000000001602'), 0::bigint, '모두 받았으면 다시 부르지 않는다');
delete from public.push_tokens where token = 'b6r-a1-new';

-- 무효 토큰은 발송 함수가 push_tokens에서 지운다
select pg_temp.new_alert('20000000-0000-0000-0000-000000001603');
set local role service_role;
select is((select count(*) from public.claim_alert_push('20000000-0000-0000-0000-000000001603', false)), 2::bigint, '토큰 두 개를 잡는다');
delete from public.push_tokens where token = 'b6r-a2';
select lives_ok($$ select public.mark_alert_push_sent('20000000-0000-0000-0000-000000001603', 'b6r-a1') $$, 'a1은 받았다');
reset role;
select is(pg_temp.tick('20000000-0000-0000-0000-000000001603'), 0::bigint, '남은 것이 지운 무효 토큰뿐이면 다시 부르지 않는다');
insert into public.push_tokens (token, member_id) values ('b6r-a2', '00000000-0000-0000-0000-0000000016a2');


-- 4. 다시 보내지 않는 경우
-- 확인, 방문 요청, 닫힘
select pg_temp.new_alert('20000000-0000-0000-0000-000000001604');
update public.alerts set state = 'acknowledged' where id = '20000000-0000-0000-0000-000000001604';
select is(pg_temp.tick('20000000-0000-0000-0000-000000001604'), 0::bigint, '누가 확인한 알림은 다시 부르지 않는다');
set local role service_role;
select is_empty(
  $$ select public.claim_alert_push('20000000-0000-0000-0000-000000001604', true) $$,
  '요청이 간 뒤 확인했으면 토큰을 주지 않는다'
);
select is(
  (select count(*) from public.claim_alert_push('20000000-0000-0000-0000-000000001604', false)), 2::bigint,
  '첫 푸시는 지금처럼 확인한 알림에도 보낸다'
);
reset role;
update public.alerts set state = 'visit_requested' where id = '20000000-0000-0000-0000-000000001604';
select is(pg_temp.tick('20000000-0000-0000-0000-000000001604'), 0::bigint, '방문을 요청한 알림은 다시 부르지 않는다');
update public.alerts set state = 'closed', closed_at = now(), close_reason = 'normal' where id = '20000000-0000-0000-0000-000000001604';
select is(pg_temp.tick('20000000-0000-0000-0000-000000001604'), 0::bigint, '닫힌 알림은 다시 부르지 않는다');
set local role service_role;
select is_empty(
  $$ select public.claim_alert_push('20000000-0000-0000-0000-000000001604', false) $$,
  '닫힌 알림은 첫 푸시도 토큰을 주지 않는다'
);
reset role;

-- 토큰이 없는 가구: 부르지 않고 기다리다가, 1시간 안에 토큰이 생기면 보낸다
select pg_temp.new_alert('20000000-0000-0000-0000-000000001605', 'emergency', '10000000-0000-0000-0000-0000000016bb');
select is(pg_temp.tick('20000000-0000-0000-0000-000000001605'), 0::bigint, '보낼 토큰이 없으면 부르지 않는다');
select is(
  (select retries::int from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001605'), 0,
  '토큰을 기다리는 동안 횟수를 세지 않는다'
);
insert into public.push_tokens (token, member_id) values ('b6r-b', '00000000-0000-0000-0000-0000000016b1');
select is(pg_temp.tick('20000000-0000-0000-0000-000000001605'), 1::bigint, '1시간 안에 토큰이 생기면 부른다');

-- 이 마이그레이션 전에 생긴 알림은 alert_pushes에 행이 없다
select pg_temp.new_alert('20000000-0000-0000-0000-000000001606');
delete from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001606';
select is(pg_temp.tick('20000000-0000-0000-0000-000000001606'), 0::bigint, '대상으로 적히지 않은 옛 알림은 다시 부르지 않는다');

-- 옛 발송 함수가 보낸 알림(마이그레이션 반영 뒤 함수 배포 전): 처리 기록만 있고 휴대폰 기록이 없다
select pg_temp.new_alert('20000000-0000-0000-0000-000000001607');
insert into public.alert_actions (alert_id, actor, type) values ('20000000-0000-0000-0000-000000001607', 'system', 'notified_guardian');
select is(pg_temp.tick('20000000-0000-0000-0000-000000001607'), 0::bigint, '옛 발송 함수가 이미 보낸 알림은 다시 부르지 않는다');


-- 5. 설정이 없거나 틀린 경우
select vault.update_secret(id, new_name => 'b6r_project_url_off') from vault.secrets where name = 'project_url';
select lives_ok($$ select pg_temp.new_alert('20000000-0000-0000-0000-000000001608') $$, 'Vault 설정이 없어도 알림은 만들어진다');
select is(pg_temp.tick('20000000-0000-0000-0000-000000001608'), 0::bigint, 'Vault 설정이 없으면 예약 작업도 부르지 않는다');
select is(
  (select retries::int from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001608'), 0,
  'Vault 설정이 없으면 횟수를 세지 않는다'
);
select vault.update_secret(id, 'not a url', 'project_url') from vault.secrets where name = 'b6r_project_url_off';
select lives_ok($$ select pg_temp.new_alert('20000000-0000-0000-0000-000000001609') $$, '주소가 틀려도 알림은 만들어진다');
select is(
  (select count(*) from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001609'), 1::bigint,
  '첫 요청을 넣지 못한 알림도 다시 보낼 대상으로 남는다'
);
select lives_ok($$ select pg_temp.tick('20000000-0000-0000-0000-000000001609') $$, '주소가 틀려도 예약 작업은 실패하지 않는다');
select is(
  (select retries::int from public.alert_pushes where alert_id = '20000000-0000-0000-0000-000000001609'), 1,
  '넣지 못한 요청도 한 번으로 센다'
);
select vault.update_secret(id, 'http://push.test/') from vault.secrets where name = 'project_url';
select is(pg_temp.tick('20000000-0000-0000-0000-000000001609'), 1::bigint, '주소를 고치면 다음 간격에 보낸다');

-- 다시 보낼 대상으로 적지 못해도 알림은 만들어진다 (표에 일부러 막는 제약을 건다)
alter table public.alert_pushes add constraint b6r_block check (alert_id <> '20000000-0000-0000-0000-000000001610');
select lives_ok($$ select pg_temp.new_alert('20000000-0000-0000-0000-000000001610') $$, '다시 보낼 대상으로 적지 못해도 알림은 만들어진다');

select * from finish();
rollback;
