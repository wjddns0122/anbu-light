-- B5 기기 상태·끊김 기록·offline 알림 시험. 실행: supabase test db --workdir software/backend
-- 기준: I3 제안 4절(device_status, device_offline_spans와 그 시험 기준 1~5), 5절(offline 알림, 다시 연결),
-- 2026.12.17 결정(확인 중 끊김, 센서 오류, 기관 단계 offline 알림은 사람이 닫음).
-- 시각은 모두 now()(이 트랜잭션의 시작 시각) 기준으로 만든다. 계산 함수도 같은 now()를 쓴다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다. 개수는 이 시험의 기기(b5-)로 좁혀 센다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(28);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 담당자 A / 가구 B: 보호자 B / 가구 없음: 사용자 N
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000005a1', 'b5-guardian-a@example.com'),
  ('00000000-0000-0000-0000-0000000005b1', 'b5-guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000005c1', 'b5-staff-a@example.com'),
  ('00000000-0000-0000-0000-0000000005d1', 'b5-no-household@example.com');
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000005a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000005b1', 'guardian'),
  ('00000000-0000-0000-0000-0000000005c1', 'staff'),
  ('00000000-0000-0000-0000-0000000005d1', 'guardian')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000005aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000005bb', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000005a1', '10000000-0000-0000-0000-0000000005aa'),
  ('00000000-0000-0000-0000-0000000005c1', '10000000-0000-0000-0000-0000000005aa'),
  ('00000000-0000-0000-0000-0000000005b1', '10000000-0000-0000-0000-0000000005bb');

-- 상태 계산: b5-dev-a(기본), b5-dev-boot(지난 부팅의 확인, 범위 밖 온습도, 센서 회복), b5-dev-moved(A → B),
--   b5-dev-quiet(기록 없음), b5-dev-free(배정 없음)
-- 끊김: b5-off-9m, b5-off-2h(확인 중 끊김, 시험 모드), b5-off-7h, b5-off-ack, b5-off-closed, b5-off-move(끊긴 채 A → B)
insert into public.devices (device_id, token_hash, household_id) values
  ('b5-dev-a', 'test-hash', '10000000-0000-0000-0000-0000000005aa'),
  ('b5-dev-boot', 'test-hash', '10000000-0000-0000-0000-0000000005aa'),
  ('b5-dev-moved', 'test-hash', '10000000-0000-0000-0000-0000000005aa'),
  ('b5-dev-quiet', 'test-hash', '10000000-0000-0000-0000-0000000005aa'),
  ('b5-dev-free', 'test-hash', null),
  ('b5-off-9m', 'test-hash', '10000000-0000-0000-0000-0000000005bb'),
  ('b5-off-2h', 'test-hash', '10000000-0000-0000-0000-0000000005bb'),
  ('b5-off-7h', 'test-hash', '10000000-0000-0000-0000-0000000005bb'),
  ('b5-off-ack', 'test-hash', '10000000-0000-0000-0000-0000000005bb'),
  ('b5-off-closed', 'test-hash', '10000000-0000-0000-0000-0000000005bb'),
  ('b5-off-move', 'test-hash', '10000000-0000-0000-0000-0000000005aa');

-- 트리거는 배정을 now()에 연다. 30일 전부터 배정된 것으로 옮긴다.
update public.device_assignments set valid_from = now() - interval '30 days' where device_id like 'b5-%';

-- b5-dev-moved는 1시간 전에 가구 B로 옮겼다.
update public.devices set household_id = '10000000-0000-0000-0000-0000000005bb' where device_id = 'b5-dev-moved';
update public.device_assignments set valid_to = now() - interval '1 hour'
where device_id = 'b5-dev-moved' and household_id = '10000000-0000-0000-0000-0000000005aa';
update public.device_assignments set valid_from = now() - interval '1 hour'
where device_id = 'b5-dev-moved' and household_id = '10000000-0000-0000-0000-0000000005bb';

-- 기록 하나. 발생 시각은 now() − at (null이면 t_ms 없음), 받은 시각은 now() − rcv.
create function pg_temp.b5_rec(
  device text, boot bigint, seq bigint, type text, name text default null, value integer default null,
  temp real default null, hum real default null, simulated boolean default null,
  at interval default null, rcv interval default '0 seconds', test_mode boolean default false
)
returns void
language sql
as $$
  insert into public.records (device_id, boot_id, seq, type, name, value, temp_c, humidity, simulated, t_ms,
    test_mode, fw, received_at, data)
  values (device, boot, seq, type, name, value, temp, hum, simulated,
    case when at is not null then (extract(epoch from now() - at) * 1000)::bigint end,
    test_mode, '0.3.0', now() - rcv, jsonb_build_object('seq', seq, 'type', type, 'name', name))
  on conflict (device_id, boot_id, seq) do nothing
$$;

-- pg_temp.b5_rec의 at으로 넣은 발생 시각 (밀리초로 자른 값).
create function pg_temp.b5_at(at interval)
returns timestamptz
language sql
as $$
  select to_timestamp(((extract(epoch from now() - at) * 1000)::bigint) / 1000.0)
$$;

-- b5-dev-a 부팅 1
select pg_temp.b5_rec('b5-dev-a', 1, 1, 'env', temp => 21.44, hum => 40.06, simulated => false, at => '20 minutes', rcv => '19 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 2, 'motion', value => 1, at => '15 minutes', rcv => '14 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 3, 'motion', value => 0, at => '14 minutes', rcv => '13 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 4, 'motion', value => 1, rcv => '12 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 5, 'event', 'sht31_error', 0, at => '10 minutes', rcv => '9 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 6, 'event', 'sht31_error', 0, at => '9 minutes', rcv => '8 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 7, 'event', 'check_started', 0, at => '8 minutes', rcv => '7 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 8, 'event', 'check_ask', 0, at => '5 minutes', rcv => '4 minutes');
select pg_temp.b5_rec('b5-dev-a', 1, 9, 'event', 'check_ask', 0, at => '3 minutes', rcv => '2 minutes');

-- b5-dev-boot: 지난 부팅 1에서 확인을 시작한 채 재부팅. 지금 부팅 2에서는 흉내 온도 → 센서 오류 → 범위 밖 온도(센서는 읽음)
select pg_temp.b5_rec('b5-dev-boot', 1, 1, 'event', 'check_started', 0, at => '50 minutes', rcv => '50 minutes');
select pg_temp.b5_rec('b5-dev-boot', 2, 1, 'env', temp => 19.96, hum => 55.04, simulated => true, at => '45 minutes', rcv => '45 minutes');
select pg_temp.b5_rec('b5-dev-boot', 2, 2, 'event', 'sht31_error', 0, at => '44 minutes', rcv => '44 minutes');
select pg_temp.b5_rec('b5-dev-boot', 2, 3, 'env', temp => 200, hum => 50, simulated => false, at => '30 minutes', rcv => '30 minutes');
select pg_temp.b5_rec('b5-dev-boot', 2, 4, 'motion', value => 0, at => '20 minutes', rcv => '20 minutes');

-- b5-dev-moved: 옮기기 전(2시간 전)의 움직임·온습도·확인 시작은 새 가구 B에 보이지 않는다
select pg_temp.b5_rec('b5-dev-moved', 1, 1, 'motion', value => 1, at => '2 hours', rcv => '2 hours');
select pg_temp.b5_rec('b5-dev-moved', 1, 2, 'env', temp => 22, hum => 50, simulated => false, at => '2 hours', rcv => '2 hours');
select pg_temp.b5_rec('b5-dev-moved', 1, 3, 'event', 'check_started', 0, at => '2 hours', rcv => '2 hours');
select pg_temp.b5_rec('b5-dev-moved', 1, 4, 'motion', value => 0, at => '30 minutes', rcv => '30 minutes');

select pg_temp.b5_rec('b5-dev-free', 1, 1, 'motion', value => 0, at => '3 hours', rcv => '3 hours');

select pg_temp.b5_rec('b5-off-9m', 1, 1, 'motion', value => 0, at => '9 minutes', rcv => '9 minutes');
select pg_temp.b5_rec('b5-off-2h', 1, 1, 'motion', value => 1, at => '2 hours 10 minutes', rcv => '2 hours 10 minutes', test_mode => true);
select pg_temp.b5_rec('b5-off-2h', 1, 2, 'event', 'check_started', 0, at => '2 hours 5 minutes', rcv => '2 hours 5 minutes', test_mode => true);
select pg_temp.b5_rec('b5-off-2h', 1, 3, 'event', 'check_ask', 0, at => '2 hours', rcv => '2 hours', test_mode => true);
select pg_temp.b5_rec('b5-off-7h', 1, 1, 'motion', value => 0, at => '7 hours', rcv => '7 hours');
select pg_temp.b5_rec('b5-off-ack', 1, 1, 'motion', value => 0, at => '3 hours', rcv => '3 hours');
select pg_temp.b5_rec('b5-off-closed', 1, 1, 'motion', value => 0, at => '3 hours', rcv => '3 hours');
select pg_temp.b5_rec('b5-off-move', 1, 1, 'motion', value => 0, at => '5 hours', rcv => '5 hours');

-- A1 예약 작업의 성공 기록. 실제 예약 작업이 시험 중에 남기는 기록보다 runid가 크게 넣는다.
insert into cron.job_run_details (jobid, runid, job_pid, database, username, command, status, return_message, start_time, end_time)
select j.jobid, (select coalesce(max(d.runid), 0) + 1000000 from cron.job_run_details d), null, 'postgres', 'postgres',
  j.command, 'succeeded', 'SELECT 1', now() - interval '2 minutes 1 second', now() - interval '2 minutes'
from cron.job j
where j.jobname = 'a1-refresh-hourly-activity';


-- 1. 예약 작업과 첫 계산 (두 번 돌려도 같다)
select results_eq(
  $$
    select jobname::text, schedule, command, username::text, active from cron.job
    where jobname in ('b4-escalate-no-response', 'b5-refresh-device-status')
    order by jobname
  $$,
  $$ values
    ('b4-escalate-no-response', '* * * * *', 'select private.escalate_no_response_alerts()', 'postgres', true),
    ('b5-refresh-device-status', '* * * * *', 'select private.refresh_device_status()', 'postgres', true) $$,
  '예약 작업 B4·B5가 1분마다 표 소유자(postgres) 권한으로 켜져 있다'
);

select lives_ok($$ select private.refresh_device_status() $$, '기기 상태 계산이 돈다');
select lives_ok($$ select private.refresh_device_status() $$, '기기 상태 계산을 다시 돌려도 오류가 없다');

select results_eq(
  $$
    select household_id, last_seen_at, last_motion_at, temp_c, humidity, env_at, env_simulated, sensor_error_at,
      check_started_at, ask_times, fw, test_mode, updated_at, activity_at
    from public.device_status where device_id = 'b5-dev-a'
  $$,
  $$
    values ('10000000-0000-0000-0000-0000000005aa'::uuid, now() - interval '2 minutes', pg_temp.b5_at('15 minutes'),
      21.4::numeric(4,1), 40.1::numeric(4,1), pg_temp.b5_at('20 minutes'), false, pg_temp.b5_at('10 minutes'),
      pg_temp.b5_at('8 minutes'), array[pg_temp.b5_at('5 minutes'), pg_temp.b5_at('3 minutes')], '0.3.0', false,
      now(), now() - interval '2 minutes')
  $$,
  '기기 상태: 마지막 수신, 발생 시각이 있는 마지막 감지 시작, 마지막 온습도(소수 1자리), 이어지는 센서 오류의 첫 시각, 확인 시작과 질문 시각, 펌웨어, 계산 시각, A1 성공 시각'
);

select results_eq(
  $$
    select last_seen_at, temp_c, humidity, env_at, env_simulated, sensor_error_at, check_started_at, ask_times
    from public.device_status where device_id = 'b5-dev-boot'
  $$,
  $$
    values (now() - interval '20 minutes', 20.0::numeric(4,1), 55.0::numeric(4,1), pg_temp.b5_at('45 minutes'), true,
      null::timestamptz, null::timestamptz, '{}'::timestamptz[])
  $$,
  '기기 상태: 지난 부팅의 확인 시작은 확인 중이 아니고, 범위 밖 온습도는 건너뛰며, 센서 오류 뒤에 env가 오면 센서 오류가 풀린다'
);

select results_eq(
  $$
    select household_id, last_seen_at, last_motion_at, temp_c, env_at, check_started_at, sensor_error_at
    from public.device_status where device_id = 'b5-dev-moved'
  $$,
  $$
    values ('10000000-0000-0000-0000-0000000005bb'::uuid, now() - interval '30 minutes', null::timestamptz,
      null::numeric(4,1), null::timestamptz, null::timestamptz, null::timestamptz)
  $$,
  '기기 이동: 가구는 지금 배정이고, 움직임·온습도·확인은 지금 배정 뒤에 생긴 기록으로만 계산한다 (마지막 수신은 그대로)'
);

select set_eq(
  $$
    select device_id, household_id, last_seen_at, ask_times, activity_at
    from public.device_status where device_id in ('b5-dev-quiet', 'b5-dev-free')
  $$,
  $$
    values ('b5-dev-quiet', '10000000-0000-0000-0000-0000000005aa'::uuid, null::timestamptz, '{}'::timestamptz[],
        now() - interval '2 minutes'),
      ('b5-dev-free', null, now() - interval '3 hours', '{}', now() - interval '2 minutes')
  $$,
  '기록이 없는 기기도 행이 있고, 배정이 없는 기기의 household_id는 null이다'
);


-- 2. 끊김 기록 (I3 4절 시험 기준 1·3)
select bag_eq(
  $$
    select device_id, household_id, started_at, ended_at, test_mode
    from public.device_offline_spans where device_id like 'b5-%'
  $$,
  $$
    values
      ('b5-dev-boot', '10000000-0000-0000-0000-0000000005aa'::uuid, now() - interval '20 minutes', null::timestamptz, false),
      ('b5-dev-moved', '10000000-0000-0000-0000-0000000005bb', now() - interval '30 minutes', null, false),
      ('b5-off-2h', '10000000-0000-0000-0000-0000000005bb', now() - interval '2 hours', null, true),
      ('b5-off-7h', '10000000-0000-0000-0000-0000000005bb', now() - interval '7 hours', null, false),
      ('b5-off-ack', '10000000-0000-0000-0000-0000000005bb', now() - interval '3 hours', null, false),
      ('b5-off-closed', '10000000-0000-0000-0000-0000000005bb', now() - interval '3 hours', null, false),
      ('b5-off-move', '10000000-0000-0000-0000-0000000005aa', now() - interval '5 hours', null, false)
  $$,
  '끊김 기록: 마지막 수신 10분이 지난 기기마다 열린 구간이 하나 생기고 (두 번 계산해도 하나), 9분은 없고, 기록이 없거나 배정이 없는 기기는 없다'
);


-- 3. offline 알림 (1시간 보호자, 6시간 기관)
select bag_eq(
  $$
    select device_id, household_id, stage, state, occurred_at, test_mode, last_motion_at, check_started_at
    from public.alerts where kind = 'offline' and device_id like 'b5-%'
  $$,
  $$
    values
      ('b5-off-2h', '10000000-0000-0000-0000-0000000005bb'::uuid, 'guardian', 'open', now() - interval '2 hours', true,
        pg_temp.b5_at('2 hours 10 minutes'), pg_temp.b5_at('2 hours 5 minutes')),
      ('b5-off-7h', '10000000-0000-0000-0000-0000000005bb', 'agency', 'open', now() - interval '7 hours', false, null, null),
      ('b5-off-ack', '10000000-0000-0000-0000-0000000005bb', 'guardian', 'open', now() - interval '3 hours', false, null, null),
      ('b5-off-closed', '10000000-0000-0000-0000-0000000005bb', 'guardian', 'open', now() - interval '3 hours', false, null, null),
      ('b5-off-move', '10000000-0000-0000-0000-0000000005aa', 'guardian', 'open', now() - interval '5 hours', false, null, null)
  $$,
  'offline 알림: 끊긴 지 1시간이면 보호자 단계, 6시간이면 기관 단계. occurred_at은 마지막 수신, 확인 중 끊김은 check_started_at, 시험 모드는 마지막 묶음 값 (두 번 계산해도 하나)'
);

select bag_eq(
  $$
    select a.device_id, x.actor, x.member_id
    from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id like 'b5-%' and x.type = 'notified_agency'
  $$,
  $$ values ('b5-off-7h', 'system', null::uuid) $$,
  'offline 알림: 기관 단계로 올린 알림에만 시스템 notified_agency 기록이 하나 남는다'
);


-- 4. 다시 연결 (I3 4절 시험 기준 2·4, 5절 다시 연결, 2026.12.17 결정 10번)
-- 알림은 이 트랜잭션의 now()에 만들어졌다. 실제처럼 끊긴 지 1시간에 만든 것으로 옮긴다 (reconnected 시각은 받은 시각이
-- 알림보다 이르면 알림 시각으로 올리기 때문이다).
-- 사람이 b5-off-ack를 확인하고 b5-off-closed를 닫았다. b5-off-move는 1시간 전에 끊긴 채 가구 B로 옮겼다.
update public.alerts set created_at = occurred_at + interval '1 hour' where kind = 'offline' and device_id like 'b5-off-%';
update public.alerts set state = 'acknowledged' where kind = 'offline' and device_id = 'b5-off-ack';
update public.alerts set state = 'closed', closed_at = now(), close_reason = 'false_alarm'
where kind = 'offline' and device_id = 'b5-off-closed';
update public.devices set household_id = '10000000-0000-0000-0000-0000000005bb' where device_id = 'b5-off-move';
update public.device_assignments set valid_to = now() - interval '1 hour'
where device_id = 'b5-off-move' and household_id = '10000000-0000-0000-0000-0000000005aa';
update public.device_assignments set valid_from = now() - interval '1 hour'
where device_id = 'b5-off-move' and household_id = '10000000-0000-0000-0000-0000000005bb';

-- 다시 보낸 묶음. b5-off-2h의 묶음에는 끊긴 동안(1시간 전)에 생긴 움직임이 큐에서 함께 온다.
select pg_temp.b5_rec('b5-off-2h', 1, 10, 'motion', value => 1, at => '1 hour', rcv => '30 seconds', test_mode => true);
select pg_temp.b5_rec('b5-off-2h', 1, 11, 'env', temp => 20, hum => 50, simulated => false, at => '30 seconds', rcv => '30 seconds', test_mode => true);
select pg_temp.b5_rec('b5-off-7h', 1, 2, 'motion', value => 0, at => '40 seconds', rcv => '40 seconds');
select pg_temp.b5_rec('b5-off-ack', 1, 2, 'motion', value => 0, at => '20 seconds', rcv => '20 seconds');
select pg_temp.b5_rec('b5-off-closed', 1, 2, 'motion', value => 0, at => '10 seconds', rcv => '10 seconds');

select private.refresh_device_status();
select private.refresh_device_status();

select bag_eq(
  $$
    select device_id, household_id, started_at, ended_at
    from public.device_offline_spans where device_id in ('b5-off-2h', 'b5-off-7h', 'b5-off-move')
  $$,
  $$
    values
      ('b5-off-2h', '10000000-0000-0000-0000-0000000005bb'::uuid, now() - interval '2 hours', now() - interval '30 seconds'),
      ('b5-off-7h', '10000000-0000-0000-0000-0000000005bb', now() - interval '7 hours', now() - interval '40 seconds'),
      ('b5-off-move', '10000000-0000-0000-0000-0000000005aa', now() - interval '5 hours', now() - interval '1 hour'),
      ('b5-off-move', '10000000-0000-0000-0000-0000000005bb', now() - interval '1 hour', null)
  $$,
  '끊김 기록: 다시 받으면 끝은 다시 받은 첫 묶음의 받은 시각이고 (큐의 발생 시각은 보지 않는다), 끊긴 채 옮기면 이전 배정의 끝에서 닫고 새 배정의 시작부터 다시 연다'
);

select results_eq(
  $$
    select a.state, a.stage, a.close_reason, x.type, x.actor, x.created_at
    from public.alerts a join public.alert_actions x on x.alert_id = a.id
    where a.kind = 'offline' and a.device_id = 'b5-off-2h' and x.type = 'reconnected'
    order by x.created_at
  $$,
  $$
    values ('closed', 'guardian', 'device_issue', 'reconnected', 'system', now() - interval '30 seconds')
  $$,
  '다시 연결: 보호자 단계 open 알림에 reconnected(다시 받은 시각)를 남긴다'
);
select results_eq(
  $$
    select x.type, x.actor, x.member_id
    from public.alerts a join public.alert_actions x on x.alert_id = a.id
    where a.kind = 'offline' and a.device_id = 'b5-off-2h' and x.type = 'closed'
  $$,
  $$ values ('closed', 'system', null::uuid) $$,
  '다시 연결: 보호자 단계 open 알림은 사유 device_issue로 닫고 시스템 closed 기록을 남긴다'
);

select set_eq(
  $$
    select a.device_id, a.state, a.stage, a.close_reason, x.type
    from public.alerts a join public.alert_actions x on x.alert_id = a.id
    where a.kind = 'offline' and a.device_id in ('b5-off-7h', 'b5-off-ack', 'b5-off-closed')
  $$,
  $$
    values ('b5-off-7h', 'open', 'agency', null, 'notified_agency'), ('b5-off-7h', 'open', 'agency', null, 'reconnected'),
      ('b5-off-ack', 'acknowledged', 'guardian', null, 'reconnected'),
      ('b5-off-closed', 'closed', 'guardian', 'false_alarm', 'reconnected')
  $$,
  '다시 연결: 기관 단계 알림과 사람이 처리 중인 알림은 닫지 않고, 이미 닫힌 가장 나중 offline 알림에도 reconnected를 남긴다'
);

select is(
  (
    select count(*) from public.alert_actions x join public.alerts a on a.id = x.alert_id
    where a.device_id like 'b5-off-%' and x.type = 'reconnected'
  ),
  4::bigint,
  '다시 연결: 계산을 다시 돌려도 reconnected는 알림마다 하나다'
);

select is(
  (select count(*) from public.alerts where kind = 'offline' and device_id = 'b5-off-move'),
  1::bigint,
  '끊긴 채 옮긴 기기: 새 가구의 끊김은 배정 시작부터 세므로 1시간이 되기 전에는 새 알림이 없다'
);


-- 5. 읽기 (B2 규칙, I3 4절 시험 기준 5)
set local role authenticated;

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000005a1", "role": "authenticated"}';
select set_eq(
  $$ select device_id from public.device_status where device_id like 'b5-%' $$,
  array['b5-dev-a', 'b5-dev-boot', 'b5-dev-quiet'],
  '보호자 A: device_status는 지금 가구 A에 배정된 기기만 (옮겨 간 기기와 배정 없는 기기 제외)'
);
select set_eq(
  $$ select device_id, started_at from public.device_offline_spans where device_id like 'b5-%' $$,
  $$ values ('b5-dev-boot', now() - interval '20 minutes'), ('b5-off-move', now() - interval '5 hours') $$,
  '보호자 A: device_offline_spans는 가구 A의 구간만 (옮기기 전 구간 포함)'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000005c1", "role": "authenticated"}';
select set_eq(
  $$ select device_id from public.device_status where device_id like 'b5-%' $$,
  array['b5-dev-a', 'b5-dev-boot', 'b5-dev-quiet'],
  '담당자 A: device_status는 배정된 가구 A의 기기만'
);
select set_eq(
  $$ select device_id from public.device_offline_spans where device_id like 'b5-%' $$,
  array['b5-dev-boot', 'b5-off-move'],
  '담당자 A: device_offline_spans는 배정된 가구 A의 구간만'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000005b1", "role": "authenticated"}';
select set_eq(
  $$ select device_id from public.device_status where device_id like 'b5-%' $$,
  array['b5-dev-moved', 'b5-off-9m', 'b5-off-2h', 'b5-off-7h', 'b5-off-ack', 'b5-off-closed', 'b5-off-move'],
  '보호자 B: device_status는 가구 B의 기기만'
);
select set_eq(
  $$ select device_id, household_id from public.device_offline_spans where device_id like 'b5-%' $$,
  $$
    values ('b5-dev-moved', '10000000-0000-0000-0000-0000000005bb'::uuid), ('b5-off-2h', '10000000-0000-0000-0000-0000000005bb'),
      ('b5-off-7h', '10000000-0000-0000-0000-0000000005bb'), ('b5-off-ack', '10000000-0000-0000-0000-0000000005bb'),
      ('b5-off-closed', '10000000-0000-0000-0000-0000000005bb'), ('b5-off-move', '10000000-0000-0000-0000-0000000005bb')
  $$,
  '보호자 B: device_offline_spans는 가구 B의 구간만'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000005d1", "role": "authenticated"}';
select is_empty($$ select device_id from public.device_status $$, '가구 없는 사용자: device_status 0행');
select is_empty($$ select device_id from public.device_offline_spans $$, '가구 없는 사용자: device_offline_spans 0행');
select throws_ok(
  $$ update public.device_status set last_seen_at = now() $$,
  '42501', null,
  '앱 사용자는 device_status를 직접 고치지 못한다'
);
select throws_ok(
  $$ select private.refresh_device_status() $$,
  '42501', null,
  '앱 사용자는 기기 상태 계산 함수를 부르지 못한다'
);

reset role;
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select device_id from public.device_status $$, '42501', null, 'anon: device_status를 읽지 못한다');
select throws_ok($$ select device_id from public.device_offline_spans $$, '42501', null, 'anon: device_offline_spans를 읽지 못한다');

reset role;

select * from finish();
rollback;
