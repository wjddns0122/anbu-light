-- B8 가족 음성 시험. 실행: supabase test db --workdir software/backend
-- voice 버킷 설정, storage.objects 정책(경로 앞의 가구 ID로 거름), add_voice_message(I3 8절)를 본다.
-- 기기 내려받기(ingest_response의 voice)는 i2_response.test.sql 6절에서 본다.
-- 파일은 Storage API 대신 storage.objects에 행을 넣어 흉내 낸다. 앱 사용자(authenticated)로 넣으면 같은 정책을 탄다.
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A1·A2, 담당자 S / 가구 B: 보호자 B / 가구 없는 보호자 N
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000008a1', 'b8-guardian-a1@example.com'),
  ('00000000-0000-0000-0000-0000000008a2', 'b8-guardian-a2@example.com'),
  ('00000000-0000-0000-0000-0000000008b1', 'b8-guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000008c1', 'b8-staff@example.com'),
  ('00000000-0000-0000-0000-0000000008d1', 'b8-no-household@example.com');
-- auth.users 트리거(I3)가 보호자 행을 만든다. 담당자만 역할을 바꾼다.
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000008c1', 'staff')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000008aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000008bb', '시험 가구 B');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000008a1', '10000000-0000-0000-0000-0000000008aa'),
  ('00000000-0000-0000-0000-0000000008a2', '10000000-0000-0000-0000-0000000008aa'),
  ('00000000-0000-0000-0000-0000000008c1', '10000000-0000-0000-0000-0000000008aa'),
  ('00000000-0000-0000-0000-0000000008b1', '10000000-0000-0000-0000-0000000008bb');

-- 가구 B의 파일 하나 (보호자 B가 올린 것과 같다)
insert into storage.objects (bucket_id, name) values
  ('voice', '10000000-0000-0000-0000-0000000008bb/30000000-0000-4000-8000-0000000008b1.wav');


-- 1. 버킷과 정책 모양
-- 정책은 bucket_id = 'voice'로 고른다. 음성 바로 보내기의 'voice-push' 정책(voice_push.test.sql)은 세지 않는다.
select ok(
  (select not b.public and b.file_size_limit = 655360
     and b.allowed_mime_types @> array['audio/wav'] and b.allowed_mime_types <@ array['audio/wav', 'audio/x-wav']
   from storage.buckets b where b.id = 'voice'),
  'voice 버킷은 비공개이고, 640 KiB(16 kHz 모노 16비트 20초) 이하 WAV만 받는다'
);
select is(
  (select array_agg(p.cmd::text order by p.cmd)
   from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects'
     and coalesce(p.qual, '') || coalesce(p.with_check, '') like '%''voice''%'),
  array['INSERT', 'SELECT'],
  'voice 정책은 올리기·읽기만 있다 (덮어쓰기·지우기 없음)'
);
select ok(
  (select bool_and(
     coalesce(p.qual, p.with_check) like '%member_household_ids%'
     and coalesce(p.qual, p.with_check) like '%foldername%'
     and p.roles = array['authenticated']::name[])
   from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects'
     and coalesce(p.qual, '') || coalesce(p.with_check, '') like '%''voice''%'),
  'voice 정책은 모두 authenticated에만 있고, 경로 앞의 가구 ID를 member_household_ids()로 거른다 (bucket_id만 거르지 않는다)'
);


-- 2. 올리기 (INSERT 정책)
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}';
select lives_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice', '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav'),
       ('voice', '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a2.wav') $$,
  '보호자 A1: 자기 가구 경로에 올린다'
);
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice', '10000000-0000-0000-0000-0000000008bb/30000000-0000-4000-8000-0000000008a9.wav') $$,
  '42501', null,
  '보호자 A1: 다른 가구 B 경로에는 올리지 못한다'
);
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values ('voice', '10000000-0000-0000-0000-0000000008aa/voice.wav') $$,
  '42501', null,
  '보호자 A1: <가구 ID>/<uuid>.wav 모양이 아니면 올리지 못한다'
);
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice', '10000000-0000-0000-0000-0000000008aa/sub/30000000-0000-4000-8000-0000000008a9.wav') $$,
  '42501', null,
  '보호자 A1: 하위 폴더에는 올리지 못한다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c1", "role": "authenticated"}';
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice', '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008c1.wav') $$,
  '42501', null,
  '담당자 S: 배정된 가구 A에도 올리지 못한다 (보호자만)'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008d1", "role": "authenticated"}';
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice', '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008d1.wav') $$,
  '42501', null,
  '가구 없는 보호자 N: 올리지 못한다'
);

set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok(
  $$ insert into storage.objects (bucket_id, name) values
       ('voice', '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008e1.wav') $$,
  '42501', null,
  '로그인하지 않은 사용자(anon): 올리지 못한다'
);


-- 3. 읽기 (SELECT 정책)와 덮어쓰기
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a2", "role": "authenticated"}';
select is(
  (select count(*)::int from storage.objects o where o.bucket_id = 'voice'),
  2,
  '보호자 A2: 가구 A의 파일 둘만 보인다'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c1", "role": "authenticated"}';
select is(
  (select count(*)::int from storage.objects o where o.bucket_id = 'voice' and o.name like '10000000-0000-0000-0000-0000000008aa/%'),
  2,
  '담당자 S: 배정된 가구 A의 파일을 읽는다'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008b1", "role": "authenticated"}';
select is(
  (select array_agg(o.name) from storage.objects o where o.bucket_id = 'voice'),
  array['10000000-0000-0000-0000-0000000008bb/30000000-0000-4000-8000-0000000008b1.wav'],
  '보호자 B: 가구 B의 파일만 보인다'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008d1", "role": "authenticated"}';
select is(
  (select count(*)::int from storage.objects o where o.bucket_id = 'voice'),
  0,
  '가구 없는 보호자 N: 아무 파일도 보이지 않는다'
);
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select is((select count(*)::int from storage.objects o where o.bucket_id = 'voice'), 0, 'anon: 아무 파일도 보이지 않는다');

-- 보호자 A1이 자기 파일의 이름을 바꾸려 해도 UPDATE 정책이 없어 바뀌지 않는다
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}';
update storage.objects
set name = '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a9.wav'
where bucket_id = 'voice' and name = '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav';
reset role;
select is(
  (select count(*)::int from storage.objects o
   where o.name = '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav'),
  1,
  '보호자 A1: 올린 파일을 덮어쓰거나 이름을 바꾸지 못한다'
);


-- 4. add_voice_message 오류
set local role authenticated;
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008c1", "role": "authenticated"}';
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
       '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav', 5000) $$,
  'P0001', 'not_guardian',
  '담당자 S: 배정된 가구라도 not_guardian'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008b1", "role": "authenticated"}';
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
       '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav', 5000) $$,
  'P0001', 'not_guardian',
  '보호자 B: 다른 가구 A에는 not_guardian'
);
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008d1", "role": "authenticated"}';
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
       '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav', 5000) $$,
  'P0001', 'not_guardian',
  '가구 없는 보호자 N: not_guardian'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a1", "role": "authenticated"}';
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
       '10000000-0000-0000-0000-0000000008bb/30000000-0000-4000-8000-0000000008b1.wav', 5000) $$,
  'P0001', 'invalid_path',
  '보호자 A1: 다른 가구 B의 파일(버킷에 있음)로는 invalid_path (자기 기기로 남의 음성을 보내지 못한다)'
);
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
       '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008f1.wav', 5000) $$,
  'P0001', 'invalid_path',
  '보호자 A1: 버킷에 없는 파일은 invalid_path'
);
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa', null, 5000) $$,
  'P0001', 'invalid_path',
  '보호자 A1: 경로가 없으면 invalid_path'
);
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
       '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav', 0) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 길이 0은 invalid_input'
);
select throws_ok(
  $$ select public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
       '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav', 20001) $$,
  'P0001', 'invalid_input',
  '보호자 A1: 20초를 넘으면 invalid_input'
);
select is(
  (select count(*)::int from public.voice_messages v where v.household_id = '10000000-0000-0000-0000-0000000008aa'),
  0,
  '오류가 난 호출은 음성 행을 만들지 않았다'
);


-- 5. add_voice_message 성공과 번호. 번호는 모든 가구가 함께 쓰는 번호(private.voice_version_seq)에서 받는다.
-- 다른 시험이 번호를 먼저 썼을 수 있으므로 값이 아니라 순서와 겹침을 본다.
-- 가구 A(A1) → 가구 A 재시도 → 가구 B → 가구 A(A2) 순서로 번갈아 저장한다.
select is(
  (select row(v.household_id, v.version > 0, v.storage_path, v.recorded_by, v.duration_ms)::text
   from public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
     '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav', 20000) v),
  row('10000000-0000-0000-0000-0000000008aa'::uuid, true,
    '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav',
    '00000000-0000-0000-0000-0000000008a1'::uuid, 20000)::text,
  '보호자 A1: 첫 음성은 1 이상의 번호를 받고 올린 사람과 길이(20초까지)를 남긴다'
);
select is(
  (select v.version from public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
     '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav', 20000) v),
  (select v.version from public.voice_messages v
   where v.storage_path = '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav'),
  '보호자 A1: 같은 경로로 다시 부르면(재시도) 새 번호를 만들지 않고 그 행을 돌려준다'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008b1", "role": "authenticated"}';
select is(
  (select row(v.household_id, v.recorded_by, v.duration_ms)::text
   from public.add_voice_message('10000000-0000-0000-0000-0000000008bb',
     '10000000-0000-0000-0000-0000000008bb/30000000-0000-4000-8000-0000000008b1.wav', 3000) v),
  row('10000000-0000-0000-0000-0000000008bb'::uuid, '00000000-0000-0000-0000-0000000008b1'::uuid, 3000)::text,
  '보호자 B: 가구 B의 음성을 저장한다'
);
select is(
  (select count(*)::int from public.voice_messages v where v.household_id = '10000000-0000-0000-0000-0000000008aa'),
  0,
  '보호자 B: 가구 A의 음성 행은 보이지 않는다'
);
select throws_ok(
  $$ insert into public.voice_messages (household_id, version, storage_path)
     values ('10000000-0000-0000-0000-0000000008bb', 2147483647, '10000000-0000-0000-0000-0000000008bb/x.wav') $$,
  '42501', null,
  '보호자 B: voice_messages에 직접 넣지 못한다 (add_voice_message로만)'
);

set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000008a2", "role": "authenticated"}';
select is(
  (select row(v.household_id, v.recorded_by, v.duration_ms)::text
   from public.add_voice_message('10000000-0000-0000-0000-0000000008aa',
     '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a2.wav', 1) v),
  row('10000000-0000-0000-0000-0000000008aa'::uuid, '00000000-0000-0000-0000-0000000008a2'::uuid, 1)::text,
  '보호자 A2: 같은 가구의 다음 음성을 저장하고 올린 사람은 A2다'
);
select is(
  (select count(*)::int from public.voice_messages v),
  2,
  '보호자 A2: 가구 A의 음성 둘만 읽는다'
);

-- 번호 확인 (postgres 권한으로 세 행을 모두 본다)
reset role;
select ok(
  (select a1.version < b1.version and b1.version < a2.version
   from public.voice_messages a1, public.voice_messages b1, public.voice_messages a2
   where a1.storage_path = '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a1.wav'
     and b1.storage_path = '10000000-0000-0000-0000-0000000008bb/30000000-0000-4000-8000-0000000008b1.wav'
     and a2.storage_path = '10000000-0000-0000-0000-0000000008aa/30000000-0000-4000-8000-0000000008a2.wav'),
  '두 가구가 번갈아 저장하면 번호가 겹치지 않고 저장한 순서대로 커진다 (가구 A의 두 번호 사이에 가구 B의 번호가 있다)'
);
select throws_ok(
  $$ insert into public.voice_messages (household_id, version, storage_path)
     select '10000000-0000-0000-0000-0000000008bb', v.version, '10000000-0000-0000-0000-0000000008bb/y.wav'
     from public.voice_messages v
     where v.household_id = '10000000-0000-0000-0000-0000000008aa'
     limit 1 $$,
  '23505', null,
  '다른 가구가 쓴 번호로는 행을 넣지 못한다 (번호는 전체에서 하나뿐이다)'
);
select is(
  (select row(s.min_value, s.max_value, s.cycle)::text
   from pg_sequences s where s.schemaname = 'private' and s.sequencename = 'voice_version_seq'),
  row(1::bigint, 2147483647::bigint, false)::text,
  '번호는 1부터 2147483647(integer 범위)까지이고 끝에서 처음으로 돌아가지 않는다'
);

select ok(
  has_function_privilege('authenticated', 'public.add_voice_message(uuid, text, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.add_voice_message(uuid, text, integer)', 'EXECUTE'),
  'add_voice_message는 authenticated만 실행한다'
);

select * from finish();
rollback;
