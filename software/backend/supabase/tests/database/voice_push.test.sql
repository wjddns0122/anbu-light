-- 음성 바로 보내기(F11) 시험. 실행: supabase test db --workdir software/backend
-- 기준: software/backend/docs/F11_음성_바로_보내기.md
-- voice-push 버킷 설정과 storage.objects 정책, send_voice_push(앱), voice_pushes 읽기 정책,
-- claim_voice_push·ack_voice_push(Edge Function voice-push, service_role)를 본다.
-- 권한 형태(b2_tables·b2_rpc·b2_service_rpc)는 b2_rls.test.sql이 본다. 함수의 인증·롱 폴링은 functions/tests/voice-push-test.ts가 본다.
-- 파일은 Storage API 대신 storage.objects에 행을 넣어 흉내 낸다. 앱 사용자(authenticated)로 넣으면 같은 정책을 탄다.
-- 한 트랜잭션 안이라 now()는 끝까지 같은 값이다. 시간이 지난 상태는 시각 열을 now() 기준으로 바꿔 만든다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(67);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A1·A2, 담당자 S / 가구 B: 보호자 B1 / 가구 C: 보호자 C1 (기기 쪽 시험용) / 가구 없는 보호자 N
-- 기기: f11-dev-a(가구 A), f11-dev-b(가구 B), f11-dev-c(가구 C), f11-dev-none(가구 없음)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000011a1', 'f11-guardian-a1@example.com'),
  ('00000000-0000-0000-0000-0000000011a2', 'f11-guardian-a2@example.com'),
  ('00000000-0000-0000-0000-0000000011b1', 'f11-guardian-b1@example.com'),
  ('00000000-0000-0000-0000-0000000011c1', 'f11-guardian-c1@example.com'),
  ('00000000-0000-0000-0000-0000000011d1', 'f11-no-household@example.com'),
  ('00000000-0000-0000-0000-0000000011f1', 'f11-staff@example.com');
-- auth.users 트리거(I3)가 보호자 행을 만든다. 담당자만 역할을 바꾼다.
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000011f1', 'staff')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000011aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000011bb', '시험 가구 B'),
  ('10000000-0000-0000-0000-0000000011cc', '시험 가구 C');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000011a1', '10000000-0000-0000-0000-0000000011aa'),
  ('00000000-0000-0000-0000-0000000011a2', '10000000-0000-0000-0000-0000000011aa'),
  ('00000000-0000-0000-0000-0000000011f1', '10000000-0000-0000-0000-0000000011aa'),
  ('00000000-0000-0000-0000-0000000011b1', '10000000-0000-0000-0000-0000000011bb'),
  ('00000000-0000-0000-0000-0000000011c1', '10000000-0000-0000-0000-0000000011cc');
insert into public.devices (device_id, token_hash, household_id) values
  ('f11-dev-a', 'test-hash', '10000000-0000-0000-0000-0000000011aa'),
  ('f11-dev-b', 'test-hash', '10000000-0000-0000-0000-0000000011bb'),
  ('f11-dev-c', 'test-hash', '10000000-0000-0000-0000-0000000011cc'),
  ('f11-dev-none', 'test-hash', null);

-- 가구 B의 파일 (보호자 B1이 올린 것과 같다)과, 가족 음성(B8) 버킷 voice에만 있는 가구 A의 파일
insert into storage.objects (bucket_id, name) values
  ('voice-push', '10000000-0000-0000-0000-0000000011bb/30000000-0000-4000-8000-0000000011b1.wav'),
  ('voice', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a9.wav');


-- 1. 버킷과 정책 모양
select ok(
  (select not b.public and b.file_size_limit = 983040
     and b.allowed_mime_types @> array['audio/wav'] and b.allowed_mime_types <@ array['audio/wav', 'audio/x-wav']
   from storage.buckets b where b.id = 'voice-push'),
  'voice-push 버킷은 비공개이고, 960 KiB(16 kHz 모노 16비트 30초) 이하 WAV만 받는다'
);
select is(
  (select array_agg(p.cmd::text order by p.cmd)
   from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects'
     and coalesce(p.qual, '') || coalesce(p.with_check, '') like '%''voice-push''%'),
  array['INSERT', 'SELECT'],
  'voice-push 정책은 올리기·읽기만 있다 (덮어쓰기·지우기 없음)'
);
select ok(
  (select bool_and(
     coalesce(p.qual, p.with_check) like '%member_household_ids%'
     and coalesce(p.qual, p.with_check) like '%foldername%'
     and coalesce(p.qual, p.with_check) like '%''guardian''%'
     and p.roles = array['authenticated']::name[])
   from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects'
     and coalesce(p.qual, '') || coalesce(p.with_check, '') like '%''voice-push''%'),
  'voice-push 정책은 모두 authenticated에만 있고, 경로 앞의 가구 ID를 member_household_ids()로 거르며 보호자만 연다'
);


-- 2. 올리기 (INSERT 정책)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011a1", "role": "authenticated"}';
select lives_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav'),
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a2.wav'),
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a3.wav'),
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a4.wav') $$,
  '보호자 A1: 자기 가구 경로에 올린다'
);
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice-push', '10000000-0000-0000-0000-0000000011bb/30000000-0000-4000-8000-0000000011a8.wav') $$,
  '42501', null,
  '보호자 A1: 다른 가구 B 경로에는 올리지 못한다'
);
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/hello.wav') $$,
  '42501', null,
  '보호자 A1: <가구 ID>/<uuid>.wav 모양이 아니면 올리지 못한다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011f1", "role": "authenticated"}';
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011f1.wav') $$,
  '42501', null,
  '담당자 S: 배정된 가구 A에도 올리지 못한다 (보호자만)'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011d1", "role": "authenticated"}';
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011d1.wav') $$,
  '42501', null,
  '가구 없는 보호자 N: 올리지 못한다'
);

set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice-push', '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011e1.wav') $$,
  '42501', null,
  '로그인하지 않은 사용자(anon): 올리지 못한다'
);


-- 3. 읽기 (SELECT 정책)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011a2", "role": "authenticated"}';
select is(
  (select count(*)::int from storage.objects o where o.bucket_id = 'voice-push'),
  4,
  '보호자 A2: 가구 A의 파일 넷만 보인다'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011f1", "role": "authenticated"}';
select is(
  (select count(*)::int from storage.objects o where o.bucket_id = 'voice-push'),
  0,
  '담당자 S: 배정된 가구 A의 파일도 보이지 않는다 (보호자만)'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011b1", "role": "authenticated"}';
select is(
  (select array_agg(o.name) from storage.objects o where o.bucket_id = 'voice-push'),
  array['10000000-0000-0000-0000-0000000011bb/30000000-0000-4000-8000-0000000011b1.wav'],
  '보호자 B1: 가구 B의 파일만 보인다'
);
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select is((select count(*)::int from storage.objects o where o.bucket_id = 'voice-push'), 0, 'anon: 아무 파일도 보이지 않는다');


-- 4. send_voice_push 오류
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011f1", "role": "authenticated"}';
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 5000) $$,
  'P0001', 'not_member',
  '담당자 S: 배정된 가구라도 not_member'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011b1", "role": "authenticated"}';
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 5000) $$,
  'P0001', 'not_member',
  '보호자 B1: 다른 가구 A에는 not_member'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011d1", "role": "authenticated"}';
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 5000) $$,
  'P0001', 'not_member',
  '가구 없는 보호자 N: not_member'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011a1", "role": "authenticated"}';
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011bb/30000000-0000-4000-8000-0000000011b1.wav', 5000) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 다른 가구 B의 파일(버킷에 있음)로는 invalid_input (자기 기기로 남의 음성을 보내지 못한다)'
);
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011af.wav', 5000) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 버킷에 없는 파일은 invalid_input'
);
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a9.wav', 5000) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 가족 음성 버킷(voice)에만 있는 파일은 invalid_input'
);
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa', null, 5000) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 경로가 없으면 invalid_input'
);
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.mp3', 5000) $$,
  'P0001', 'invalid_input',
  '보호자 A1: .wav가 아니면 invalid_input'
);
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 999) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 1초보다 짧으면 invalid_input'
);
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 30001) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 30초를 넘으면 invalid_input'
);
select throws_ok(
  $$ select public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 5000,
       now() + interval '24 hours 1 second') $$,
  'P0001', 'invalid_input',
  '보호자 A1: 틀 시각이 지금부터 24시간보다 뒤면 invalid_input'
);
select is(
  (select count(*)::int from public.voice_pushes p),
  0,
  '오류가 난 호출은 행을 만들지 않았다'
);


-- 5. send_voice_push 성공 (보호자 A1)
select isnt(
  public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
    '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 30000),
  null,
  '보호자 A1: 보내면 새 행의 id를 돌려준다'
);
select is(
  (select row(p.household_id, p.created_by, p.duration_ms, p.play_after = now(), p.created_at = now(),
              p.delivered_at, p.attempts, p.played_at, p.heard_at, p.failed_at)::text
   from public.voice_pushes p
   where p.storage_path = '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav'),
  row('10000000-0000-0000-0000-0000000011aa'::uuid, '00000000-0000-0000-0000-0000000011a1'::uuid, 30000, true, true,
      null::timestamptz, 0::smallint, null::timestamptz, null::timestamptz, null::timestamptz)::text,
  '보호자 A1: 가구·보낸 사람·길이(30초까지)를 남기고, 틀 시각을 주지 않으면 지금이며 기기 쪽 열은 비어 있다'
);
select is(
  public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
    '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav', 5000,
    now() + interval '9 hours'),
  (select p.id from public.voice_pushes p
   where p.storage_path = '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav'),
  '보호자 A1: 같은 경로로 다시 부르면(재시도) 새 행을 만들지 않고 그 행의 id를 돌려준다'
);
select is(
  (select array_agg(row(p.duration_ms, p.play_after = now())::text)
   from public.voice_pushes p
   where p.storage_path = '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav'),
  array[row(30000, true)::text],
  '보호자 A1: 다시 불러도 행은 하나이고 처음 값(길이·틀 시각)을 지킨다'
);
-- 함수가 넣은 행은 같은 문장 안에서는 보이지 않으므로 넣기와 확인을 문장으로 나눈다.
select lives_ok(
  $$ select
       public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
         '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a2.wav', 1000,
         now() - interval '1 hour'),
       public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
         '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a3.wav', 8000,
         now() + interval '9 hours'),
       public.send_voice_push('10000000-0000-0000-0000-0000000011aa',
         '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a4.wav', 8000,
         now() + interval '24 hours') $$,
  '보호자 A1: 길이 1초, 지난 틀 시각, 9시간 뒤, 24시간 뒤로 보낸다'
);
select ok(
  (select array_agg(p.duration_ms order by p.storage_path) = array[1000, 8000, 8000]
     and array_agg(p.play_after - now() order by p.storage_path)
       = array[interval '0', interval '9 hours', interval '24 hours']
   from public.voice_pushes p
   where p.storage_path in (
     '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a2.wav',
     '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a3.wav',
     '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a4.wav')),
  '보호자 A1: 지난 틀 시각은 지금으로 바꾸고, 밤의 "아침 7시에 틀기"처럼 24시간 안의 시각은 그대로 남긴다'
);


-- 6. voice_pushes 읽기 정책과 직접 쓰기
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011b1", "role": "authenticated"}';
select isnt(
  public.send_voice_push('10000000-0000-0000-0000-0000000011bb',
    '10000000-0000-0000-0000-0000000011bb/30000000-0000-4000-8000-0000000011b1.wav', 3000),
  null,
  '보호자 B1: 가구 B에 보낸다'
);
select is(
  (select array_agg(p.storage_path) from public.voice_pushes p),
  array['10000000-0000-0000-0000-0000000011bb/30000000-0000-4000-8000-0000000011b1.wav'],
  '보호자 B1: 가구 B의 행만 읽는다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011a2", "role": "authenticated"}';
select is(
  (select array_agg(distinct p.household_id) from public.voice_pushes p),
  array['10000000-0000-0000-0000-0000000011aa'::uuid],
  '보호자 A2: 가구 A의 행만 읽는다 (A1이 보낸 것 포함)'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011f1", "role": "authenticated"}';
select is(
  (select count(*)::int from public.voice_pushes p where p.household_id = '10000000-0000-0000-0000-0000000011aa'),
  4,
  '담당자 S: 배정된 가구 A의 행 넷을 읽는다 (구성원은 상태를 본다)'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011d1", "role": "authenticated"}';
select is_empty($$ select id from public.voice_pushes $$, '가구 없는 보호자 N: 0행');

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000011a1", "role": "authenticated"}';
select throws_ok(
  $$ insert into public.voice_pushes (household_id, created_by, storage_path, duration_ms)
     values ('10000000-0000-0000-0000-0000000011aa', '00000000-0000-0000-0000-0000000011a1',
       '10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a5.wav', 5000) $$,
  '42501', null,
  '보호자 A1: voice_pushes에 직접 넣지 못한다 (send_voice_push로만)'
);
select throws_ok(
  $$ update public.voice_pushes set played_at = now() where household_id = '10000000-0000-0000-0000-0000000011aa' $$,
  '42501', null,
  '보호자 A1: 재생 상태를 직접 바꾸지 못한다'
);
select throws_ok(
  $$ select public.claim_voice_push('f11-dev-a') $$,
  '42501', null,
  '보호자 A1: 기기 쪽 함수(claim_voice_push)를 부르지 못한다'
);

set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select id from public.voice_pushes $$, '42501', null, 'anon: voice_pushes를 읽지 못한다');


-- 7. claim_voice_push (Edge Function처럼 service_role로 부른다)
-- 가구 C의 행은 시각을 정해 postgres로 넣는다. 만든 시각 순서: c4(25시간 전) c7 c6 c5 c3 c8 c1 c2
--   c1 10분 전, 틀 수 있음 / c2 5분 전, 틀 수 있음 / c3 20분 전, 1시간 뒤에 틀기 / c4 25시간 전 (만료)
--   c5 30분 전, 3번 줌 / c6 40분 전, 재생함 / c7 50분 전, 실패 / c8 15분 전, 60초 전에 줌 (120초 안)
reset role;
insert into public.voice_pushes
  (id, household_id, created_by, storage_path, duration_ms, play_after, created_at, delivered_at, attempts, played_at, failed_at)
select
  ('40000000-0000-4000-8000-0000000011' || r.k)::uuid,
  '10000000-0000-0000-0000-0000000011cc',
  '00000000-0000-0000-0000-0000000011c1',
  '10000000-0000-0000-0000-0000000011cc/30000000-0000-4000-8000-0000000011' || r.k || '.wav',
  12000,
  now() - r.created_ago + r.play_in,
  now() - r.created_ago,
  now() - r.delivered_ago,
  r.attempts,
  now() - r.played_ago,
  now() - r.failed_ago
from (values
  ('c1', interval '10 minutes', interval '0', null::interval, 0, null::interval, null::interval),
  ('c2', interval '5 minutes', interval '0', null, 0, null, null),
  ('c3', interval '20 minutes', interval '80 minutes', null, 0, null, null),
  ('c4', interval '25 hours', interval '0', null, 0, null, null),
  ('c5', interval '30 minutes', interval '0', interval '10 minutes', 3, null, null),
  ('c6', interval '40 minutes', interval '0', interval '35 minutes', 1, interval '34 minutes', null),
  ('c7', interval '50 minutes', interval '0', interval '45 minutes', 3, null, interval '44 minutes'),
  ('c8', interval '15 minutes', interval '0', interval '60 seconds', 1, null, null)
) as r(k, created_ago, play_in, delivered_ago, attempts, played_ago, failed_ago);

set local role service_role;
select is(
  public.claim_voice_push('f11-dev-c'),
  jsonb_build_object('id', '40000000-0000-4000-8000-0000000011c1',
    'storage_path', '10000000-0000-0000-0000-0000000011cc/30000000-0000-4000-8000-0000000011c1.wav',
    'duration_ms', 12000),
  '틀 수 있는 행 가운데 가장 오래된 것(c1)을 { id, storage_path, duration_ms }로 준다 (틀 시각 전·만료·3번 줌·재생함·실패·120초 안은 건너뜀)'
);
select is(
  (select row(p.delivered_at = now(), p.attempts)::text from public.voice_pushes p
   where p.id = '40000000-0000-4000-8000-0000000011c1'),
  row(true, 1::smallint)::text,
  '준 행은 delivered_at이 지금이고 attempts가 1 늘었다'
);
select is(
  public.claim_voice_push('f11-dev-c') ->> 'id',
  '40000000-0000-4000-8000-0000000011c2',
  '바로 다시 부르면 방금 준 c1(120초 안)을 건너뛰고 다음 행(c2)을 준다'
);
select is(public.claim_voice_push('f11-dev-c'), null::jsonb, '줄 행이 없으면 null (함수는 204)');

update public.voice_pushes set delivered_at = now() - interval '121 seconds'
where id = '40000000-0000-4000-8000-0000000011c8';
select is(
  public.claim_voice_push('f11-dev-c') ->> 'id',
  '40000000-0000-4000-8000-0000000011c8',
  '준 지 120초가 지나도 결과가 없으면(c8) 다시 준다'
);
select is(
  (select p.attempts from public.voice_pushes p where p.id = '40000000-0000-4000-8000-0000000011c8'),
  2::smallint,
  '다시 준 행은 attempts가 2다'
);

update public.voice_pushes set delivered_at = now() - interval '3 minutes', attempts = 2
where id = '40000000-0000-4000-8000-0000000011c1';
select is(
  public.claim_voice_push('f11-dev-c') ->> 'id',
  '40000000-0000-4000-8000-0000000011c1',
  '두 번 준 행(c1)은 세 번째로 준다'
);
select is(
  (select p.attempts from public.voice_pushes p where p.id = '40000000-0000-4000-8000-0000000011c1'),
  3::smallint,
  '세 번째로 준 행은 attempts가 3이다'
);
update public.voice_pushes set delivered_at = now() - interval '3 minutes'
where id = '40000000-0000-4000-8000-0000000011c1';
select is(public.claim_voice_push('f11-dev-c'), null::jsonb, '세 번 준 행은 120초가 지나도 다시 주지 않는다 (앱에는 만료로 보인다)');

select is(
  public.claim_voice_push('f11-dev-b') ->> 'storage_path',
  '10000000-0000-0000-0000-0000000011bb/30000000-0000-4000-8000-0000000011b1.wav',
  '기기 B는 가구 B의 음성만 받는다'
);
select ok(
  public.claim_voice_push('f11-dev-a') ->> 'storage_path' like '10000000-0000-0000-0000-0000000011aa/%',
  '기기 A는 가구 A의 음성을 받는다 (틀 시각이 지난 것)'
);
select is(public.claim_voice_push('f11-dev-none'), null::jsonb, '가구가 없는 기기는 아무것도 받지 않는다');
select is(public.claim_voice_push('f11-dev-unknown'), null::jsonb, '없는 기기는 null (함수는 그 전에 401을 준다)');


-- 8. ack_voice_push (service_role)
-- 함수가 바꾼 값은 같은 문장 안에서는 보이지 않으므로 알림과 확인을 문장으로 나눈다.
select ok(
  public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011c1', 'played'),
  'played: 기기의 지금 가구 행이면 true'
);
select is(
  (select p.played_at from public.voice_pushes p where p.id = '40000000-0000-4000-8000-0000000011c1'),
  now(),
  'played: played_at을 남긴다'
);
update public.voice_pushes set played_at = now() - interval '1 minute'
where id = '40000000-0000-4000-8000-0000000011c1';
select ok(
  public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011c1', 'played')
  and public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011c1', 'heard'),
  'played를 다시 보내도, 이어서 heard를 보내도 true'
);
select is(
  (select row(p.played_at = now() - interval '1 minute', p.heard_at = now())::text
   from public.voice_pushes p where p.id = '40000000-0000-4000-8000-0000000011c1'),
  row(true, true)::text,
  '다시 보낸 played는 처음 남긴 played_at을 바꾸지 않고, heard는 heard_at을 남긴다'
);
select ok(
  public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011c8', 'failed'),
  'failed: 준 횟수가 3 미만(c8은 2)이어도 true'
);
select is(
  (select p.failed_at from public.voice_pushes p where p.id = '40000000-0000-4000-8000-0000000011c8'),
  null::timestamptz,
  'failed: 준 횟수가 3 미만이면 failed_at을 남기지 않는다 (120초 뒤 다시 준다)'
);
update public.voice_pushes set attempts = 3 where id = '40000000-0000-4000-8000-0000000011c8';
select ok(
  public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011c8', 'failed'),
  'failed: 준 횟수가 3이어도 true'
);
select is(
  (select p.failed_at from public.voice_pushes p where p.id = '40000000-0000-4000-8000-0000000011c8'),
  now(),
  'failed: 준 횟수가 3이면 failed_at을 남긴다'
);
select ok(
  not public.ack_voice_push('f11-dev-b', '40000000-0000-4000-8000-0000000011c2', 'played')
  and not public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011ff', 'played')
  and not public.ack_voice_push('f11-dev-none', '40000000-0000-4000-8000-0000000011c2', 'played'),
  '다른 가구의 기기, 없는 id, 가구가 없는 기기는 false (함수는 404)'
);
select is(
  (select p.played_at from public.voice_pushes p where p.id = '40000000-0000-4000-8000-0000000011c2'),
  null::timestamptz,
  '다른 가구의 기기가 보낸 played는 행을 바꾸지 않았다'
);
select throws_ok(
  $$ select public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011c2', 'finished') $$,
  'P0001', 'invalid_input',
  'played·heard·failed가 아니면 invalid_input'
);

-- 기기를 다른 가구로 옮기면 앞 가구의 음성은 받지도 바꾸지도 않는다 (지금 가구만 본다)
reset role;
update public.devices set household_id = '10000000-0000-0000-0000-0000000011bb' where device_id = 'f11-dev-c';
set local role service_role;
select ok(
  not public.ack_voice_push('f11-dev-c', '40000000-0000-4000-8000-0000000011c2', 'played')
  and public.claim_voice_push('f11-dev-c') is null,
  '가구 B로 옮긴 기기 C: 가구 C의 음성에 결과를 남기지 못하고, 가구 B의 음성은 방금 기기 B가 가져가(120초 안) 받을 것이 없다'
);


-- 9. 실행 권한
reset role;
select ok(
  has_function_privilege('authenticated', 'public.send_voice_push(uuid, text, integer, timestamptz)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.send_voice_push(uuid, text, integer, timestamptz)', 'EXECUTE'),
  'send_voice_push는 authenticated만 실행한다'
);
select ok(
  has_function_privilege('service_role', 'public.claim_voice_push(text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.ack_voice_push(text, uuid, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.claim_voice_push(text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.ack_voice_push(text, uuid, text)', 'EXECUTE'),
  'claim_voice_push·ack_voice_push는 service_role만 실행한다'
);

select * from finish();
rollback;
