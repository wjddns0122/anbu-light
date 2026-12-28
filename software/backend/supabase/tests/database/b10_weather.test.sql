-- B10 기상청 특보 연동 시험. 실행: supabase test db --workdir software/backend
-- 기준: 2026-12-24 승인 초안의 동작 규칙과 완료 기준 (software/backend/docs/B10_특보.md 1절).
-- 기상청 응답을 읽는 부분은 함수 단위 시험(functions/tests/weather-test.ts)에서 본다.
-- 시험 데이터(Vault 값 포함)는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다. pg_net은 커밋된 요청만 보낸다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

-- 로컬 DB에 있던 특보는 이 시험에서 뺀다.
delete from public.weather_warnings;

select vault.create_secret('http://weather.test/', 'project_url')
where not exists (select 1 from vault.secrets where name = 'project_url');
select vault.create_secret('b10-test-secret', 'push_webhook_secret')
where not exists (select 1 from vault.secrets where name = 'push_webhook_secret');
select vault.update_secret(id, 'http://weather.test/') from vault.secrets where name = 'project_url';
select vault.update_secret(id, 'b10-test-secret') from vault.secrets where name = 'push_webhook_secret';

-- 경우마다 가구·기기·온도 알림을 하나씩 만든다. 이름으로 경우를 가른다.
-- 알림은 1시간 전에 부팅 1의 seq 100 기록으로 생긴 것으로 한다.
create temp table b10_cases (name text primary key, household_id uuid, device_id text, alert_id uuid);

create function pg_temp.b10_case(
  p_name text,
  p_kind text default 'temp_low',
  p_region text default 'L1100200',
  p_state text default 'open',
  p_test_mode boolean default false,
  p_occurred_at timestamptz default now() - interval '1 hour',
  p_created_at timestamptz default now() - interval '1 hour'
)
returns void
language plpgsql
as $$
declare
  c b10_cases;
begin
  c := row(p_name, gen_random_uuid(), 'b10-' || p_name, gen_random_uuid());
  insert into b10_cases select c.*;
  insert into public.households (id, alias) values (c.household_id, '시험 가구 ' || p_name);
  insert into public.devices (device_id, token_hash, household_id) values (c.device_id, 'test-hash', c.household_id);
  if p_region is not null then
    insert into public.household_warning_regions (household_id, region_code) values (c.household_id, p_region);
  end if;
  insert into public.alerts (id, household_id, kind, stage, state, test_mode, device_id, boot_id, seq,
    occurred_at, created_at, closed_at, close_reason)
  values (c.alert_id, c.household_id, p_kind, 'guardian', p_state, p_test_mode, c.device_id, 1, 100,
    p_occurred_at, p_created_at,
    case when p_state = 'closed' then now() end, case when p_state = 'closed' then 'normal' end);
end;
$$;

-- 온습도 기록. p_at이 잰 시각이고, p_clock이 거짓이면 기기가 시각을 몰라 t_ms가 비어 있다.
create function pg_temp.b10_env(
  p_name text, p_temp real, p_at timestamptz, p_seq bigint,
  p_boot bigint default 1, p_received_at timestamptz default null, p_clock boolean default true
)
returns void
language sql
as $$
  insert into public.records (device_id, boot_id, seq, type, temp_c, humidity, t_ms, test_mode, data, received_at)
  values ('b10-' || p_name, p_boot, p_seq, 'env', p_temp, 40,
    case when p_clock then (extract(epoch from p_at) * 1000)::bigint end, false, '{"type": "env"}', coalesce(p_received_at, p_at))
$$;

create function pg_temp.b10_stage(p_name text)
returns text
language sql
as $$ select a.stage from public.alerts a join b10_cases c on c.alert_id = a.id where c.name = p_name $$;

-- 특보를 하나만 두고 올림을 돌린 뒤 그 경우의 단계를 돌려준다. 돌려준 뒤 단계와 기록은 되돌린다.
create function pg_temp.b10_with_warning(
  p_name text, p_region text, p_level text, p_effective_at timestamptz, p_fetched_at timestamptz default now()
)
returns text
language plpgsql
as $$
declare
  result text;
begin
  delete from public.weather_warnings;
  insert into public.weather_warnings (region_code, kind, level, effective_at, fetched_at)
  values (p_region, 'cold', p_level, p_effective_at, p_fetched_at);
  perform private.escalate_temperature_alerts();
  result := pg_temp.b10_stage(p_name);
  delete from public.alert_actions x using b10_cases c where x.alert_id = c.alert_id and c.name = p_name;
  update public.alerts a set stage = 'guardian' from b10_cases c where a.id = c.alert_id and c.name = p_name;
  delete from public.weather_warnings;
  return result;
end;
$$;


-- 1. 특보 판정 (완료 기준 3, 5). 온도 기록이 없는 저온 알림 하나로 본다.
select pg_temp.b10_case('judge');

select is(pg_temp.b10_with_warning('judge', 'L1100200', 'advisory', now() - interval '1 hour'), 'agency', '주의보는 특보 중이다');
select is(pg_temp.b10_with_warning('judge', 'L1100200', 'warning', now() - interval '1 hour'), 'agency', '경보는 특보 중이다');
select is(pg_temp.b10_with_warning('judge', 'L1100200', 'critical', now()), 'agency', '중대경보는 특보 중이다 (발효시각이 지금이어도)');
select is(pg_temp.b10_with_warning('judge', 'L1100000', 'advisory', now()), 'agency', '상위 구역(서울)의 특보도 해당한다');
select is(pg_temp.b10_with_warning('judge', 'L1100200', 'warning', now() + interval '1 minute'), 'guardian', '아직 발효되지 않은 특보는 특보 중이 아니다');
select is(pg_temp.b10_with_warning('judge', 'L1100100', 'warning', now()), 'guardian', '서울의 다른 구역 특보는 해당하지 않는다');
select is(pg_temp.b10_with_warning('judge', 'L1110000', 'warning', now()), 'guardian', '다른 시·도의 특보는 해당하지 않는다');
select is(
  pg_temp.b10_with_warning('judge', 'L1100200', 'warning', now() - interval '1 day', now() - interval '2 hours 59 minutes'),
  'agency', '조회가 멈춰도 마지막으로 읽은 지 3시간까지는 그 특보를 쓴다'
);
select is(
  pg_temp.b10_with_warning('judge', 'L1100200', 'warning', now() - interval '1 day', now() - interval '3 hours'),
  'guardian', '마지막으로 읽은 지 3시간이 되면 올리지 않는다'
);
select throws_ok(
  $$ insert into public.weather_warnings (region_code, kind, level, effective_at) values ('L1100200', 'cold', 'preliminary', now()) $$,
  '23514', null, '예비특보는 저장할 수 없다'
);


-- 2. 동작 규칙 (초안 2절 표의 모든 줄, 완료 기준 1)
select pg_temp.b10_case('no-temp');
select pg_temp.b10_case('opposite', 'temp_high');
select pg_temp.b10_case('acked', p_state => 'acknowledged');
select pg_temp.b10_case('closed', p_state => 'closed');
select pg_temp.b10_case('test-mode', p_test_mode => true);
select pg_temp.b10_case('no-region', p_region => null);

-- 알림 뒤에 잰 온도
select pg_temp.b10_case('still-cold');
select pg_temp.b10_env('still-cold', 20, now() - interval '30 minutes', 101);
select pg_temp.b10_env('still-cold', 14, now() - interval '10 minutes', 102);
select pg_temp.b10_case('normal');
select pg_temp.b10_env('normal', 14, now() - interval '30 minutes', 101);
select pg_temp.b10_env('normal', 20, now() - interval '10 minutes', 102);
-- 정상은 15.5℃ 초과, 32.5℃ 미만이다
select pg_temp.b10_case('edge-15.5');
select pg_temp.b10_env('edge-15.5', 15.5, now() - interval '10 minutes', 101);
select pg_temp.b10_case('edge-15.6');
select pg_temp.b10_env('edge-15.6', 15.6, now() - interval '10 minutes', 101);
select pg_temp.b10_case('edge-32.4');
select pg_temp.b10_env('edge-32.4', 32.4, now() - interval '10 minutes', 101);
select pg_temp.b10_case('edge-32.5');
select pg_temp.b10_env('edge-32.5', 32.5, now() - interval '10 minutes', 101);
-- 마지막 온도가 알림보다 먼저 잰 값이다 (그 뒤 끊김). 시각을 모르는 기록이 알림과 함께 늦게 와도 같다
select pg_temp.b10_case('before-only');
select pg_temp.b10_env('before-only', 20, now() - interval '61 minutes', 99);
select pg_temp.b10_case('before-no-clock', p_occurred_at => null);
select pg_temp.b10_env('before-no-clock', 20, now() - interval '1 hour', 99, p_clock => false);
select pg_temp.b10_case('before-late', p_created_at => now() - interval '20 minutes');
select pg_temp.b10_env('before-late', 20, now() - interval '61 minutes', 99, p_received_at => now() - interval '20 minutes');
-- 기기를 껐다 켠 뒤 (부팅 2, seq는 다시 작은 수부터) 잰 온도는 시각으로 앞뒤를 가른다
select pg_temp.b10_case('reboot-normal');
select pg_temp.b10_env('reboot-normal', 20, now() - interval '10 minutes', 1, 2);
-- 재부팅 뒤 시각을 모르는 정상 온도, 시각을 아는 위험 온도가 차례로 쌓였다가 한 묶음으로 늦게 왔다. 나중 것은 seq로 정한다
select pg_temp.b10_case('reboot-mixed');
select pg_temp.b10_env('reboot-mixed', 20, now() - interval '10 minutes', 1, 2, p_clock => false);
select pg_temp.b10_env('reboot-mixed', 14, now() - interval '20 minutes', 2, 2, p_received_at => now() - interval '10 minutes');
select pg_temp.b10_case('old-boot');
select pg_temp.b10_env('old-boot', 20, now() - interval '2 hours', 500, 7);
-- 센서 오류: 온도 값이 없는 기록과 범위를 벗어난 값은 온도로 보지 않는다
select pg_temp.b10_case('sensor-error');
select pg_temp.b10_env('sensor-error', null, now() - interval '10 minutes', 101);
-- 온도 정상 기록이 있는 알림 (확인한 알림은 temp_normal이 와도 닫히지 않는다)
select pg_temp.b10_case('temp-normal', p_state => 'acknowledged');
insert into public.alert_actions (alert_id, actor, type)
select alert_id, 'system', 'temp_normal' from b10_cases where name = 'temp-normal';

-- 특보가 나중에 발효되는 경우: 특보 없이 먼저 돌린다
select private.escalate_temperature_alerts();
select is_empty(
  $$ select c.name from b10_cases c join public.alerts a on a.id = c.alert_id where a.stage <> 'guardian' $$,
  '특보가 없으면 아무 알림도 올리지 않는다'
);

create temp table b10_push_before as select count(*) as n from net.http_request_queue;
insert into public.weather_warnings (region_code, kind, level, effective_at) values
  ('L1100200', 'cold', 'advisory', now()), ('L1100200', 'cold', 'warning', now());
select lives_ok($$ select private.escalate_temperature_alerts() $$, '올림이 돈다');
select lives_ok($$ select private.escalate_temperature_alerts() $$, '올림을 다시 돌려도 오류가 없다');

select results_eq(
  $$ select c.name, a.stage, a.state from b10_cases c join public.alerts a on a.id = c.alert_id order by c.name collate "C" $$,
  $$ values
    ('acked', 'agency', 'acknowledged'),
    ('before-late', 'agency', 'open'),
    ('before-no-clock', 'agency', 'open'),
    ('before-only', 'agency', 'open'),
    ('closed', 'guardian', 'closed'),
    ('edge-15.5', 'agency', 'open'),
    ('edge-15.6', 'guardian', 'open'),
    ('edge-32.4', 'guardian', 'open'),
    ('edge-32.5', 'agency', 'open'),
    ('judge', 'agency', 'open'),
    ('no-region', 'guardian', 'open'),
    ('no-temp', 'agency', 'open'),
    ('normal', 'guardian', 'open'),
    ('old-boot', 'agency', 'open'),
    ('opposite', 'guardian', 'open'),
    ('reboot-mixed', 'agency', 'open'),
    ('reboot-normal', 'guardian', 'open'),
    ('sensor-error', 'agency', 'open'),
    ('still-cold', 'agency', 'open'),
    ('temp-normal', 'guardian', 'acknowledged'),
    ('test-mode', 'agency', 'open') $$,
  '한파 특보가 나중에 발효돼도 열린 저온 알림을 올린다 (확인함, 시험 모드, 온도 모름 포함). 고온, 닫힘, 정상 온도, 온도 정상 기록, 구역 코드 없음은 올리지 않는다'
);
select results_eq(
  $$
    select c.name, count(x.id), bool_and(x.actor = 'system' and x.member_id is null)
    from b10_cases c
    join public.alerts a on a.id = c.alert_id and a.stage = 'agency'
    left join public.alert_actions x on x.alert_id = a.id and x.type = 'notified_agency'
    group by c.name having count(x.id) <> 1 or not bool_and(x.actor = 'system' and x.member_id is null)
  $$,
  $$ select null::text, null::bigint, null::boolean where false $$,
  '두 번 돌려도 올린 알림마다 시스템 notified_agency 기록이 하나다'
);
select is(
  (select count(*) from public.alert_actions x join b10_cases c on c.alert_id = x.alert_id where x.type = 'notified_agency'),
  13::bigint, '올리지 않은 알림에는 기록이 없다'
);
select is(
  (select count(*) from net.http_request_queue), (select n from b10_push_before), '올려도 보호자 푸시 요청이 늘지 않는다'
);

-- 폭염 특보 중 고온은 올리고, 저온은 올리지 않는다
select pg_temp.b10_case('heat-low', 'temp_low');
delete from public.weather_warnings;
insert into public.weather_warnings (region_code, kind, level, effective_at) values ('L1100200', 'heat', 'advisory', now());
select private.escalate_temperature_alerts();
select is(
  array[pg_temp.b10_stage('opposite'), pg_temp.b10_stage('heat-low')], array['agency', 'guardian'],
  '폭염 특보 중에는 고온 알림을 올리고 저온 알림은 올리지 않는다'
);

-- 특보 해제: 이미 올린 알림은 기관 단계로 둔다. 그 뒤 온도 정상 기록이 오면 아무도 처리하지 않은 알림은 닫힌다
delete from public.weather_warnings;
select private.escalate_temperature_alerts();
select is(pg_temp.b10_stage('no-temp'), 'agency', '특보가 해제돼도 이미 올린 알림은 기관 단계다');
insert into public.records (device_id, boot_id, seq, type, name, test_mode, data)
values ('b10-no-temp', 1, 101, 'event', 'temp_normal', false, '{"type": "event"}');
select results_eq(
  $$ select a.stage, a.state, a.close_reason from public.alerts a join b10_cases c on c.alert_id = a.id where c.name = 'no-temp' $$,
  $$ values ('agency', 'closed', 'normal') $$,
  '온도 정상 기록이 오면 아무도 처리하지 않은 기관 단계 알림은 저절로 닫힌다'
);


-- 3. 저장 (완료 기준 4, 5). Edge Function처럼 service_role로 부른다.
insert into public.weather_warnings (region_code, kind, level, effective_at) values
  ('L1100200', 'heat', 'warning', now()), ('TEST0001', 'heat', 'advisory', '2026-12-24 00:00+09');
set local role service_role;
select lives_ok(
  $$
    select public.save_weather_warnings('[
      {"region_code": "L1100200", "kind": "cold", "level": "advisory", "effective_at": "2026-12-24T09:00:00+09:00"},
      {"region_code": "L1100200", "kind": "cold", "level": "advisory", "effective_at": "2026-12-24T09:00:00+09:00"}
    ]')
  $$,
  '정상 응답을 저장한다 (같은 행이 두 번 와도)'
);
select results_eq(
  $$ select region_code, kind, level, effective_at from public.weather_warnings order by region_code $$,
  $$ values
    ('L1100200', 'cold', 'advisory', '2026-12-24 09:00+09'::timestamptz),
    ('TEST0001', 'heat', 'advisory', '2026-12-24 00:00+09') $$,
  '저장된 특보를 응답으로 통째로 바꾼다. 사라진 특보는 없어지고 시험 코드의 특보는 남는다'
);
-- 1시간 전에 성공하고 지금 실패한 상태로 둔다. 거절된 저장이 이 상태를 바꾸지 않는지 본다
update public.weather_fetch_status set last_attempt_at = now(), last_success_at = now() - interval '1 hour', last_error = '키 없음' where id;
select throws_ok($$ select public.save_weather_warnings(null) $$, 'P0001', 'invalid_input', 'null은 특보 없음으로 저장하지 않는다');
select throws_ok($$ select public.save_weather_warnings('{}') $$, 'P0001', 'invalid_input', '배열이 아닌 값은 특보 없음으로 저장하지 않는다');
select results_eq(
  $$ select last_success_at, last_error, (select count(*) from public.weather_warnings) from public.weather_fetch_status $$,
  $$ values (now() - interval '1 hour', '키 없음', 2::bigint) $$,
  '거절된 저장은 마지막 성공 시각, 실패 이유, 저장된 특보를 바꾸지 않는다'
);
select public.save_weather_warnings('[]');
select results_eq(
  $$ select last_success_at, last_error, (select count(*) from public.weather_warnings where region_code like 'L%') from public.weather_fetch_status $$,
  $$ values (now(), null::text, 0::bigint) $$,
  '빈 정상 응답이면 특보가 없어지고 성공 시각이 바뀌고 실패 이유가 지워진다'
);
reset role;


-- 4. 조회 요청
select private.request_weather_fetch();
select results_eq(
  $$ select method::text, url, headers ->> 'Authorization' from net.http_request_queue where url like '%/weather' $$,
  $$ values ('POST', 'http://weather.test/functions/v1/weather', 'Bearer b10-test-secret') $$,
  '조회 요청은 Vault의 주소·비밀값으로 weather 함수를 부른다'
);
select vault.update_secret(id, new_name => 'b10_project_url_off') from vault.secrets where name = 'project_url';
select private.request_weather_fetch();
select is(
  (select count(*) from net.http_request_queue where url like '%/weather'), 1::bigint, 'Vault 설정이 없으면 부르지 않는다'
);
select results_eq(
  $$ select jobname::text, schedule::text from cron.job where jobname like 'b10-%' order by jobname $$,
  $$ values ('b10-escalate-temperature', '* * * * *'), ('b10-fetch-weather-warnings', '*/10 * * * *') $$,
  '올림은 1분, 조회는 10분마다 돈다'
);


-- 5. 특보 조회가 한 번도 성공하지 않았어도 수신과 보호자 알림은 그대로다 (완료 기준 6)
select vault.update_secret(id, new_name => 'project_url') from vault.secrets where name = 'b10_project_url_off';
delete from public.weather_warnings;
update public.weather_fetch_status set last_success_at = null, last_error = '키 없음' where id;
set local role service_role;
insert into public.records (device_id, boot_id, seq, type, name, test_mode, data)
values ('b10-no-region', 2, 1, 'event', 'temp_low', false, '{"type": "event"}');
reset role;
select private.escalate_temperature_alerts();
select results_eq(
  $$
    select a.stage, a.state, (
      select count(*) from net.http_request_queue q
      where q.url like '%/push' and convert_from(q.body, 'utf8')::jsonb -> 'record' ->> 'id' = a.id::text
    )
    from public.alerts a where a.device_id = 'b10-no-region' and a.boot_id = 2
  $$,
  $$ values ('guardian', 'open', 1::bigint) $$,
  '특보 조회가 멈춰 있어도 온도 기록으로 보호자 단계 알림과 푸시 요청이 생긴다'
);

select * from finish();
rollback;
