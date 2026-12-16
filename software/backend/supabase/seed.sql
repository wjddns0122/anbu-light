-- 로컬 개발 전용 시험 기기. `supabase start`·`supabase db reset` 때 들어간다.
-- 토큰은 hardware/share_ai/README.md의 로컬 시험용 값(local-test-token)이며, 표에는 해시만 넣는다.
-- device_id는 send_sample.py가 보내는 sample-000.
insert into public.devices (device_id, token_hash)
values ('sample-000', encode(sha256('local-test-token'::bytea), 'hex'))
on conflict (device_id) do nothing;

-- 로컬 화면 확인용 지어낸 자료 (2026.12.17 결정 4번). 앱·대시보드가 I3 3~5절의 모양을 로컬에서 맞춰 볼 수 있게 한다.
-- 공개 저장소다. 이름·연락처·이메일·기기는 모두 지어낸 값이고, 실제 수집 기록이나 기기 토큰은 넣지 않는다.
-- 시각은 seed를 넣는 순간(now()) 기준이다. 예약 작업(B4·B5·A1)이 1분마다 다시 계산하므로 시간이 지나면 상태가 바뀐다
-- (예: 공릉동 D의 확인 중은 10분 뒤 끊김이 된다). 처음 모양이 필요하면 `supabase db reset`을 다시 한다.
--
-- 가구 (모두 담당 기관 "노원 시험 기관")
--   상계동 A  정상. 지난 24시간 움직임·온습도, 닫힌 알림 둘 (고온 자동 종료, 보호자가 닫은 무응답)
--   중계동 B  열린 비상 (기관 단계)
--   하계동 C  2시간째 끊김. 확인 중에 끊겨 offline 알림에 check_started_at이 있다
--   공릉동 D  시험 모드 기기, 확인 중 (물어본 횟수 2)
--   월계동 E  기기 없음, 담당자 없음
-- 사람 (로그인은 로컬 Mailpit http://127.0.0.1:54324 로 받은 이메일 코드)
--   보호자1 guardian1@example.com: 상계동 A·중계동 B / 보호자2 guardian2@example.com: 하계동 C·공릉동 D·월계동 E
--   담당자1 staff1@example.com: 상계동 A~공릉동 D

insert into auth.users (id, email, aud, role) values
  ('de000000-0000-0000-0000-0000000000a1', 'guardian1@example.com', 'authenticated', 'authenticated'),
  ('de000000-0000-0000-0000-0000000000a2', 'guardian2@example.com', 'authenticated', 'authenticated'),
  ('de000000-0000-0000-0000-0000000000c1', 'staff1@example.com', 'authenticated', 'authenticated')
on conflict (id) do nothing;

-- auth.users 트리거가 보호자 행을 만든다. 역할과 이름만 맞춘다.
insert into public.members (id, role, display_name) values
  ('de000000-0000-0000-0000-0000000000a1', 'guardian', '보호자1'),
  ('de000000-0000-0000-0000-0000000000a2', 'guardian', '보호자2'),
  ('de000000-0000-0000-0000-0000000000c1', 'staff', '담당자1')
on conflict (id) do update set role = excluded.role, display_name = excluded.display_name;

-- 지어낸 번호 (010-0000-000x 꼴)
insert into public.member_phones (member_id, phone) values
  ('de000000-0000-0000-0000-0000000000a1', '01000000001'),
  ('de000000-0000-0000-0000-0000000000a2', '01000000002')
on conflict (member_id) do nothing;

insert into public.households (id, alias, agency_name) values
  ('de000000-0000-0000-0000-00000000000a', '상계동 A', '노원 시험 기관'),
  ('de000000-0000-0000-0000-00000000000b', '중계동 B', '노원 시험 기관'),
  ('de000000-0000-0000-0000-00000000000c', '하계동 C', '노원 시험 기관'),
  ('de000000-0000-0000-0000-00000000000d', '공릉동 D', '노원 시험 기관'),
  ('de000000-0000-0000-0000-00000000000e', '월계동 E', '노원 시험 기관')
on conflict (id) do nothing;

insert into public.household_members (member_id, household_id) values
  ('de000000-0000-0000-0000-0000000000a1', 'de000000-0000-0000-0000-00000000000a'),
  ('de000000-0000-0000-0000-0000000000a1', 'de000000-0000-0000-0000-00000000000b'),
  ('de000000-0000-0000-0000-0000000000a2', 'de000000-0000-0000-0000-00000000000c'),
  ('de000000-0000-0000-0000-0000000000a2', 'de000000-0000-0000-0000-00000000000d'),
  ('de000000-0000-0000-0000-0000000000a2', 'de000000-0000-0000-0000-00000000000e'),
  ('de000000-0000-0000-0000-0000000000c1', 'de000000-0000-0000-0000-00000000000a'),
  ('de000000-0000-0000-0000-0000000000c1', 'de000000-0000-0000-0000-00000000000b'),
  ('de000000-0000-0000-0000-0000000000c1', 'de000000-0000-0000-0000-00000000000c'),
  ('de000000-0000-0000-0000-0000000000c1', 'de000000-0000-0000-0000-00000000000d')
on conflict do nothing;

-- 화면 확인용 기기. 토큰 해시는 쓸 수 없는 값이다 (이 기기로는 수신 함수를 부를 수 없다).
insert into public.devices (device_id, token_hash, household_id) values
  ('demo-a', 'seed-no-token', 'de000000-0000-0000-0000-00000000000a'),
  ('demo-b', 'seed-no-token', 'de000000-0000-0000-0000-00000000000b'),
  ('demo-c', 'seed-no-token', 'de000000-0000-0000-0000-00000000000c'),
  ('demo-d', 'seed-no-token', 'de000000-0000-0000-0000-00000000000d')
on conflict (device_id) do nothing;

-- 배정은 트리거가 now()에 연다. 3일 전에 설치한 것으로 옮긴다.
update public.device_assignments set valid_from = now() - interval '3 days'
where device_id like 'demo-%' and valid_to is null;

-- 기록. 발생 시각은 now() − at, 받은 시각은 그보다 10초 뒤다.
create function pg_temp.seed_rec(
  device text, seq bigint, type text, at interval, name text default null, value integer default null,
  temp real default null, hum real default null, test_mode boolean default false
)
returns void
language sql
as $$
  insert into public.records (device_id, boot_id, seq, type, name, value, temp_c, humidity, simulated, t_ms,
    test_mode, fw, received_at, data)
  values (device, 1, seq, type, name, value, temp, hum, case when type = 'env' then false end,
    (extract(epoch from now() - at) * 1000)::bigint, test_mode, '0.3.0', now() - at + interval '10 seconds',
    jsonb_build_object('seq', seq, 'type', type, 'name', name, 'value', value))
  on conflict (device_id, boot_id, seq) do nothing
$$;

-- 상계동 A: 24시간 동안 10분마다 온습도, 낮(7~22시 KST)에는 20분마다 움직임. 6시간 전 고온 → 5시간 전 정상 복귀.
select pg_temp.seed_rec('demo-a', 1000 + m, 'env', m * interval '10 minutes',
  temp => (22 + 2 * sin(m / 20.0))::real, hum => (45 + 5 * cos(m / 15.0))::real)
from generate_series(0, 144) m;
select pg_temp.seed_rec('demo-a', 2000 + m * 2, 'motion', m * interval '20 minutes' + interval '3 minutes', value => 1)
from generate_series(0, 72) m
where extract(hour from (now() - m * interval '20 minutes') at time zone 'Asia/Seoul') between 7 and 21;
select pg_temp.seed_rec('demo-a', 3000, 'event', interval '6 hours', name => 'temp_high', value => 0);
select pg_temp.seed_rec('demo-a', 3001, 'event', interval '5 hours', name => 'temp_normal', value => 0);
select pg_temp.seed_rec('demo-a', 3100, 'event', interval '1 minute', name => 'check_ok', value => 0);

-- 상계동 A: 어제 보호자1이 확인하고 닫은 무응답 알림
insert into public.alerts (id, household_id, kind, stage, state, test_mode, device_id, occurred_at, created_at,
  last_motion_at, check_started_at, closed_at, close_reason) values
  ('de000000-0000-0000-0000-0000000a1e01', 'de000000-0000-0000-0000-00000000000a', 'no_response', 'guardian', 'closed',
   false, 'demo-a', now() - interval '20 hours', now() - interval '20 hours', now() - interval '28 hours 10 minutes',
   now() - interval '20 hours 15 minutes', now() - interval '19 hours 40 minutes', 'outing')
on conflict (id) do nothing;
insert into public.alert_actions (alert_id, actor, member_id, type, created_at) values
  ('de000000-0000-0000-0000-0000000a1e01', 'member', 'de000000-0000-0000-0000-0000000000a1', 'acknowledged',
   now() - interval '19 hours 50 minutes'),
  ('de000000-0000-0000-0000-0000000a1e01', 'member', 'de000000-0000-0000-0000-0000000000a1', 'closed',
   now() - interval '19 hours 40 minutes');

-- 중계동 B: 5분 전 비상 (B3가 기관 단계 알림과 notified_agency를 만든다)
select pg_temp.seed_rec('demo-b', 1000 + m, 'env', m * interval '10 minutes', temp => 21.0, hum => 50.0)
from generate_series(0, 12) m;
select pg_temp.seed_rec('demo-b', 2000, 'motion', interval '40 minutes', value => 1);
select pg_temp.seed_rec('demo-b', 3000, 'event', interval '5 minutes', name => 'emergency', value => 0);

-- 하계동 C: 2시간 5분 전 확인 시작, 2시간 전 질문 뒤 끊김
select pg_temp.seed_rec('demo-c', 1000 + m, 'env', interval '2 hours' + m * interval '10 minutes', temp => 19.5, hum => 55.0)
from generate_series(1, 30) m;
select pg_temp.seed_rec('demo-c', 2000, 'motion', interval '10 hours 30 minutes', value => 1);
select pg_temp.seed_rec('demo-c', 3000, 'event', interval '2 hours 5 minutes', name => 'check_started', value => 0);
select pg_temp.seed_rec('demo-c', 3001, 'event', interval '2 hours', name => 'check_ask', value => 0);

-- 공릉동 D: 시험 모드. 8분 전 확인 시작, 질문 두 번
select pg_temp.seed_rec('demo-d', 1000 + m, 'env', m * interval '10 minutes', temp => 23.0, hum => 40.0, test_mode => true)
from generate_series(0, 12) m;
select pg_temp.seed_rec('demo-d', 2000, 'motion', interval '9 hours', value => 1, test_mode => true);
select pg_temp.seed_rec('demo-d', 3000, 'event', interval '8 minutes', name => 'check_started', value => 0, test_mode => true);
select pg_temp.seed_rec('demo-d', 3001, 'event', interval '5 minutes', name => 'check_ask', value => 0, test_mode => true);
select pg_temp.seed_rec('demo-d', 3002, 'event', interval '2 minutes', name => 'check_ask', value => 0, test_mode => true);

-- 예약 작업을 한 번 돌려 집계·기기 상태·끊김 기록·offline 알림을 바로 채운다.
select private.refresh_hourly_activity();
select private.refresh_device_status();
