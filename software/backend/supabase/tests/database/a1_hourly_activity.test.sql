-- A1 시간대별 활동·온습도 집계 시험. 실행: supabase test db --workdir software/backend
-- 설계와 시험 번호(T1~T21)는 software/ai/docs/A1_시간대별_집계_설계.md 11절.
-- 기록은 수신 함수(service_role)처럼 records에 on conflict do nothing으로 넣고, 계산은 예약 작업처럼 postgres로
-- private.refresh_hourly_activity(시작, 끝)을 부른다. 예약 실행 자체는 이 트랜잭션 안에서 돌지 않으므로 등록만 확인한다.
-- 시각은 모두 고정값(2026-11, KST)이다. T21만 now() 기준이다. 인자 없는 계산은 T21에서만 한다 (T17은 권한 오류만 확인).
-- 유실 칸은 같은 부팅의 seq 빈 번호로 정하므로, T19·T20이 아닌 부팅은 seq를 1부터 빈틈없이 쓴다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(85);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 기기 a1-dev-a·a1-dev-a2·a1-dev-gap·a1-dev-fix / 가구 B: 보호자 B
-- a1-dev-move: A → B (2026-11-22 14:20) / a1-dev-move2: A → B (2026-11-23 15:20)
-- a1-dev-move3: A → B (2026-11-23 16:22, 5분 칸 중간) / a1-dev-move4: A → B (2026-11-23 18:20, 뒤 기록과 같은 순간)
-- a1-dev-empty: A로 넣고 같은 트랜잭션에서 B로 (A 구간은 길이 0, 2026-11-23 17:32)
-- a1-dev-none: 미배정 / a1-dev-new: 가구 없이 넣은 뒤 A에 배정 (B9 등록 경로)
-- a1-dev-hist·a1-dev-svc: 기록 없이 배정 이력 규칙만 확인 (T14·T17)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000a1a', 'a1-guardian-a@example.com'),
  ('00000000-0000-0000-0000-000000000a1b', 'a1-guardian-b@example.com');
-- auth.users 트리거가 보호자 행을 만든다. 역할만 맞춘다.
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-000000000a1a', 'guardian'),
  ('00000000-0000-0000-0000-000000000a1b', 'guardian')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-000000000a1a', '시험 가구 A'),
  ('10000000-0000-0000-0000-000000000a1b', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-000000000a1a', '10000000-0000-0000-0000-000000000a1a'),
  ('00000000-0000-0000-0000-000000000a1b', '10000000-0000-0000-0000-000000000a1b');
insert into public.devices (device_id, token_hash, household_id) values
  ('a1-dev-a', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-a2', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-gap', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-fix', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-move', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-move2', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-move3', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-move4', 'test-hash', '10000000-0000-0000-0000-000000000a1a'),
  ('a1-dev-none', 'test-hash', null),
  ('a1-dev-new', 'test-hash', null);

-- 기록 하나를 수신 함수와 같은 모양으로 넣는다. t_ms를 따로 주지 않으면 at에서 만든다.
-- 받은 시각을 따로 주지 않으면 발생 1분 뒤에 받은 것으로 한다.
create function pg_temp.a1_rec(
  device text, boot bigint, seq bigint, type text, at timestamptz,
  value integer default null, temp real default null, hum real default null,
  simulated boolean default null, test_mode boolean default false, name text default null,
  received timestamptz default null, uptime bigint default null, t_ms bigint default null
)
returns void
language sql
as $$
  insert into public.records (device_id, boot_id, seq, type, name, value, temp_c, humidity, simulated,
    uptime_ms, t_ms, test_mode, received_at, data)
  values (device, boot, seq, type, name, value, temp, hum, simulated, uptime,
    coalesce(t_ms, (extract(epoch from at) * 1000)::bigint), test_mode,
    coalesce(received, at + interval '1 minute'), jsonb_build_object('seq', seq, 'type', type))
  on conflict (device_id, boot_id, seq) do nothing
$$;


-- T1·T2 구조 (postgres)

select set_eq(
  $$
    select a.attname::text, format_type(a.atttypid, a.atttypmod)
    from pg_attribute a
    where a.attrelid = 'public.hourly_activity'::regclass and a.attnum > 0 and not a.attisdropped
  $$,
  $$ values
    ('household_id', 'uuid'), ('hour', 'timestamp with time zone'), ('motion', 'integer'),
    ('temp', 'numeric(4,1)[]'), ('hum', 'numeric(4,1)[]'), ('covered_min', 'integer'), ('test_n', 'integer'),
    ('last_motion_at', 'timestamp with time zone'), ('alive_slots', 'integer'), ('lost_slots', 'integer'),
    ('updated_at', 'timestamp with time zone') $$,
  'T1: hourly_activity의 열과 형이 설계 3.1절과 같다'
);
select set_eq(
  $$
    select a.attname::text, format_type(a.atttypid, a.atttypmod)
    from pg_attribute a
    where a.attrelid = 'public.device_assignments'::regclass and a.attnum > 0 and not a.attisdropped
  $$,
  $$ values
    ('id', 'uuid'), ('device_id', 'text'), ('household_id', 'uuid'),
    ('valid_from', 'timestamp with time zone'), ('valid_to', 'timestamp with time zone') $$,
  'T1: device_assignments의 열과 형이 설계 3.2절과 같다'
);
select col_is_pk('public', 'hourly_activity', array['household_id', 'hour'], 'T1: hourly_activity의 기본 키는 (household_id, hour)');
select ok(
  (select bool_and(c.relrowsecurity) from pg_class c
   where c.oid in ('public.hourly_activity'::regclass, 'public.device_assignments'::regclass)),
  'T1: 두 표 모두 RLS가 켜져 있다'
);
select has_extension('extensions', 'btree_gist', 'T1: btree_gist는 extensions에 있다');
select has_extension('pg_catalog', 'pg_cron', 'T1: pg_cron은 확장 정의대로 pg_catalog에 있다');
select has_index('public', 'records', 'records_received_at_idx', array['received_at'], 'T1: records에 받은 시각 색인이 있다');

select triggers_are('public', 'records', array['records_create_alert'], 'T2: A1은 records에 트리거를 더하지 않는다 (수신 경로 그대로)');
select has_trigger('public', 'devices', 'devices_track_assignment', 'T2: devices에 배정 이력 트리거가 있다');
select results_eq(
  $$
    select p.oid::regprocedure::text, p.prosecdef, p.proconfig = array['search_path=""']
    from pg_proc p
    where p.pronamespace = 'private'::regnamespace
      and p.proname in ('refresh_hourly_activity', 'track_device_assignment')
    order by 1
  $$,
  $$ values
    ('private.refresh_hourly_activity(timestamp with time zone,timestamp with time zone)', false, true),
    ('private.track_device_assignment()', false, true) $$,
  'T2: 두 함수는 private에 있고 security definer가 아니며 설정은 search_path뿐이다'
);
select set_eq(
  $$
    select jobname::text, schedule, command, username::text, active from cron.job
    where jobname in ('a1-refresh-hourly-activity', 'cron-delete-run-details')
  $$,
  $$ values
    ('a1-refresh-hourly-activity', '* * * * *', 'select private.refresh_hourly_activity()', 'postgres', true),
    ('cron-delete-run-details', '30 18 * * *', 'delete from cron.job_run_details where end_time < now() - interval ''7 days''',
     'postgres', true) $$,
  'T2: 예약 작업 두 개가 설계 8.1절의 주기와 명령으로, 표 소유자(postgres) 권한으로 켜져 있다'
);


-- 배정 구간을 고정 시각으로 고친다 (트리거는 now()로 연다)
update public.device_assignments set valid_from = '2026-11-01 00:00:00+09'
where device_id in ('a1-dev-a', 'a1-dev-a2', 'a1-dev-gap', 'a1-dev-fix', 'a1-dev-move', 'a1-dev-move2', 'a1-dev-move3',
  'a1-dev-move4');

-- T14 B9 등록 경로: 가구 없이 넣은 기기를 나중에 배정한다
select is(
  (select count(*) from public.device_assignments where device_id = 'a1-dev-new'),
  0::bigint,
  'T14: 가구 없이 넣은 기기는 배정 구간이 없다'
);
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1a' where device_id = 'a1-dev-new';
select results_eq(
  $$ select household_id, valid_to from public.device_assignments where device_id = 'a1-dev-new' $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, null::timestamptz) $$,
  'T14: 가구 없이 넣은 기기를 update로 배정하면 열린 구간이 1개 생긴다 (B9 등록 경로)'
);
update public.device_assignments set valid_from = '2026-11-01 00:00:00+09' where device_id = 'a1-dev-new';

-- T15 이동: a1-dev-move를 2026-11-22 14:20에 A에서 B로 옮긴다
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-move';
update public.device_assignments set valid_to = '2026-11-22 14:20:00+09'
where device_id = 'a1-dev-move' and household_id = '10000000-0000-0000-0000-000000000a1a';
update public.device_assignments set valid_from = '2026-11-22 14:20:00+09'
where device_id = 'a1-dev-move' and household_id = '10000000-0000-0000-0000-000000000a1b';

-- T20 이동: a1-dev-move2를 2026-11-23 15:20에 A에서 B로 옮긴다
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-move2';
update public.device_assignments set valid_to = '2026-11-23 15:20:00+09'
where device_id = 'a1-dev-move2' and household_id = '10000000-0000-0000-0000-000000000a1a';
update public.device_assignments set valid_from = '2026-11-23 15:20:00+09'
where device_id = 'a1-dev-move2' and household_id = '10000000-0000-0000-0000-000000000a1b';

-- T20 이동: a1-dev-move3을 2026-11-23 16:22(5분 칸 중간)에 A에서 B로 옮긴다
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-move3';
update public.device_assignments set valid_to = '2026-11-23 16:22:00+09'
where device_id = 'a1-dev-move3' and household_id = '10000000-0000-0000-0000-000000000a1a';
update public.device_assignments set valid_from = '2026-11-23 16:22:00+09'
where device_id = 'a1-dev-move3' and household_id = '10000000-0000-0000-0000-000000000a1b';

-- T20 이동: a1-dev-move4를 2026-11-23 18:20(뒤 기록의 발생 시각과 같은 순간)에 A에서 B로 옮긴다
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-move4';
update public.device_assignments set valid_to = '2026-11-23 18:20:00+09'
where device_id = 'a1-dev-move4' and household_id = '10000000-0000-0000-0000-000000000a1a';
update public.device_assignments set valid_from = '2026-11-23 18:20:00+09'
where device_id = 'a1-dev-move4' and household_id = '10000000-0000-0000-0000-000000000a1b';

-- T20 길이 0 구간: a1-dev-empty를 A로 넣고 같은 트랜잭션에서 B로 옮긴다 (A 구간은 [T, T)). T를 2026-11-23 17:32로 고친다
insert into public.devices (device_id, token_hash, household_id)
values ('a1-dev-empty', 'test-hash', '10000000-0000-0000-0000-000000000a1a');
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-empty';
update public.device_assignments set valid_from = '2026-11-23 17:32:00+09', valid_to = '2026-11-23 17:32:00+09'
where device_id = 'a1-dev-empty' and household_id = '10000000-0000-0000-0000-000000000a1a';
update public.device_assignments set valid_from = '2026-11-23 17:32:00+09'
where device_id = 'a1-dev-empty' and household_id = '10000000-0000-0000-0000-000000000a1b';


-- 기록 (service_role, 수신 함수와 같은 역할)
set local role service_role;

-- T3 온습도 통계 (A 2026-11-20 01시, 미끼는 02시)
select pg_temp.a1_rec('a1-dev-a', 3, 1, 'env', '2026-11-20 01:10:00+09', temp => 21.0, hum => 40);
select pg_temp.a1_rec('a1-dev-a', 3, 2, 'env', '2026-11-20 01:20:00+09', temp => 22.0, hum => 41);
select pg_temp.a1_rec('a1-dev-a', 3, 3, 'env', '2026-11-20 01:30:00+09', temp => 23.5, hum => 43);
select pg_temp.a1_rec('a1-dev-a', 3, 4, 'env', '2026-11-20 02:10:00+09', temp => 30.0, hum => 60);

-- T4 시간 경계 (08시·09시)
select pg_temp.a1_rec('a1-dev-a', 4, 1, 'env', '2026-11-20 08:59:59.999+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 4, 2, 'env', '2026-11-20 09:00:00.000+09', temp => 20, hum => 50);

-- T5 움직임 (03시)
select pg_temp.a1_rec('a1-dev-a', 5, 1, 'motion', '2026-11-20 03:05:00+09', value => 1);
select pg_temp.a1_rec('a1-dev-a', 5, 2, 'motion', '2026-11-20 03:06:00+09', value => 0);
select pg_temp.a1_rec('a1-dev-a', 5, 3, 'motion', '2026-11-20 03:40:00+09', value => 1);
select pg_temp.a1_rec('a1-dev-a', 5, 4, 'motion', '2026-11-20 03:41:00+09', value => 0);
select pg_temp.a1_rec('a1-dev-a', 5, 5, 'motion', '2026-11-20 03:50:00+09', value => null);

-- T8 시험 모드 (04시)와 같은 값의 실제 모드 미끼 (05시)
select pg_temp.a1_rec('a1-dev-a', 8, 1, 'env', '2026-11-20 04:05:00+09', temp => 20, hum => 50, simulated => false, test_mode => true);
select pg_temp.a1_rec('a1-dev-a', 8, 2, 'motion', '2026-11-20 04:10:00+09', value => 1, test_mode => true);
select pg_temp.a1_rec('a1-dev-a', 8, 3, 'event', '2026-11-20 04:15:00+09', value => 0, name => 'sht31_error', test_mode => true);
select pg_temp.a1_rec('a1-dev-a', 8, 4, 'env', '2026-11-20 04:20:00+09', temp => 30, hum => 60, simulated => true, test_mode => true);
select pg_temp.a1_rec('a1-dev-a', 9, 1, 'env', '2026-11-20 05:05:00+09', temp => 20, hum => 50, simulated => false);
select pg_temp.a1_rec('a1-dev-a', 9, 2, 'motion', '2026-11-20 05:10:00+09', value => 1);
select pg_temp.a1_rec('a1-dev-a', 9, 3, 'event', '2026-11-20 05:15:00+09', value => 0, name => 'sht31_error');
select pg_temp.a1_rec('a1-dev-a', 9, 4, 'env', '2026-11-20 05:20:00+09', temp => 30, hum => 60, simulated => true);

-- T9 통계에서 빠지는 온습도 (06시)와 경계값 (07시)
select pg_temp.a1_rec('a1-dev-a', 10, 1, 'env', '2026-11-20 06:01:00+09', temp => 20, hum => 50, simulated => true);
select pg_temp.a1_rec('a1-dev-a', 10, 2, 'env', '2026-11-20 06:02:00+09', temp => 200, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 10, 3, 'env', '2026-11-20 06:03:00+09', temp => -40.1, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 10, 4, 'env', '2026-11-20 06:04:00+09', temp => 20, hum => 150);
select pg_temp.a1_rec('a1-dev-a', 10, 5, 'env', '2026-11-20 06:06:00+09', temp => 20, hum => -1);
select pg_temp.a1_rec('a1-dev-a', 10, 6, 'env', '2026-11-20 06:07:00+09', temp => null, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 10, 7, 'env', '2026-11-20 06:08:00+09', temp => 20, hum => null);
select pg_temp.a1_rec('a1-dev-a', 11, 1, 'env', '2026-11-20 07:01:00+09', temp => -40, hum => 0, simulated => null);
select pg_temp.a1_rec('a1-dev-a', 11, 2, 'env', '2026-11-20 07:02:00+09', temp => 125, hum => 100, simulated => false);

-- T10 집계하지 않는 기록 (10시)
select pg_temp.a1_rec('a1-dev-a', 20, 1, 'event', '2026-11-20 10:05:00+09', value => 0, name => 'sht31_error');
select pg_temp.a1_rec('a1-dev-a', 20, 2, 'event', '2026-11-20 10:12:00+09', value => 0, name => 'temp_high');
select pg_temp.a1_rec('a1-dev-a', 20, 3, 'button', '2026-11-20 10:22:00+09', value => 1);
select pg_temp.a1_rec('a1-dev-a', 20, 4, 'event', '2026-11-20 10:31:00+09', value => 0, name => 'night');

-- T11 기록 칸 (11시 매분, 12시 1분·2분 간격, 13시 20~39분 빔, 15시 감지 없는 움직임 기록)
select pg_temp.a1_rec('a1-dev-a', 21, m + 1, 'env', '2026-11-20 11:00:00+09'::timestamptz + m * interval '1 minute', temp => 20, hum => 50)
from generate_series(0, 59) as m;
select pg_temp.a1_rec('a1-dev-a', 22, row_number() over (order by m), 'env',
  '2026-11-20 12:00:00+09'::timestamptz + m * interval '1 minute', temp => 20, hum => 50)
from generate_series(0, 59) as m
where m % 5 <> 2;
select pg_temp.a1_rec('a1-dev-a', 23, row_number() over (order by m), 'env',
  '2026-11-20 13:00:00+09'::timestamptz + m * interval '1 minute', temp => 20, hum => 50)
from generate_series(0, 59) as m
where m < 20 or m >= 40;
select pg_temp.a1_rec('a1-dev-a', 24, 1, 'motion', '2026-11-20 15:02:00+09', value => 0);
select pg_temp.a1_rec('a1-dev-a', 24, 2, 'motion', '2026-11-20 15:07:00+09', value => null);

-- T12 발생 시각 범위. 받은 시각 R1 = 2026-11-28 12:00 KST
select pg_temp.a1_rec('a1-dev-a', 30, 1, 'env', '2026-11-25 12:00:00+09', temp => 20, hum => 50, received => '2026-11-28 12:00:00+09');
select pg_temp.a1_rec('a1-dev-a', 30, 2, 'env', '2026-11-27 06:00:00+09', temp => 20, hum => 50, received => '2026-11-28 12:00:00+09');
select pg_temp.a1_rec('a1-dev-a', 30, 3, 'env', '2026-11-28 12:05:00+09', temp => 20, hum => 50, received => '2026-11-28 12:00:00+09');
select pg_temp.a1_rec('a1-dev-a', 30, 4, 'env', '2026-11-25 11:59:59.999+09', temp => 20, hum => 50, received => '2026-11-28 12:00:00+09');
select pg_temp.a1_rec('a1-dev-a', 30, 5, 'env', '2026-11-29 12:00:00+09', temp => 20, hum => 50, received => '2026-11-28 12:00:00+09');
select pg_temp.a1_rec('a1-dev-a', 30, 6, 'env', null, temp => 20, hum => 50, received => '2026-11-28 12:00:00+09', t_ms => 9007199254740991);
select pg_temp.a1_rec('a1-dev-a', 30, 7, 'env', null, temp => 20, hum => 50, received => '2026-11-28 12:00:00+09');
select pg_temp.a1_rec('a1-dev-a', 30, 8, 'env', null, temp => 20, hum => 50, received => '2026-11-28 12:00:00+09', t_ms => 0);
select pg_temp.a1_rec('a1-dev-a', 30, 9, 'env', null, temp => 20, hum => 50, received => '2026-11-28 12:00:00+09', t_ms => -9007199254740991);
select pg_temp.a1_rec('a1-dev-a', 31, 1, 'env', '2026-11-26 15:05:00.001+09', temp => 20, hum => 50, received => '2026-11-26 15:00:00+09');
-- 기기 시계가 3분 앞선 기록: 2026-11-23 09:58에 받았고 발생 시각은 10:01이다
select pg_temp.a1_rec('a1-dev-a', 32, 1, 'env', '2026-11-23 10:01:00+09', temp => 20, hum => 50, received => '2026-11-23 09:58:00+09');
-- 오래 묵은 기록: 2026-11-24 10:50에 발생해 71시간 50분 뒤(11-27 10:40)에 받았다
select pg_temp.a1_rec('a1-dev-a', 33, 1, 'env', '2026-11-24 10:50:00+09', temp => 20, hum => 50, received => '2026-11-27 10:40:00+09');

-- T13 늦게 온 기록이 들어갈 칸 (16시)
select pg_temp.a1_rec('a1-dev-a', 40, 1, 'env', '2026-11-20 16:05:00+09', temp => 20, hum => 50);

-- T14 B9 등록 경로로 배정한 기기의 기록 (18시)
select pg_temp.a1_rec('a1-dev-new', 1, 1, 'env', '2026-11-20 18:10:00+09', temp => 20, hum => 50);

-- T15 미배정 기기 (19시), 배정 시작 전 기록 (2026-10-31 23시), 이동 (2026-11-22 13·14시)
select pg_temp.a1_rec('a1-dev-none', 1, 1, 'env', '2026-11-20 19:10:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 70, 1, 'env', '2026-10-31 23:30:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-move', 1, 1, 'env', '2026-11-22 13:30:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-move', 1, 2, 'env', '2026-11-22 14:10:00+09', temp => 20, hum => 50, received => '2026-11-22 14:25:00+09');
-- 이동 시각과 같은 순간의 기록은 반열림 구간 [valid_from, valid_to)에 따라 B에만 들어간다
select pg_temp.a1_rec('a1-dev-move', 1, 3, 'env', '2026-11-22 14:20:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-move', 1, 4, 'env', '2026-11-22 14:30:00+09', temp => 20, hum => 50);

-- T18 배정을 고칠 기기 (2026-11-10 09시, 2026-11-24 09시)
select pg_temp.a1_rec('a1-dev-fix', 1, 1, 'env', '2026-11-10 09:05:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-fix', 1, 2, 'env', '2026-11-24 09:05:00+09', temp => 20, hum => 50);

-- T19 같은 가구의 기기 2대 (17시). 두 기기 모두 시험 모드 기록과 빈 번호가 있다.
-- a1-dev-a 부팅 50은 seq 4가 빠지고 부팅 51은 시험 모드. a1-dev-a2 부팅 1은 시험 모드, 부팅 2는 seq 3이 빠짐
select pg_temp.a1_rec('a1-dev-a', 50, 1, 'motion', '2026-11-20 17:02:00+09', value => 1);
select pg_temp.a1_rec('a1-dev-a', 50, 2, 'env', '2026-11-20 17:03:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 50, 3, 'env', '2026-11-20 17:50:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 50, 5, 'env', '2026-11-20 17:58:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 51, 1, 'env', '2026-11-20 17:20:00+09', temp => 25, hum => 55, test_mode => true);
select pg_temp.a1_rec('a1-dev-a2', 1, 1, 'env', '2026-11-20 17:13:00+09', temp => 25, hum => 55, test_mode => true);
select pg_temp.a1_rec('a1-dev-a2', 2, 1, 'motion', '2026-11-20 17:12:00+09', value => 1);
select pg_temp.a1_rec('a1-dev-a2', 2, 2, 'env', '2026-11-20 17:30:00+09', temp => 30, hum => 60);
select pg_temp.a1_rec('a1-dev-a2', 2, 4, 'env', '2026-11-20 17:41:00+09', temp => 30, hum => 60);

-- T20 유실 칸 (a1-dev-gap)
-- 부팅 1: seq 2(20:02) 뒤에 6(20:17)
select pg_temp.a1_rec('a1-dev-gap', 1, 1, 'env', '2026-11-20 20:00:30+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 1, 2, 'env', '2026-11-20 20:02:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 1, 6, 'env', '2026-11-20 20:17:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 1, 7, 'env', '2026-11-20 20:22:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 1, 8, 'env', '2026-11-20 20:27:00+09', temp => 20, hum => 50);
-- 부팅 2: 앞 기록의 t_ms가 없다. seq 2(부팅 뒤 11분) 뒤에 5(21:30, 부팅 뒤 30분)
select pg_temp.a1_rec('a1-dev-gap', 2, 1, 'env', null, temp => 20, hum => 50, received => '2026-11-20 21:00:00+09', uptime => 600000);
select pg_temp.a1_rec('a1-dev-gap', 2, 2, 'env', null, temp => 20, hum => 50, received => '2026-11-20 21:00:00+09', uptime => 660000);
select pg_temp.a1_rec('a1-dev-gap', 2, 5, 'env', '2026-11-20 21:30:00+09', temp => 20, hum => 50, uptime => 1800000);
select pg_temp.a1_rec('a1-dev-gap', 2, 6, 'env', '2026-11-20 21:40:00+09', temp => 20, hum => 50, uptime => 2400000);
-- 부팅 3: 첫 기록이 seq 5(22:30, 부팅 뒤 20분)
select pg_temp.a1_rec('a1-dev-gap', 3, 5, 'env', '2026-11-20 22:30:00+09', temp => 20, hum => 50, uptime => 1200000);
select pg_temp.a1_rec('a1-dev-gap', 3, 6, 'env', '2026-11-20 22:40:00+09', temp => 20, hum => 50, uptime => 1800000);
-- 부팅 4: seq 1(2026-11-21 12:50) 뒤에 4(13:20). seq 4는 uptime이 없어 부팅 첫 빈 번호로는 구간을 정할 수 없다
select pg_temp.a1_rec('a1-dev-gap', 4, 1, 'env', '2026-11-21 12:50:00+09', temp => 20, hum => 50, uptime => 60000);
select pg_temp.a1_rec('a1-dev-gap', 4, 4, 'env', '2026-11-21 13:20:00+09', temp => 20, hum => 50);
-- 부팅 5: seq 2(14:05) 뒤에 5(14:20). 같은 기기의 부팅 6은 seq 1~4 (14:30~14:45)
select pg_temp.a1_rec('a1-dev-gap', 5, 1, 'env', '2026-11-21 14:00:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 5, 2, 'env', '2026-11-21 14:05:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 5, 5, 'env', '2026-11-21 14:20:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 6, s, 'env', '2026-11-21 14:25:00+09'::timestamptz + s * interval '5 minutes', temp => 20, hum => 50)
from generate_series(1, 4) as s;
-- 부팅 7: seq 1(15:55) 뒤에 3(17:05). 16시에는 기록이 없다
select pg_temp.a1_rec('a1-dev-gap', 7, 1, 'env', '2026-11-21 15:55:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 7, 3, 'env', '2026-11-21 17:05:00+09', temp => 20, hum => 50);
-- 부팅 8: 빈 번호 없이 seq 1(18:40), 2(18:50) 뒤에 3(19:10). 각각 발생 1분 뒤에 받았다.
-- 바로 앞 번호(2)가 아니라 더 앞 번호(1)를 이으면 빈 번호로 잘못 보인다
select pg_temp.a1_rec('a1-dev-gap', 8, 1, 'env', '2026-11-21 18:40:00+09', temp => 20, hum => 50, uptime => 600000);
select pg_temp.a1_rec('a1-dev-gap', 8, 2, 'env', '2026-11-21 18:50:00+09', temp => 20, hum => 50, uptime => 1200000);
select pg_temp.a1_rec('a1-dev-gap', 8, 3, 'env', '2026-11-21 19:10:00+09', temp => 20, hum => 50, uptime => 2400000);
-- 부팅 9~12: 쓸 수 없는 값. 첫 기록 seq 3의 uptime_ms가 2^53 − 1 (20시), 앞 기록이 뒤 기록보다 늦음 (21시, 같은 5분 칸),
-- 첫 기록 seq 2의 uptime_ms가 −1 (22시), 발생 시각이 없는 앞 기록의 uptime_ms가 −(2^53 − 1) (23시)
select pg_temp.a1_rec('a1-dev-gap', 9, 3, 'env', '2026-11-21 20:10:00+09', temp => 20, hum => 50, uptime => 9007199254740991);
select pg_temp.a1_rec('a1-dev-gap', 10, 1, 'env', '2026-11-21 21:24:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 10, 3, 'env', '2026-11-21 21:21:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 11, 2, 'env', '2026-11-21 22:10:00+09', temp => 20, hum => 50, uptime => -1);
select pg_temp.a1_rec('a1-dev-gap', 12, 1, 'env', '2026-11-21 23:05:00+09', temp => 20, hum => 50,
  uptime => -9007199254740991, t_ms => 0);
select pg_temp.a1_rec('a1-dev-gap', 12, 3, 'env', '2026-11-21 23:10:00+09', temp => 20, hum => 50, uptime => 600000);
-- 부팅 13: seq 1(2026-11-19 10:40) 뒤에 3(12:00 발생, 2026-11-22 11:30 받음). 뒤 기록을 범위 끝 + 72시간 뒤에 받았다
select pg_temp.a1_rec('a1-dev-gap', 13, 1, 'env', '2026-11-19 10:40:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 13, 3, 'env', '2026-11-19 12:00:00+09', temp => 20, hum => 50, received => '2026-11-22 11:30:00+09');
-- 부팅 14: seq 1(2026-11-19 14:40) 바로 뒤 2(16:00)와 그 뒤 4(16:10)를 2026-11-22 15:30·15:31에 받았다.
-- 바로 뒤 번호(2)가 아니라 더 뒤 번호(4)를 이으면 14시에 빈 번호로 잘못 보인다
select pg_temp.a1_rec('a1-dev-gap', 14, 1, 'env', '2026-11-19 14:40:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-gap', 14, 2, 'env', '2026-11-19 16:00:00+09', temp => 20, hum => 50, received => '2026-11-22 15:30:00+09');
select pg_temp.a1_rec('a1-dev-gap', 14, 4, 'env', '2026-11-19 16:10:00+09', temp => 20, hum => 50, received => '2026-11-22 15:31:00+09');
-- 부팅 15~17: uptime_ms가 millis() 범위 바로 밖이다 (2026-11-01 0·1시, 배정 시작 직후).
-- 15: 첫 기록 seq 2(00:20)의 uptime_ms가 4294967296. 범위 위쪽을 넓히면 배정 시작(00:00)부터 칸이 켜진다
-- 16: 앞 기록(발생 시각 없음)은 4294367296, 뒤 기록 seq 3(01:20)은 4294967296. 차이는 10분이다
-- 17: 앞 기록(발생 시각 없음)은 −1, 뒤 기록 seq 3(01:50)은 599999. 차이는 10분이다
select pg_temp.a1_rec('a1-dev-gap', 15, 2, 'env', '2026-11-01 00:20:00+09', temp => 20, hum => 50, uptime => 4294967296);
select pg_temp.a1_rec('a1-dev-gap', 16, 1, 'env', null, temp => 20, hum => 50, received => '2026-11-01 01:00:00+09', uptime => 4294367296);
select pg_temp.a1_rec('a1-dev-gap', 16, 3, 'env', '2026-11-01 01:20:00+09', temp => 20, hum => 50, uptime => 4294967296);
select pg_temp.a1_rec('a1-dev-gap', 17, 1, 'env', null, temp => 20, hum => 50, received => '2026-11-01 01:30:00+09', uptime => -1);
select pg_temp.a1_rec('a1-dev-gap', 17, 3, 'env', '2026-11-01 01:50:00+09', temp => 20, hum => 50, uptime => 599999);
-- a1-dev-move2: seq 1(15:05, A) 뒤에 4(15:35, B). 유실 구간이 이동 시각 15:20을 걸친다
select pg_temp.a1_rec('a1-dev-move2', 1, 1, 'env', '2026-11-23 15:05:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-move2', 1, 4, 'env', '2026-11-23 15:35:00+09', temp => 20, hum => 50);
-- a1-dev-move3: seq 1(16:13, A) 뒤에 4(16:24, B). 이동 시각 16:22가 16:20 칸 중간이다
select pg_temp.a1_rec('a1-dev-move3', 1, 1, 'env', '2026-11-23 16:13:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-move3', 1, 4, 'env', '2026-11-23 16:24:00+09', temp => 20, hum => 50);
-- a1-dev-move4: seq 1(18:10, A) 뒤에 3(18:20, B). 유실 구간 [18:10, 18:20]의 끝이 B 구간의 시작과 같다
select pg_temp.a1_rec('a1-dev-move4', 1, 1, 'env', '2026-11-23 18:10:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-move4', 1, 3, 'env', '2026-11-23 18:20:00+09', temp => 20, hum => 50);
-- a1-dev-empty: seq 1(17:28) 뒤에 3(17:36). 유실 구간이 길이 0 구간 [17:32, 17:32)을 지난다.
-- 같은 시간에 A의 다른 기기 기록(17:05)이 있어 A의 17시 행이 생긴다
select pg_temp.a1_rec('a1-dev-empty', 1, 1, 'env', '2026-11-23 17:28:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-empty', 1, 3, 'env', '2026-11-23 17:36:00+09', temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 34, 1, 'env', '2026-11-23 17:05:00+09', temp => 20, hum => 50);

-- T7 수신 함수처럼 60행을 한 문장으로 넣는다 (2026-11-21 10시, 매분)
-- 0·10·…·50분 감지 시작, 5·15·…·55분 감지 끝, 33분 비상, 47분 센서 오류, 51분 버튼, 나머지 45개는 온습도
insert into public.records (device_id, boot_id, seq, type, name, value, temp_c, humidity, simulated, t_ms, test_mode, received_at, data)
select 'a1-dev-a', 7, m + 1,
  case when m % 10 in (0, 5) then 'motion' when m in (33, 47) then 'event' when m = 51 then 'button' else 'env' end,
  case m when 33 then 'emergency' when 47 then 'sht31_error' end,
  case when m % 10 = 0 or m = 51 then 1 when m % 10 = 5 or m in (33, 47) then 0 end,
  case when m % 10 not in (0, 5) and m not in (33, 47, 51) then 21.5 end,
  case when m % 10 not in (0, 5) and m not in (33, 47, 51) then 55 end,
  case when m % 10 not in (0, 5) and m not in (33, 47, 51) then false end,
  (extract(epoch from '2026-11-21 10:00:00+09'::timestamptz + m * interval '1 minute') * 1000)::bigint,
  false, '2026-11-21 11:01:00+09', jsonb_build_object('seq', m + 1)
from generate_series(0, 59) as m
on conflict (device_id, boot_id, seq) do nothing;

reset role;


-- 계산. 세션 시간대를 +05:30으로 바꿔도 KST 정시로 나뉘어야 한다 (T4)
set local timezone to 'Asia/Kolkata';
select lives_ok(
  $$ select private.refresh_hourly_activity('2026-10-31 00:00:00+09', '2026-12-01 00:00:00+09') $$,
  'T12: 극단값(±9007199254740991, 0, null) t_ms가 섞여도 계산이 오류 없이 끝난다'
);
reset timezone;

-- T3
select results_eq(
  $$
    select motion, temp, hum, covered_min, test_n, last_motion_at, alive_slots, lost_slots
    from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 01:00:00+09'
  $$,
  $$ values (0, '{21.0,22.2,23.5}'::numeric(4,1)[], '{40.0,41.3,43.0}'::numeric(4,1)[], 15, 0, null::timestamptz, 84, 0) $$,
  'T3: 같은 시간의 env 3건은 행 1개, 온습도는 [최저, 평균, 최고] 소수 1자리이고 다른 시간의 env는 섞이지 않는다'
);

-- T4
select set_eq(
  $$
    select hour, alive_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour >= '2026-11-20 08:00:00+09' and hour < '2026-11-20 10:00:00+09'
  $$,
  $$ values ('2026-11-20 08:00:00+09'::timestamptz, 2048), ('2026-11-20 09:00:00+09', 1) $$,
  'T4: KST 08:59:59.999와 09:00:00.000은 08시 칸의 마지막 5분 칸과 09시 칸의 첫 5분 칸으로 나뉜다 (세션 시간대 +05:30)'
);
-- 09시 칸의 기록은 범위 시작과 같은 순간(09:00:00.000) 하나뿐이다. 반열림 [시작, 끝)이므로 그 범위로 다시 계산해도 그대로다
select is(
  private.refresh_hourly_activity('2026-11-20 09:00:00+09', '2026-11-20 10:00:00+09'),
  0,
  'T4: 범위 시작과 같은 순간(09:00:00.000)의 기록은 그 범위에 들어간다 (반열림 [시작, 끝))'
);

-- T5
select results_eq(
  $$
    select motion, last_motion_at, covered_min from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 03:00:00+09'
  $$,
  $$ values (2, '2026-11-20 03:40:00+09'::timestamptz, 15) $$,
  'T5: motion은 value 1의 수이고, last_motion_at은 뒤에 온 value 0·null이 아니라 마지막 value 1 시각이다'
);

-- T6: 같은 범위를 시간대를 바꿔 다시 계산하면 바뀌는 행이 없다
select is(
  private.refresh_hourly_activity('2026-10-31 00:00:00+09', '2026-12-01 00:00:00+09'),
  0,
  'T6: 같은 범위를 다시 계산하면 바뀐 행이 0이다 (세션 시간대 UTC)'
);
set local role service_role;
select pg_temp.a1_rec('a1-dev-a', 3, 1, 'env', '2026-11-20 01:10:00.005+09', temp => 29.0, hum => 70);
reset role;
select is(
  private.refresh_hourly_activity('2026-10-31 00:00:00+09', '2026-12-01 00:00:00+09'),
  0,
  'T6: 같은 열쇠를 t_ms와 값만 바꿔 다시 보내도 바뀐 행이 0이다'
);

-- T7
select results_eq(
  $$
    select motion, last_motion_at, temp, hum, covered_min, test_n, alive_slots, lost_slots
    from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-21 10:00:00+09'
  $$,
  $$ values (6, '2026-11-21 10:50:00+09'::timestamptz, '{21.5,21.5,21.5}'::numeric(4,1)[],
             '{55.0,55.0,55.0}'::numeric(4,1)[], 60, 0, 4095, 0) $$,
  'T7: 여러 종류 60행을 한 문장으로 넣으면 손으로 계산한 집계와 같다'
);
select is(
  (select count(*) from public.alerts where device_id = 'a1-dev-a' and boot_id = 7),
  1::bigint,
  'T7: 같은 문장의 비상 기록으로 B3 알림이 1개 생긴다'
);

-- T8
select results_eq(
  $$
    select motion, temp, hum, covered_min, alive_slots, test_n, last_motion_at from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 04:00:00+09'
  $$,
  $$ values (0, null::numeric(4,1)[], null::numeric(4,1)[], 0, 0, 4, null::timestamptz) $$,
  'T8: 시험 모드 기록(흉내 온도 포함)은 test_n만 센다'
);
select results_eq(
  $$
    select motion, temp, hum, covered_min, alive_slots, test_n, last_motion_at from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 05:00:00+09'
  $$,
  $$ values (1, '{20.0,20.0,20.0}'::numeric(4,1)[], '{50.0,50.0,50.0}'::numeric(4,1)[], 20, 30, 0,
             '2026-11-20 05:10:00+09'::timestamptz) $$,
  'T8 미끼: 같은 값의 실제 모드 기록은 통계와 기록 칸을 바꾸고, 흉내 온도는 기록 칸만 켠다'
);

-- T9
select results_eq(
  $$
    select temp, hum, covered_min, alive_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 06:00:00+09'
  $$,
  $$ values (null::numeric(4,1)[], null::numeric(4,1)[], 10, 3) $$,
  'T9: 흉내 온도, 범위 밖 값, 빈 값의 env는 기록 칸만 켜고 통계에 넣지 않는다'
);
select results_eq(
  $$
    select temp, hum from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 07:00:00+09'
  $$,
  $$ values ('{-40.0,42.5,125.0}'::numeric(4,1)[], '{0.0,50.0,100.0}'::numeric(4,1)[]) $$,
  'T9: 경계값(−40·125℃, 0·100%)과 simulated가 null인 env는 통계에 들어간다'
);

-- T10
select results_eq(
  $$
    select motion, temp, covered_min, alive_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 10:00:00+09'
  $$,
  $$ values (0, null::numeric(4,1)[], 5, 2) $$,
  'T10: sht31_error는 기록 칸만 켜고 temp_high·button·night는 집계하지 않는다'
);

-- T11
select set_eq(
  $$
    select hour, covered_min, alive_slots, motion from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour in ('2026-11-20 11:00:00+09', '2026-11-20 12:00:00+09', '2026-11-20 13:00:00+09', '2026-11-20 15:00:00+09')
  $$,
  $$ values
    ('2026-11-20 11:00:00+09'::timestamptz, 60, 4095, 0),
    ('2026-11-20 12:00:00+09', 60, 4095, 0),
    ('2026-11-20 13:00:00+09', 40, 3855, 0),
    ('2026-11-20 15:00:00+09', 10, 3, 0) $$,
  'T11: 매분·1분/2분 혼합은 60분, 20분 빈 시간은 40분, value 0·null인 motion만 있는 칸도 켜진다'
);

-- T12
select set_eq(
  $$
    select hour from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour >= '2026-11-25 00:00:00+09' and hour < '2026-11-30 00:00:00+09'
  $$,
  array['2026-11-25 12:00:00+09', '2026-11-27 06:00:00+09', '2026-11-28 12:00:00+09']::timestamptz[],
  'T12: 받은 시각 −3일·−30시간·+5분 기록만 칸을 만들고, −3일−1ms·+5분+1ms·+1일 기록은 칸을 만들지 않는다'
);
select is(
  private.refresh_hourly_activity('2026-11-23 10:00:00+09', '2026-11-23 11:00:00+09'),
  0,
  'T12: 구간 시작보다 2분 먼저 받았고 발생 시각은 구간 안인 기록도 고른다 (받은 시각 하한은 구간 시작 − 5분)'
);
select is(
  private.refresh_hourly_activity('2026-11-24 10:00:00+09', '2026-11-24 11:00:00+09'),
  0,
  'T12: 구간 끝 + 71시간 40분에 받았고 발생 시각은 구간 안인 기록도 고른다 (받은 시각 상한은 구간 끝 + 72시간)'
);

-- T13: 늦게 온 기록 (16:35 발생, 19:00 도착)
set local role service_role;
select pg_temp.a1_rec('a1-dev-a', 40, 2, 'env', '2026-11-20 16:35:00+09', temp => 25, hum => 55, received => '2026-11-20 19:00:00+09');
reset role;
select is(
  private.refresh_hourly_activity('2026-10-31 00:00:00+09', '2026-12-01 00:00:00+09'),
  1,
  'T13: 늦게 온 기록을 넣고 다시 계산하면 그 칸 하나만 바뀐다'
);
select results_eq(
  $$
    select temp, hum, covered_min, alive_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 16:00:00+09'
  $$,
  $$ values ('{20.0,22.5,25.0}'::numeric(4,1)[], '{50.0,52.5,55.0}'::numeric(4,1)[], 10, 130) $$,
  'T13: 늦게 온 기록은 원래 시간 칸에 들어간다'
);
-- 정시가 아닌 범위(03:30~16:30)는 바깥 정시(03:00~17:00)로 넓혀 계산한다. 경계 칸(03시: 03:05 감지, 16시: 16:35 기록)을
-- 일부 기록만으로 덮어쓰지 않는다
select is(
  private.refresh_hourly_activity('2026-11-20 03:30:00+09', '2026-11-20 16:30:00+09'),
  0,
  'T13: 정시가 아닌 범위를 넣어도 바깥 정시로 넓혀 계산하므로 경계 시간 칸이 바뀌지 않는다'
);

-- T14 B9 등록 경로로 배정한 기기의 기록
select is(
  (select alive_slots from public.hourly_activity
   where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 18:00:00+09'),
  4,
  'T14: update로 배정한 뒤 발생한 기록은 그 가구에 집계된다'
);

-- T15
select is_empty(
  $$
    select 1 from public.hourly_activity
    where household_id in ('10000000-0000-0000-0000-000000000a1a', '10000000-0000-0000-0000-000000000a1b')
      and hour in ('2026-11-20 19:00:00+09', '2026-10-31 23:00:00+09')
  $$,
  'T15: 미배정 기기의 기록과 배정 시작 전 기록은 행을 만들지 않는다'
);
select set_eq(
  $$
    select household_id, hour, alive_slots from public.hourly_activity
    where hour in ('2026-11-22 13:00:00+09', '2026-11-22 14:00:00+09')
      and household_id in ('10000000-0000-0000-0000-000000000a1a', '10000000-0000-0000-0000-000000000a1b')
  $$,
  $$ values
    ('10000000-0000-0000-0000-000000000a1a'::uuid, '2026-11-22 13:00:00+09'::timestamptz, 64),
    ('10000000-0000-0000-0000-000000000a1a', '2026-11-22 14:00:00+09', 4),
    ('10000000-0000-0000-0000-000000000a1b', '2026-11-22 14:00:00+09', 80) $$,
  'T15: 14:20 이동에서 14:10 발생·이동 뒤 도착 기록은 A로, 14:20·14:30 발생 기록은 B로 간다 (발생 시각, 반열림 구간)'
);

-- T19
select results_eq(
  $$
    select motion, last_motion_at, test_n, temp, hum, alive_slots, lost_slots, covered_min
    from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 17:00:00+09'
  $$,
  $$ values (2, '2026-11-20 17:12:00+09'::timestamptz, 2, '{20.0,24.0,30.0}'::numeric(4,1)[],
             '{50.0,54.0,60.0}'::numeric(4,1)[], 3397, 3520, 10) $$,
  'T19: 같은 가구의 기기 2대는 motion·test_n을 더하고 기록 칸과 유실 칸은 합집합이다'
);

-- T20
select results_eq(
  $$
    select alive_slots, lost_slots, covered_min from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 20:00:00+09'
  $$,
  $$ values (57, 15, 10) $$,
  'T20: seq 2(20:02) 뒤에 6(20:17)이 오면 20:00~20:20 칸(비트 0~3)이 유실 칸이 되고 covered_min에서 빠진다'
);
select results_eq(
  $$
    select alive_slots, lost_slots, covered_min from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 21:00:00+09'
  $$,
  $$ values (320, 124, 5) $$,
  'T20: 앞 기록의 t_ms가 없으면 uptime_ms 차이(19분)로 유실 구간을 정한다'
);
select results_eq(
  $$
    select alive_slots, lost_slots, covered_min from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 22:00:00+09'
  $$,
  $$ values (320, 124, 5) $$,
  'T20: 부팅 첫 기록의 seq가 5이면 [발생 시각 − uptime_ms, 발생 시각]이 유실 구간이다'
);
select results_eq(
  $$
    select hour, lost_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour in ('2026-11-21 12:00:00+09', '2026-11-21 13:00:00+09')
    order by hour
  $$,
  $$ values ('2026-11-21 12:00:00+09'::timestamptz, 3072), ('2026-11-21 13:00:00+09', 31) $$,
  'T20: seq 1(12:50) 뒤에 4(13:20)이 오면 두 시간 칸에 걸쳐 유실 칸이 켜진다'
);
select is(
  private.refresh_hourly_activity('2026-11-21 13:00:00+09', '2026-11-21 14:00:00+09'),
  0,
  'T20: 앞 번호를 계산 범위보다 먼저 받았어도 기본 키로 찾으므로 같은 값이 나온다 (N의 uptime_ms가 없음)'
);
select is(
  private.refresh_hourly_activity('2026-11-21 19:00:00+09', '2026-11-21 20:00:00+09'),
  0,
  'T20: 빈 번호 없이 이어진 앞 기록들을 범위보다 먼저 받았어도 바로 앞 번호를 이어 유실로 보지 않는다'
);
select set_eq(
  $$
    select hour, lost_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour >= '2026-11-21 20:00:00+09' and hour < '2026-11-22 00:00:00+09'
  $$,
  $$ values ('2026-11-21 20:00:00+09'::timestamptz, 0), ('2026-11-21 21:00:00+09', 0), ('2026-11-21 22:00:00+09', 0),
            ('2026-11-21 23:00:00+09', 0) $$,
  'T20: uptime_ms가 범위 밖(2^53 − 1, −1, −(2^53 − 1))이거나 앞 기록이 뒤 기록보다 늦으면 유실 칸을 켜지 않는다'
);
select results_eq(
  $$
    select hour, alive_slots, lost_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour in ('2026-11-01 00:00:00+09', '2026-11-01 01:00:00+09')
    order by hour
  $$,
  $$ values ('2026-11-01 00:00:00+09'::timestamptz, 16, 0), ('2026-11-01 01:00:00+09', 1040, 0) $$,
  'T20: uptime_ms가 millis() 범위 바로 밖(4294967296, −1)이면 차이가 작아도 유실 구간을 정하지 않는다'
);
select set_eq(
  $$
    select household_id, lost_slots from public.hourly_activity
    where hour = '2026-11-23 15:00:00+09'
      and household_id in ('10000000-0000-0000-0000-000000000a1a', '10000000-0000-0000-0000-000000000a1b')
  $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, 14), ('10000000-0000-0000-0000-000000000a1b', 240) $$,
  'T20: 유실 구간이 이동 시각을 걸치면 구간을 배정 구간마다 나눠 붙인다 (A 15:05~15:20, B 15:20~15:40)'
);
select set_eq(
  $$
    select household_id, alive_slots, lost_slots, covered_min from public.hourly_activity
    where hour = '2026-11-23 16:00:00+09'
      and household_id in ('10000000-0000-0000-0000-000000000a1a', '10000000-0000-0000-0000-000000000a1b')
  $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, 4, 28, 0), ('10000000-0000-0000-0000-000000000a1b', 16, 16, 0) $$,
  'T20: 이동 시각(16:22)이 5분 칸 중간이면 그 칸(16:20)은 유실 구간과 겹치는 두 가구 모두 유실 칸이다'
);
select set_eq(
  $$
    select household_id, alive_slots, lost_slots from public.hourly_activity
    where hour = '2026-11-23 17:00:00+09'
      and household_id in ('10000000-0000-0000-0000-000000000a1a', '10000000-0000-0000-0000-000000000a1b')
  $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, 2, 0), ('10000000-0000-0000-0000-000000000a1b', 128, 192) $$,
  'T20: 길이 0 배정 구간 [17:32, 17:32)의 가구에는 유실 칸을 붙이지 않는다 (B 17:30~17:40만)'
);
select set_eq(
  $$
    select household_id, alive_slots, lost_slots from public.hourly_activity
    where hour = '2026-11-23 18:00:00+09'
      and household_id in ('10000000-0000-0000-0000-000000000a1a', '10000000-0000-0000-0000-000000000a1b')
  $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, 4, 12), ('10000000-0000-0000-0000-000000000a1b', 16, 16) $$,
  'T20: 유실 구간 [18:10, 18:20]의 끝이 이동 시각과 같으면 그 순간이 든 칸(18:20)은 새 가구에서도 유실 칸이다'
);
select is(
  private.refresh_hourly_activity('2026-11-19 10:00:00+09', '2026-11-19 11:00:00+09'),
  0,
  'T20: 뒤 번호를 계산 범위 끝 + 72시간 뒤에 받았어도 기본 키로 찾으므로 같은 값이 나온다'
);
select is(
  private.refresh_hourly_activity('2026-11-19 14:00:00+09', '2026-11-19 15:00:00+09'),
  0,
  'T20: 범위 끝 + 72시간 뒤에 받은 뒤 번호가 여럿이면 바로 뒤 번호를 이어 유실로 보지 않는다'
);
select is(
  (select lost_slots from public.hourly_activity
   where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-21 14:00:00+09'),
  30,
  'T20: 다른 부팅의 번호는 이어 보지 않는다 (부팅 5의 빈 번호 3·4가 부팅 6에 가려지지 않는다)'
);
select set_eq(
  $$
    select hour, lost_slots from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour >= '2026-11-21 15:00:00+09' and hour < '2026-11-21 18:00:00+09'
  $$,
  $$ values ('2026-11-21 15:00:00+09'::timestamptz, 2048), ('2026-11-21 17:00:00+09', 3) $$,
  'T20: 유실 구간 안이라도 기록 행이 없는 시간(16시)은 행을 만들지 않는다'
);

-- T18: 배정을 고치면 계산 범위 안의 행만 지운다
update public.device_assignments set valid_from = '2026-11-25 00:00:00+09' where device_id = 'a1-dev-fix';
select is(
  private.refresh_hourly_activity('2026-11-20 00:00:00+09', '2026-12-01 00:00:00+09'),
  1,
  'T18: 배정 시작을 늦추면 범위 안에서 더는 그 가구 몫이 아닌 행 하나가 지워진다'
);
select set_eq(
  $$
    select hour from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour in ('2026-11-10 09:00:00+09', '2026-11-24 09:00:00+09')
  $$,
  array['2026-11-10 09:00:00+09']::timestamptz[],
  'T18: 계산 범위 밖(2026-11-10)의 행은 그대로 남는다'
);


-- T14 배정 이력 규칙 (기록 없이 이력만 확인)
insert into public.devices (device_id, token_hash, household_id)
values ('a1-dev-hist', 'test-hash', '10000000-0000-0000-0000-000000000a1a');
select results_eq(
  $$ select household_id from public.device_assignments where device_id = 'a1-dev-hist' and valid_to is null $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid) $$,
  'T14: 가구를 넣어 기기를 만들면 열린 구간이 1개 생긴다'
);
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-hist';
select bag_eq(
  $$ select household_id, valid_to is null from public.device_assignments where device_id = 'a1-dev-hist' $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, false), ('10000000-0000-0000-0000-000000000a1b', true) $$,
  'T14: A → B로 바꾸면 앞 구간이 닫히고 새 구간이 열린다'
);
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-hist';
update public.devices set household_id = null where device_id = 'a1-dev-hist';
select bag_eq(
  $$ select household_id, valid_to is null from public.device_assignments where device_id = 'a1-dev-hist' $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, false), ('10000000-0000-0000-0000-000000000a1b', false) $$,
  'T14: 같은 값으로 갱신하면 그대로이고, null로 바꾸면 열린 구간이 없다'
);
update public.device_assignments set valid_from = '2026-11-01 00:00:00+09', valid_to = '2026-11-10 00:00:00+09'
where device_id = 'a1-dev-hist' and household_id = '10000000-0000-0000-0000-000000000a1a';
update public.device_assignments set valid_from = '2026-11-10 00:00:00+09', valid_to = '2026-11-15 00:00:00+09'
where device_id = 'a1-dev-hist' and household_id = '10000000-0000-0000-0000-000000000a1b';
select throws_ok(
  $$
    insert into public.device_assignments (device_id, household_id, valid_from, valid_to)
    values ('a1-dev-hist', '10000000-0000-0000-0000-000000000a1a', '2026-11-05 00:00:00+09', '2026-11-06 00:00:00+09')
  $$,
  '23P01', null,
  'T14: 닫힌 구간끼리 겹쳐도 23P01이다 (열린 구간 고유 색인으로는 막지 못한다)'
);
update public.devices set household_id = '10000000-0000-0000-0000-000000000a1a' where device_id = 'a1-dev-hist';
select throws_ok(
  $$
    insert into public.device_assignments (device_id, household_id, valid_from)
    values ('a1-dev-hist', '10000000-0000-0000-0000-000000000a1b', '2026-11-20 00:00:00+09')
  $$,
  '23P01', null,
  'T14: 열린 구간을 하나 더 넣으면 23P01이다'
);
update public.device_assignments set valid_from = '2099-01-01 00:00:00+09'
where device_id = 'a1-dev-hist' and valid_to is null;
select lives_ok(
  $$ update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-hist' $$,
  'T14: 열린 구간의 시작이 now()보다 늦어도 기기를 옮길 때 23514가 나지 않는다'
);
select bag_eq(
  $$ select household_id, valid_to from public.device_assignments where device_id = 'a1-dev-hist' and valid_from = '2099-01-01 00:00:00+09' $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, '2099-01-01 00:00:00+09'::timestamptz),
            ('10000000-0000-0000-0000-000000000a1b', null) $$,
  'T14: 앞 구간은 [valid_from, valid_from)으로 닫히고 새 구간은 그 시각에 열린다'
);

-- T17 service_role 쓰기 경로
insert into public.devices (device_id, token_hash, household_id)
values ('a1-dev-svc', 'test-hash', '10000000-0000-0000-0000-000000000a1a');
set local role service_role;
select lives_ok(
  $$ update public.devices set household_id = '10000000-0000-0000-0000-000000000a1b' where device_id = 'a1-dev-svc' $$,
  'T17: service_role이 기기의 가구를 바꿀 수 있다'
);
select throws_ok(
  $$ select private.refresh_hourly_activity() $$,
  '42501', null,
  'T17: service_role은 계산 함수를 실행하지 못한다'
);
reset role;
select bag_eq(
  $$ select household_id, valid_to is null from public.device_assignments where device_id = 'a1-dev-svc' $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, false), ('10000000-0000-0000-0000-000000000a1b', true) $$,
  'T17: service_role로 바꿔도 배정 구간이 닫히고 열린다'
);

-- 동시 갱신: 먼저 시작한 트랜잭션(now()가 이름)이 잠금을 기다리는 동안 다른 트랜잭션이 더 늦은 시각으로 구간을 닫고 커밋한 경우
update public.devices set household_id = null where device_id = 'a1-dev-svc';
update public.device_assignments set valid_to = '2099-06-01 00:00:00+09'
where device_id = 'a1-dev-svc' and household_id = '10000000-0000-0000-0000-000000000a1b';
select lives_ok(
  $$ update public.devices set household_id = '10000000-0000-0000-0000-000000000a1a' where device_id = 'a1-dev-svc' $$,
  'T14: 이력에 now()보다 늦게 닫힌 구간이 있어도 새 구간을 열 때 23P01이 나지 않는다'
);
select results_eq(
  $$ select valid_from from public.device_assignments where device_id = 'a1-dev-svc' and valid_to is null $$,
  $$ values ('2099-06-01 00:00:00+09'::timestamptz) $$,
  'T14: 새 구간은 그 기기 이력의 가장 늦은 끝에서 열린다'
);

select is_empty(
  $$
    select d.device_id from public.devices d
    where d.household_id is not null
      and (select count(*) from public.device_assignments a
           where a.device_id = d.device_id and a.valid_to is null and a.household_id = d.household_id) <> 1
  $$,
  'T14: 가구가 있는 모든 기기는 같은 가구의 열린 구간이 정확히 1개다'
);
select throws_ok(
  $$ delete from public.devices where device_id = 'a1-dev-hist' $$,
  '23503', null,
  'T14: 배정 이력이 남은 기기 행은 지울 수 없다 (이력은 B12 보관 일정으로만 지운다)'
);


-- T16·T17 앱 사용자 (authenticated)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-000000000a1a", "role": "authenticated"}';

select set_eq(
  $$
    select household_id, hour from public.hourly_activity
    where hour >= '2026-11-22 00:00:00+09' and hour < '2026-11-23 00:00:00+09'
  $$,
  $$ values ('10000000-0000-0000-0000-000000000a1a'::uuid, '2026-11-22 13:00:00+09'::timestamptz),
            ('10000000-0000-0000-0000-000000000a1a', '2026-11-22 14:00:00+09') $$,
  'T16: 보호자 A는 이동 전 자기 기간의 행을 보고, 이동 뒤 B의 행은 보지 못한다'
);
select results_eq(
  $$ select valid_from, valid_to from public.device_assignments where valid_to = '2026-11-22 14:20:00+09' $$,
  $$ values ('2026-11-01 00:00:00+09'::timestamptz, '2026-11-22 14:20:00+09'::timestamptz) $$,
  'T16: 보호자 A는 자기 가구의 배정 구간(시작·끝)을 읽는다'
);
select throws_ok(
  $$ select device_id from public.device_assignments $$,
  '42501', null,
  'T16: 보호자 A는 device_assignments의 device_id를 읽지 못한다 (열 권한)'
);
select throws_ok(
  $$ select private.refresh_hourly_activity() $$,
  '42501', null,
  'T17: authenticated는 계산 함수를 실행하지 못한다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-000000000a1b", "role": "authenticated"}';

select set_eq(
  $$ select household_id, hour from public.hourly_activity $$,
  $$ values ('10000000-0000-0000-0000-000000000a1b'::uuid, '2026-11-22 14:00:00+09'::timestamptz),
            ('10000000-0000-0000-0000-000000000a1b', '2026-11-23 15:00:00+09'),
            ('10000000-0000-0000-0000-000000000a1b', '2026-11-23 16:00:00+09'),
            ('10000000-0000-0000-0000-000000000a1b', '2026-11-23 17:00:00+09'),
            ('10000000-0000-0000-0000-000000000a1b', '2026-11-23 18:00:00+09') $$,
  'T16: 보호자 B는 이동 뒤 B의 행만 보고 이동 전 기록으로 만든 A의 행은 보지 못한다'
);
select is_empty(
  $$ select 1 from public.device_assignments where household_id = '10000000-0000-0000-0000-000000000a1a' $$,
  'T16: 보호자 B는 가구 A의 배정 구간을 보지 못한다'
);

reset role;


-- T21 인자 없는 호출은 지금 기준 구간 [지금 − 74시간의 정시, 지금의 정시 + 2시간)만 계산한다.
-- 칸을 확인하는 두 기록(지금 시간 칸, 구간의 첫 칸)은 정시 기준으로 두어 밀리초 반올림으로 칸이 바뀌지 않게 한다.
-- seq는 빈틈없이 쓴다
set local role service_role;
select pg_temp.a1_rec('a1-dev-a', 60, 1, 'env', date_trunc('hour', now(), 'Asia/Seoul'), temp => 20, hum => 50);
select pg_temp.a1_rec('a1-dev-a', 60, 2, 'env', now() - interval '3 days 3 hours', temp => 20, hum => 50,
  received => now() - interval '3 hours 1 minute');
select pg_temp.a1_rec('a1-dev-a', 60, 3, 'env', date_trunc('hour', now() - interval '74 hours', 'Asia/Seoul') + interval '1 minute',
  temp => 20, hum => 50);
reset role;
create temp table a1_before as
select hour from public.hourly_activity
where household_id = '10000000-0000-0000-0000-000000000a1a' and hour < '2026-12-01 00:00:00+09';
-- 기본 구간 밖의 행(T3, motion 0) 하나를 원본과 다른 값으로 낡게 만든다. 다시 계산하면 0으로 돌아가므로
-- 구간 밖을 건드렸는지 드러난다
update public.hourly_activity set motion = 99
where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 01:00:00+09';
-- 기본 구간 끝 바로 앞 칸(지금의 정시 + 1시간)과 끝 칸(지금의 정시 + 2시간)에 근거 기록 없는 행을 넣는다.
-- 앞 칸은 구간 안이므로 지워져야 하고, 끝 칸은 구간 밖이므로 남아야 한다
insert into public.hourly_activity (household_id, hour, motion, covered_min, test_n, alive_slots, lost_slots)
values ('10000000-0000-0000-0000-000000000a1a', date_trunc('hour', now(), 'Asia/Seoul') + interval '1 hour', 0, 0, 0, 0, 0),
       ('10000000-0000-0000-0000-000000000a1a', date_trunc('hour', now(), 'Asia/Seoul') + interval '2 hours', 0, 0, 0, 0, 0);
-- 지금 시간 칸에 가구 B의 근거 없는 행을 넣는다. 같은 칸에 A의 결과 행이 생겨도 B의 행은 지워져야 한다
insert into public.hourly_activity (household_id, hour, motion, covered_min, test_n, alive_slots, lost_slots)
values ('10000000-0000-0000-0000-000000000a1b', date_trunc('hour', now(), 'Asia/Seoul'), 0, 0, 0, 0, 0);
select lives_ok($$ select private.refresh_hourly_activity() $$, 'T21: 인자 없이 부르면 오류 없이 끝난다');

select ok(
  exists (
    select 1 from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour = date_trunc('hour', now(), 'Asia/Seoul')
  ),
  'T21: 인자 없이 부르면 진행 중인 지금 시간 칸을 집계한다'
);
select ok(
  exists (
    select 1 from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour = date_trunc('hour', now() - interval '74 hours', 'Asia/Seoul')
  ),
  'T21: 기본 구간의 첫 시간 칸(지금 − 74시간의 정시)을 집계한다'
);
select is_empty(
  $$
    select 1 from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour = date_trunc('hour', now() - interval '3 days 3 hours', 'Asia/Seoul')
  $$,
  'T21: 기본 구간 시작(지금 − 74시간의 정시)보다 이른 시간 칸은 계산하지 않는다'
);
select is_empty(
  $$
    select 1 from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour = date_trunc('hour', now(), 'Asia/Seoul') + interval '1 hour'
  $$,
  'T21: 기본 구간 끝(지금의 정시 + 2시간) 앞의 근거 없는 행은 지운다'
);
select ok(
  exists (
    select 1 from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a'
      and hour = date_trunc('hour', now(), 'Asia/Seoul') + interval '2 hours'
  ),
  'T21: 기본 구간 끝(지금의 정시 + 2시간)부터의 행은 건드리지 않는다'
);
select is_empty(
  $$
    select 1 from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1b'
      and hour = date_trunc('hour', now(), 'Asia/Seoul')
  $$,
  'T21: 같은 시간 칸에 다른 가구의 결과 행이 있어도 근거 없는 행은 지운다 (가구마다 비교)'
);
select set_eq(
  $$
    select hour from public.hourly_activity
    where household_id = '10000000-0000-0000-0000-000000000a1a' and hour < '2026-12-01 00:00:00+09'
  $$,
  $$ select hour from a1_before $$,
  'T21: 기본 구간 밖(2026-11)의 행은 지워지지도 새로 생기지도 않는다'
);
select is(
  (select motion from public.hourly_activity
   where household_id = '10000000-0000-0000-0000-000000000a1a' and hour = '2026-11-20 01:00:00+09'),
  99,
  'T21: 기본 구간 밖의 행은 다시 계산하지 않는다 (낡게 고친 값이 그대로다)'
);

select * from finish();
rollback;
