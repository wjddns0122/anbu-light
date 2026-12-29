-- AI 시연용 자료(tests/demo/ai_demo_insert.pgsql, ai_demo_delete.pgsql) 시험. 실행: supabase test db --workdir software/backend
-- 사람이 SQL Editor에 붙여 넣는 파일을 \ir로 그대로 돌린다. 그래서 파일과 시험이 어긋나지 않는다.
-- 시험 도구가 tests 폴더만 컨테이너에 연결하므로 두 파일을 이 폴더 아래에 둔다. 확장자가 .sql이 아니라 시험으로 돌지 않는다.
-- 계정 이메일은 파일에 적힌 자리표시자와 같게 만든다. 모두 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);

-- 준비: 시연 계정 둘과, 실제 가구를 흉내 낸 가구 하나 (보호자 G, 담당자 S, 기기, 기록, 알림)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000dec1', 'demo-staff@example.com'),
  ('00000000-0000-0000-0000-00000000dea1', 'demo-guardian@example.com'),
  ('00000000-0000-0000-0000-00000000dec2', 'pilot-staff@example.com'),
  ('00000000-0000-0000-0000-00000000dea2', 'pilot-guardian@example.com');
update public.members set role = 'staff', display_name = '담당자' where id = '00000000-0000-0000-0000-00000000dec2';
insert into public.households (id, alias) values ('10000000-0000-0000-0000-0000000000de', '시범 가구');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-00000000dec2', '10000000-0000-0000-0000-0000000000de'),
  ('00000000-0000-0000-0000-00000000dea2', '10000000-0000-0000-0000-0000000000de');
insert into public.devices (device_id, token_hash, household_id)
values ('demo-test-pilot', 'test-hash', '10000000-0000-0000-0000-0000000000de');
update public.device_assignments set valid_from = now() - interval '3 days' where device_id = 'demo-test-pilot';
insert into public.records (device_id, boot_id, seq, type, value, t_ms, test_mode, received_at, data)
select 'demo-test-pilot', 1, 100 - n, 'motion', 1, extract(epoch from now() - n * interval '20 minutes') * 1000, false,
  now() - n * interval '20 minutes', '{}'
from generate_series(0, 60) n;

-- 푸시 호출을 볼 수 있게 가짜 주소를 넣는다. 되돌리므로 나가지 않는다.
delete from vault.secrets where name in ('project_url', 'push_webhook_secret');
select vault.create_secret('http://127.0.0.1:1', 'project_url');
select vault.create_secret('test-secret', 'push_webhook_secret');
create temp table demo_queue as select id from net.http_request_queue;
insert into public.alerts (household_id, kind, stage, test_mode)
values ('10000000-0000-0000-0000-0000000000de', 'no_response', 'guardian', false);
create function pg_temp.new_requests() returns bigint language sql as $$
  select count(*) from net.http_request_queue q where q.id not in (select id from demo_queue)
$$;
select is(pg_temp.new_requests(), 1::bigint, '알림을 넣으면 푸시 호출이 대기열에 들어간다 (시험의 전제)');

-- public의 모든 표와 예약 작업의 내용. 표마다 한 줄이다.
-- activity_at은 바깥 예약 작업의 실행 기록에서 오므로 뺀다.
create function pg_temp.snapshot() returns table (name text, content text) language plpgsql as $$
declare
  t text;
begin
  for t in select c.oid::regclass::text from pg_class c
    where c.relkind = 'r' and c.relnamespace = 'public'::regnamespace union all select 'cron.job'
  loop
    return query execute format(
      'select %L::text, count(*) || '' '' || coalesce(md5(string_agg((to_jsonb(x) - ''activity_at'')::text, '','' order by (to_jsonb(x) - ''activity_at'')::text)), '''') from %s x', t, t);
  end loop;
end
$$;
select private.refresh_hourly_activity();
select private.refresh_device_status();
create temp table demo_before as select * from pg_temp.snapshot();

-- 1. 넣지 않는 경우. 오류가 나도 이어 가려고 문장마다 되돌린다.
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on

savepoint wrong_account;
delete from auth.users where id = '00000000-0000-0000-0000-00000000dec1';
\ir ../demo/ai_demo_insert.pgsql
select matches(:'LAST_ERROR_MESSAGE'::text, '담당자 이메일의 계정이 없습니다', '담당자 계정이 없으면 넣지 않는다');
select is((select count(*) from public.households where alias like '시연 %'), 0::bigint, '계정이 없으면 가구가 남지 않는다');
rollback to savepoint wrong_account;

insert into public.household_members (member_id, household_id)
values ('00000000-0000-0000-0000-00000000dec1', '10000000-0000-0000-0000-0000000000de');
\ir ../demo/ai_demo_insert.pgsql
select matches(:'LAST_ERROR_MESSAGE'::text, '담당자 계정이 이미 다른 가구에 배정', '다른 가구에 배정된 사람이면 넣지 않는다');
rollback to savepoint wrong_account;

insert into public.push_tokens (token, member_id) values ('demo-test-token', '00000000-0000-0000-0000-00000000dea1');
\ir ../demo/ai_demo_insert.pgsql
select matches(:'LAST_ERROR_MESSAGE'::text, '보호자 계정을 이미 쓰고 있습니다', '앱 알림을 받는 보호자 계정이면 넣지 않는다');
rollback to savepoint wrong_account;

update public.members set role = 'staff' where id = '00000000-0000-0000-0000-00000000dec1';
\ir ../demo/ai_demo_insert.pgsql
select matches(:'LAST_ERROR_MESSAGE'::text, '담당자 계정을 이미 쓰고 있습니다', '이미 담당자로 쓰는 계정이면 넣지 않는다');
rollback to savepoint wrong_account;

\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select results_eq('select * from pg_temp.snapshot() order by name', 'select * from demo_before order by name',
  '넣지 않은 경우에는 아무것도 바뀌지 않는다');

-- 2. 넣기
\ir ../demo/ai_demo_insert.pgsql

create temp view demo_status as
select alias, status, coalesce(open_alert_kind, '-') as kind, coalesce(open_alert_stage, '-') as stage,
  coalesce(open_alert_state, '-') as state, agency_alert_count, staff_count
from public.household_status where household_id::text like 'a1de0000-%';
create temp table demo_expected as select * from (values
  ('시연 1호', 'normal', '-', '-', '-', 0, 1),
  ('시연 2호', 'alert', 'no_response', 'agency', 'open', 1, 1),
  ('시연 3호', 'alert', 'temp_low', 'guardian', 'acknowledged', 0, 1),
  ('시연 4호', 'alert', 'no_response', 'agency', 'visit_requested', 1, 1),
  ('시연 5호', 'offline', 'offline', 'agency', 'open', 1, 1),
  ('시연 6호', 'normal', '-', '-', '-', 0, 1)
) v;
select results_eq('select * from demo_status order by alias', 'select * from demo_expected order by 1',
  '여섯 가구가 뜻한 상태다');
select is(pg_temp.new_requests(), 1::bigint, '시연 알림의 푸시 호출은 대기열에 남지 않는다');
select is((select count(*) from public.household_warning_regions where household_id::text like 'a1de0000-%'), 0::bigint,
  '특보구역 코드가 없어 특보로 단계가 오르지 않는다');
select is(
  (select count(distinct close_reason) from public.alerts
   where household_id::text like 'a1de0000-%' and occurred_at >= date_trunc('day', now(), 'Asia/Seoul') - interval '144 hours'),
  5::bigint, '최근 7일에 닫힌 알림의 사유가 다섯 가지다');
select is(
  (select count(*) from public.alerts a where a.household_id::text like 'a1de0000-%' and a.occurred_at > now()
     or exists (select 1 from public.alert_actions x where x.alert_id = a.id and a.household_id::text like 'a1de0000-%' and x.created_at > now())),
  0::bigint, '앞날의 시각이 없다');
select is(
  (select count(*) from public.alerts a
   where a.household_id::text like 'a1de0000-%' and a.state = 'visit_requested'
     and not exists (select 1 from public.visit_results v where v.alert_id = a.id)),
  1::bigint, '방문을 요청했고 결과가 없는 알림이 하나 있다');

select results_eq(
  $$ select household_id, ended_at is null from public.device_offline_spans where household_id::text like 'a1de0000-%' order by started_at $$,
  $$ values ('a1de0000-0000-4000-8000-000000000005'::uuid, false), ('a1de0000-0000-4000-8000-000000000005'::uuid, true) $$,
  '끊긴 구간은 5호의 지난 것 하나와 열린 것 하나다');

-- 활동: 두 주가 이어지고, 6호는 줄고 3호는 늘었다. 무응답 전에는 움직임이 없다.
create temp view demo_weeks as
select right(h.household_id::text, 1) as n,
  sum(h.motion) filter (where h.hour < x.week) as before, sum(h.motion) filter (where h.hour >= x.week) as recent,
  count(*) as hours, min(h.covered_min) filter (where h.hour < date_trunc('hour', now(), 'Asia/Seoul')) as covered
from public.hourly_activity h, (select date_trunc('day', now(), 'Asia/Seoul') - interval '144 hours' as week) x
where h.household_id::text like 'a1de0000-%'
  and h.hour < date_trunc('hour', now(), 'Asia/Seoul')
  and (h.hour < x.week - (date_trunc('day', now(), 'Asia/Seoul') + interval '24 hours' - date_trunc('hour', now(), 'Asia/Seoul')) or h.hour >= x.week)
group by 1;
select ok((select recent < before * 0.7 from demo_weeks where n = '6'), '6호의 움직임은 그 전 7일보다 뚜렷이 적다');
select ok((select recent > before * 1.2 from demo_weeks where n = '3'), '3호의 움직임은 그 전 7일보다 뚜렷이 많다');
select is((select min(covered) from demo_weeks where n <> '5'), 60, '끊긴 집을 빼면 지난 시간마다 기록이 60분이다');
select is(
  (select sum(h.motion) from public.hourly_activity h join public.alerts a on a.household_id = h.household_id
   where a.alert_no >= 900000 and a.kind = 'no_response'
     and h.hour > a.last_motion_at and h.hour + interval '1 hour' <= a.occurred_at),
  0::bigint, '무응답 알림 앞의 네 시간에는 움직임이 없다');

-- 예약 작업과 같은 계산을 다시 해도 달라지지 않는다.
select is(private.refresh_hourly_activity(), 0, '집계를 다시 계산해도 바뀌는 행이 없다');
select private.escalate_no_response_alerts();
select private.escalate_temperature_alerts();
select results_eq('select * from demo_status order by alias', 'select * from demo_expected order by 1',
  '단계를 올리는 예약 작업이 돌아도 상태가 그대로다');

-- 3. 누구에게 보이는지
create function pg_temp.visible(p_member text) returns text[] language plpgsql as $$
declare
  result text[];
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_member, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select array_agg(alias order by alias) into result from public.household_status;
  reset role;
  return result;
end
$$;
select is(pg_temp.visible('00000000-0000-0000-0000-00000000dec1'),
  array['시연 1호', '시연 2호', '시연 3호', '시연 4호', '시연 5호', '시연 6호'], '시연 담당자에게는 시연 가구만 보인다');
select is(pg_temp.visible('00000000-0000-0000-0000-00000000dec2'), array['시범 가구'], '다른 담당자에게는 시연 가구가 보이지 않는다');
select is(pg_temp.visible('00000000-0000-0000-0000-00000000dea2'), array['시범 가구'], '다른 보호자에게는 시연 가구가 보이지 않는다');

-- 4. 이어 넣는 예약 작업
create function pg_temp.keepalive() returns void language plpgsql as $$
begin
  execute (select command from cron.job where jobname = 'ai-demo-keepalive');
end
$$;
select is((select schedule from cron.job where jobname = 'ai-demo-keepalive'), '*/4 * * * *', '이어 넣는 예약 작업이 하나 있다');
savepoint later;
-- 12분이 지난 것처럼 지난 기록을 뒤로 옮긴다. 5호는 알림이 마지막 수신 시각에 묶여 있어 그대로 둔다.
update public.records set received_at = received_at - interval '12 minutes', t_ms = t_ms - 720000
where device_id like 'ai-demo-%' and device_id <> 'ai-demo-5';
select private.refresh_device_status();
select is((select status from demo_status where alias = '시연 1호'), 'offline', '이어 넣지 않으면 끊김이 된다 (시험의 전제)');
select pg_temp.keepalive();
select private.refresh_device_status();
select results_eq('select * from demo_status order by alias', 'select * from demo_expected order by 1',
  '이어 넣으면 뜻한 상태가 유지되고 5호만 끊김이다');
select is(
  (select count(*) from (select r.seq - lag(r.seq) over (partition by r.device_id order by r.seq) as gap
   from public.records r where r.device_id like 'ai-demo-%') x where x.gap <> 1),
  0::bigint, '이어 넣은 뒤에도 기록 번호에 빈 곳이 없다');
select is((select last_motion_at from public.device_status where device_id = 'ai-demo-2'),
  (select last_motion_at from public.alerts where household_id::text like '%0002' and alert_no >= 900000 and state = 'open') - interval '12 minutes',
  '2호에는 움직임을 넣지 않는다');
rollback to savepoint later;

-- 예약 작업의 명령에서 now()만 바꿔 앞으로 7일 동안 4분마다 돌린 것처럼 넣는다. 무작위는 씨앗을 정해 늘 같게 한다.
create function pg_temp.keepalive_at(p_at timestamptz) returns void language plpgsql as $$
begin
  execute (select replace(command, 'now()', quote_literal(p_at) || '::timestamptz') from cron.job where jobname = 'ai-demo-keepalive');
end
$$;
select setseed(0.5);
create temp table demo_days as
select date_trunc('hour', now()) + interval '1 hour' as day_from;
select count(pg_temp.keepalive_at(day_from + i * interval '4 minutes')) from demo_days, generate_series(0, 7 * 360 - 1) i;
-- 1·3·4·6호의 마지막 날(7일째) 움직임을 처음 넣은 최근 엿새의 하루 평균과 견준다. 1호의 이레 합도 본다.
select ok(
  (select count(*) from public.records r, demo_days where r.device_id in ('ai-demo-1', 'ai-demo-3', 'ai-demo-4', 'ai-demo-6')
     and r.type = 'motion' and r.value = 1 and r.received_at >= day_from + interval '6 days')
  between x.per_day * 0.75 and x.per_day * 1.35
  and (select count(*) / 7.0 from public.records r, demo_days where r.device_id = 'ai-demo-1'
     and r.type = 'motion' and r.value = 1 and r.received_at >= day_from) between x.first_home * 0.8 and x.first_home * 1.3,
  '이레를 이어 넣어도 하루 움직임이 처음과 비슷하다')
from (
  select sum(h.motion) / 6.0 as per_day, sum(h.motion) filter (where h.household_id::text like '%0001') / 6.0 as first_home
  from public.hourly_activity h
  where h.household_id::text similar to 'a1de0000-%(1|3|4|6)'
    and h.hour >= date_trunc('day', now(), 'Asia/Seoul') - interval '144 hours'
    and h.hour < date_trunc('day', now(), 'Asia/Seoul')
) x;
create temp table demo_count as select count(*) as n from public.records;
select pg_temp.keepalive_at(now() + interval '22 days');
select is((select count(*) from public.records), (select n from demo_count), '3주가 지나면 아무것도 넣지 않는다');
rollback to savepoint later;

-- 5. 두 번 넣기
create temp table demo_once as
select name, split_part(content, ' ', 1) as n from pg_temp.snapshot();
\ir ../demo/ai_demo_insert.pgsql
select results_eq('select name, split_part(content, '' '', 1) from pg_temp.snapshot() order by name', 'select * from demo_once order by name',
  '두 번 넣어도 표마다 행 수가 같다');
select results_eq('select * from demo_status order by alias', 'select * from demo_expected order by 1', '두 번 넣어도 상태가 같다');

-- 6. 지우기. 다른 가구의 행이 딸려 지워지면 되돌린다.
savepoint bad_delete;
create function pg_temp.delete_pilot() returns trigger language plpgsql as $$
begin
  delete from public.household_members where household_id = '10000000-0000-0000-0000-0000000000de';
  return null;
end
$$;
create trigger demo_test_bad after delete on public.households for each statement execute function pg_temp.delete_pilot();
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\ir ../demo/ai_demo_delete.pgsql
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
-- 뒤의 결과 조회도 오류가 나므로(지운 기록이 없음) 상태로 확인한다.
select is(
  (select count(*) from public.households where id::text like 'a1de0000-%' or id = '10000000-0000-0000-0000-0000000000de'),
  7::bigint, '다른 가구의 행이 지워지면 전부 되돌린다');
select is((select count(*) from public.household_members where household_id = '10000000-0000-0000-0000-0000000000de'), 2::bigint,
  '다른 가구의 배정이 그대로다');
rollback to savepoint bad_delete;

\ir ../demo/ai_demo_delete.pgsql
select results_eq('select * from pg_temp.snapshot() order by name', 'select * from demo_before order by name',
  '지우면 모든 표와 예약 작업이 처음과 같다');
\ir ../demo/ai_demo_delete.pgsql
select results_eq('select * from pg_temp.snapshot() order by name', 'select * from demo_before order by name',
  '이미 지운 뒤 다시 지워도 같다');

select * from finish();
rollback;
