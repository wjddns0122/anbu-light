-- 음성 바로 보내기 (F11, 2026-12-24 팀장 승인). 설계와 흐름은 software/backend/docs/F11_음성_바로_보내기.md다.
-- 보호자가 앱에서 녹음해 보낸 음성을 기기가 받자마자 한 번 튼다. 확인 질문용 가족 음성(voice_messages, B8)과는 별개다.
-- 1. 표 voice_pushes와 읽기 정책
-- 2. 비공개 Storage 버킷 voice-push와 storage.objects 정책 (경로 앞의 가구 ID로 거른다)
-- 3. send_voice_push: 보호자가 올린 파일을 그 가구의 새 음성으로 남긴다 (앱 RPC)
-- 4. claim_voice_push, ack_voice_push: Edge Function voice-push가 부른다 (service_role 전용)


-- 1. 표
-- 앱은 읽기만 한다. 넣기는 send_voice_push, 기기 쪽 상태 바꾸기는 claim_voice_push·ack_voice_push로만 한다.
-- 앱의 상태 표시 (위가 먼저): failed_at 실패 / heard_at 들으셨어요 / played_at 재생했어요 / delivered_at 기기가 받았어요 /
--   created_at이 24시간 지남 못 틀었어요(만료) / 그 밖 보내는 중 (play_after가 미래면 "아침 7시에 틀어요")
-- created_by: 보호자를 지우면(auth.users 삭제 → members 삭제) 그 사람이 보낸 음성 행도 지운다.
--   열이 not null이라 set null을 쓸 수 없고, 막아 두면(기본값) 사용자 삭제가 실패한다. 음성은 하루 안에 쓰고 마는 자료다.
-- storage_path는 유일하다. 같은 파일로 send_voice_push를 다시 부르면(앱의 재시도) 새 행을 만들지 않는다 (두 번 틀지 않는다).
create table public.voice_pushes (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households (id) on delete cascade,
  created_by uuid not null references public.members (id) on delete cascade,
  storage_path text not null unique,
  duration_ms integer not null check (duration_ms between 1000 and 30000),
  play_after timestamptz not null default now(),
  created_at timestamptz not null default now(),
  delivered_at timestamptz,
  attempts smallint not null default 0 check (attempts >= 0),
  played_at timestamptz,
  heard_at timestamptz,
  failed_at timestamptz
);

-- 기기가 가져갈 행(가구의 가장 오래된 행)과 앱의 목록은 (가구, 만든 시각)으로 찾는다.
create index voice_pushes_household_created_at_idx on public.voice_pushes (household_id, created_at);
create index voice_pushes_created_by_idx on public.voice_pushes (created_by);

alter table public.voice_pushes enable row level security;
revoke all on table public.voice_pushes from public, anon, authenticated, service_role;
grant select on table public.voice_pushes to authenticated;
grant select, insert, update, delete on table public.voice_pushes to service_role;

-- 같은 가구의 구성원(보호자·담당자)이 읽는다. 다른 가구는 0행이다.
create policy "members read voice pushes of their households"
on public.voice_pushes for select to authenticated
using (household_id in (select private.member_household_ids()));


-- 2. 버킷: 비공개. 파일은 16 kHz 모노 16비트 PCM WAV, 30초 이내.
--    30초는 960,000바이트 + 머리 44바이트이므로 크기 제한을 960 KiB(983,040바이트)로 둔다.
--    이미 있으면 같은 설정으로 맞춘다 (클라우드에서 손으로 만든 경우).
--    7일 지난 파일은 지워도 된다. 정리 작업은 나중에 만든다.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('voice-push', 'voice-push', false, 983040, array['audio/wav', 'audio/x-wav'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- 경로는 <household_id>/<uuid>.wav 이다. 정책은 경로 앞의 가구 ID를 private.member_household_ids()로 거른다.
-- 올리기(INSERT)와 읽기(SELECT)는 그 가구의 보호자만 한다. 담당자는 열지 않는다.
-- 덮어쓰기(UPDATE·upsert)와 지우기는 열지 않는다. 기기는 Edge Function이 만든 서명 주소로만 받는다.
-- 보호자 확인은 자기 members 행을 읽는다 (B2 정책이 자기 행을 연다).
create policy "guardians upload voice push files to their households"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'voice-push'
  and name ~ '^[^/]+/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.wav$'
  and (storage.foldername(name))[1] in (select h::text from private.member_household_ids() h)
  and exists (
    select 1 from public.members m
    where m.id = (select auth.uid()) and m.role = 'guardian'
  )
);

create policy "guardians read voice push files of their households"
on storage.objects for select to authenticated
using (
  bucket_id = 'voice-push'
  and (storage.foldername(name))[1] in (select h::text from private.member_household_ids() h)
  and exists (
    select 1 from public.members m
    where m.id = (select auth.uid()) and m.role = 'guardian'
  )
);


-- 3. send_voice_push
-- 오류 키: not_member (그 가구의 보호자가 아님. 담당자, 다른 가구 보호자, members 행 없음 포함),
--          invalid_input (경로가 <p_household_id>/<uuid>.wav가 아니거나 voice-push 버킷에 파일이 없음,
--                         p_duration_ms가 1000~30000 밖, p_play_after가 지금부터 24시간보다 뒤)
-- p_play_after: null이거나 지난 시각이면 지금. 앱이 밤(22~7시 KST)에 "아침 7시에 틀기"를 고르면 다음 07:00 KST를 넣는다.
-- 같은 경로로 다시 부르면 (앱의 재시도) 새 행을 만들지 않고 그 행의 id를 돌려준다. 처음 값(길이·틀 시각)을 지킨다.
create function private.send_voice_push(
  p_household_id uuid,
  p_storage_path text,
  p_duration_ms integer,
  p_play_after timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  play_at timestamptz := greatest(coalesce(p_play_after, pg_catalog.now()), pg_catalog.now());
  result uuid;
begin
  if not exists (
    select 1
    from public.members m
    join public.household_members hm on hm.member_id = m.id
    where m.id = caller
      and m.role = 'guardian'
      and hm.household_id = p_household_id
  ) then
    raise exception 'not_member' using errcode = 'P0001';
  end if;

  if p_storage_path is null
    or p_storage_path !~ (
      '^' || p_household_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.wav$'
    )
    or not exists (
      select 1 from storage.objects o where o.bucket_id = 'voice-push' and o.name = p_storage_path
    ) then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  if p_duration_ms is null or p_duration_ms not between 1000 and 30000 then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  if play_at > pg_catalog.now() + interval '24 hours' then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  insert into public.voice_pushes (household_id, created_by, storage_path, duration_ms, play_after)
  values (p_household_id, caller, p_storage_path, p_duration_ms, play_at)
  on conflict (storage_path) do nothing
  returning id into result;

  if result is null then
    select p.id into result from public.voice_pushes p where p.storage_path = p_storage_path;
  end if;
  return result;
end;
$$;

revoke all on function private.send_voice_push(uuid, text, integer, timestamptz) from public;
grant execute on function private.send_voice_push(uuid, text, integer, timestamptz) to authenticated;

-- 앱이 부르는 함수 (supabase.rpc). 올리기(voice-push/<household_id>/<uuid>.wav) 뒤에 부른다.
create function public.send_voice_push(
  p_household_id uuid,
  p_storage_path text,
  p_duration_ms integer,
  p_play_after timestamptz default null
)
returns uuid
language sql
security invoker
set search_path = ''
as $$ select private.send_voice_push(p_household_id, p_storage_path, p_duration_ms, p_play_after) $$;

revoke all on function public.send_voice_push(uuid, text, integer, timestamptz) from public, anon, authenticated;
grant execute on function public.send_voice_push(uuid, text, integer, timestamptz) to authenticated;


-- 4. 기기 쪽 (Edge Function voice-push, service_role 전용)
-- 기기 인증(X-Device-Token)은 함수가 한다. 여기서는 기기 ID로 지금 가구(devices.household_id)를 찾는다.
-- 기기를 다른 가구로 옮기면 새 가구의 음성만 받는다. 가구가 없는 기기는 아무것도 받지 않는다.

-- 기기가 지금 틀 음성 하나를 가져간다. 없으면 null. 함수가 1초마다 부른다 (롱 폴링).
-- 고르는 행: 기기의 지금 가구에서 played_at·failed_at이 비었고, play_after가 지났고, 만든 지 24시간 안이고,
--   준 횟수(attempts)가 3 미만이고, 아직 주지 않았거나 준 지 120초가 지난 행 가운데 가장 오래된 것.
--   120초 안에 played·failed를 받지 못하면 (받는 도중 끊김 등) 다시 준다. 3번 주면 더 주지 않는다 (앱에는 만료로 보인다).
-- 고른 행은 delivered_at = now(), attempts + 1로 바꾼다. for update skip locked로 잠가
--   같은 기기의 두 요청이 겹쳐도 한 행을 둘 다 가져가지 않는다.
-- 돌려주는 값: { "id", "storage_path", "duration_ms" }. 경로는 함수가 서명 주소로 바꾸고 기기에는 주지 않는다.
create function public.claim_voice_push(p_device_id text)
returns jsonb
language sql
volatile
set search_path = ''
as $$
  with picked as (
    select p.id
    from public.voice_pushes p
    join public.devices d on d.household_id = p.household_id
    where d.device_id = p_device_id
      and p.played_at is null
      and p.failed_at is null
      and p.play_after <= now()
      and p.created_at >= now() - interval '24 hours'
      and p.attempts < 3
      and (p.delivered_at is null or p.delivered_at < now() - interval '120 seconds')
    order by p.created_at, p.id
    limit 1
    for update of p skip locked
  )
  update public.voice_pushes p
  set delivered_at = now(), attempts = p.attempts + 1
  from picked
  where p.id = picked.id
  returning jsonb_build_object('id', p.id, 'storage_path', p.storage_path, 'duration_ms', p.duration_ms)
$$;

-- 기기가 재생 결과를 알린다. 기기의 지금 가구 행만 바꾼다. 그런 행이 없으면 false (함수는 404를 준다).
-- played → played_at, heard → heard_at, failed → 준 횟수가 3 이상일 때만 failed_at.
--   3 미만의 failed는 아무것도 바꾸지 않는다. 120초 뒤 claim_voice_push가 다시 준다.
-- 이미 값이 있으면 그대로 둔다. 같은 알림을 여러 번 보내도 결과가 같다 (true).
-- 오류 키: invalid_input (p_event가 played·heard·failed가 아님. 함수가 먼저 거르므로 보통은 나지 않는다)
create function public.ack_voice_push(p_device_id text, p_id uuid, p_event text)
returns boolean
language plpgsql
volatile
set search_path = ''
as $$
begin
  if p_event is null or p_event not in ('played', 'heard', 'failed') then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  update public.voice_pushes p
  set played_at = case when p_event = 'played' then coalesce(p.played_at, now()) else p.played_at end,
      heard_at = case when p_event = 'heard' then coalesce(p.heard_at, now()) else p.heard_at end,
      failed_at = case
        when p_event = 'failed' and p.attempts >= 3 then coalesce(p.failed_at, now())
        else p.failed_at
      end
  from public.devices d
  where p.id = p_id
    and d.device_id = p_device_id
    and d.household_id = p.household_id;

  return found;
end;
$$;

-- 함수(service_role)만 부른다. 앱(anon·authenticated)에는 열지 않는다.
revoke all on function public.claim_voice_push(text) from public, anon, authenticated;
grant execute on function public.claim_voice_push(text) to service_role;
revoke all on function public.ack_voice_push(text, uuid, text) from public, anon, authenticated;
grant execute on function public.ack_voice_push(text, uuid, text) to service_role;
