-- B8 가족 음성. 설계는 software/backend/docs/I3_조회_제안.md 8절, 기기 내려받기는 I2_응답_제안.md 5절이다.
-- 1. voice_messages의 recorded_by·duration_ms
-- 2. 비공개 Storage 버킷 voice와 storage.objects 정책 (경로 앞의 가구 ID로 거른다)
-- 3. add_voice_message: 보호자가 올린 파일을 그 가구의 새 버전으로 남긴다
-- 4. ingest_response: 기기가 보낸 voice_version보다 새 버전이 있으면 그 버전과 경로를 준다.
--    내려받기 주소(서명 주소)는 수신 함수가 만든다.

-- 1. 새 열. B8 전에 넣은 행(시험 자료 등)은 둘 다 비어 있을 수 있다. add_voice_message는 둘 다 채운다.
alter table public.voice_messages
  add column recorded_by uuid references public.members (id) on delete set null,
  add column duration_ms integer check (duration_ms between 1 and 20000);

create index voice_messages_recorded_by_idx on public.voice_messages (recorded_by);


-- 2. 버킷: 비공개. 파일은 16 kHz 모노 WAV, 20초 이내 (PRD F9).
--    16비트 PCM 20초는 640,000바이트 + 머리 44바이트이므로 크기 제한을 640 KiB(655,360바이트)로 둔다.
--    이미 있으면 같은 설정으로 맞춘다 (클라우드에서 손으로 만든 경우).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('voice', 'voice', false, 655360, array['audio/wav', 'audio/x-wav'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- 경로는 <household_id>/<uuid>.wav 이다 (I3 8절). 정책은 경로 앞의 가구 ID를 private.member_household_ids()로 거른다.
-- 올리기(INSERT)는 그 가구의 보호자만 한다. 덮어쓰기(UPDATE·upsert)와 지우기는 열지 않는다.
-- 보호자 확인은 자기 members 행을 읽는다 (B2 정책이 자기 행을 연다).
create policy "guardians upload voice files to their households"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'voice'
  and name ~ '^[^/]+/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.wav$'
  and (storage.foldername(name))[1] in (select h::text from private.member_household_ids() h)
  and exists (
    select 1 from public.members m
    where m.id = (select auth.uid()) and m.role = 'guardian'
  )
);

-- 읽기(재생용 createSignedUrl 포함)는 그 가구의 보호자·담당자다.
create policy "members read voice files of their households"
on storage.objects for select to authenticated
using (
  bucket_id = 'voice'
  and (storage.foldername(name))[1] in (select h::text from private.member_household_ids() h)
);


-- 3. add_voice_message (I3 8절)
-- 오류 키: not_guardian (그 가구의 보호자가 아님. 담당자, 다른 가구 보호자, members 행 없음 포함),
--          invalid_path (경로가 <p_household_id>/<uuid>.wav가 아니거나 voice 버킷에 파일이 없음),
--          invalid_input (p_duration_ms가 1~20000 밖)
-- 그 가구의 최신 버전 + 1로 새 행을 만든다. 가구 행을 잠가 동시에 올려도 버전이 겹치지 않는다.
-- 같은 경로로 다시 부르면 (앱의 재시도) 새 버전을 만들지 않고 그 행을 돌려준다.
create function private.add_voice_message(p_household_id uuid, p_storage_path text, p_duration_ms integer)
returns public.voice_messages
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  result public.voice_messages;
begin
  if not exists (
    select 1
    from public.members m
    join public.household_members hm on hm.member_id = m.id
    where m.id = caller
      and m.role = 'guardian'
      and hm.household_id = p_household_id
  ) then
    raise exception 'not_guardian' using errcode = 'P0001';
  end if;

  if p_storage_path is null
    or p_storage_path !~ (
      '^' || p_household_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.wav$'
    )
    or not exists (
      select 1 from storage.objects o where o.bucket_id = 'voice' and o.name = p_storage_path
    ) then
    raise exception 'invalid_path' using errcode = 'P0001';
  end if;

  if p_duration_ms is null or p_duration_ms not between 1 and 20000 then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  perform 1 from public.households h where h.id = p_household_id for update;

  select v.* into result
  from public.voice_messages v
  where v.household_id = p_household_id and v.storage_path = p_storage_path;
  if found then
    return result;
  end if;

  insert into public.voice_messages (household_id, version, storage_path, recorded_by, duration_ms)
  select p_household_id, coalesce(max(v.version), 0) + 1, p_storage_path, caller, p_duration_ms
  from public.voice_messages v
  where v.household_id = p_household_id
  returning * into result;
  return result;
end;
$$;

revoke all on function private.add_voice_message(uuid, text, integer) from public;
grant execute on function private.add_voice_message(uuid, text, integer) to authenticated;

-- 앱이 부르는 함수 (supabase.rpc). 모양은 I3 8절과 같다.
create function public.add_voice_message(p_household_id uuid, p_storage_path text, p_duration_ms integer)
returns public.voice_messages
language sql
security invoker
set search_path = ''
as $$ select private.add_voice_message(p_household_id, p_storage_path, p_duration_ms) $$;

revoke all on function public.add_voice_message(uuid, text, integer) from public, anon, authenticated;
grant execute on function public.add_voice_message(uuid, text, integer) to authenticated;


-- 4. ingest_response에 p_voice_version을 더한다. 인자가 바뀌므로 지우고 다시 만든다.
--    p_voice_version은 기본값 null이라 인자 셋으로 부르는 수신 함수도 그대로 돈다.
--    alerts·commands의 규칙은 20261217040000_i2_ingest_response.sql과 같다 (바꾸지 않았다).
drop function public.ingest_response(text, bigint, bigint[]);

-- I2 서버 → 기기 응답. 수신 함수가 기록을 넣은 뒤 같은 요청에서 부른다 (service_role 전용).
-- 규칙은 software/backend/docs/I2_응답_제안.md 2~5절이다. 응답은 기록을 넣은 뒤의 DB 상태로 만든다.
-- 같은 묶음을 다시 보내면 같은 결과가 나온다 (알림은 B3 트리거가 한 번만 만든다).
--
-- 돌려주는 값: { "alerts": [...], "commands": [...], "voice": {...} 또는 null }
--   alerts   : 이 묶음(p_seqs)에 있는 emergency·check_no_response·temp_high·temp_low 기록마다
--              { seq, alert_id, notified }. 다시 보낸 기록도 넣는다. seq 순서
--   commands : 지금 부팅(p_boot_id)의 가장 나중 알림 상태 기록(emergency·check_no_response·check_ok_late·alert_closed)이
--              emergency·check_no_response이고 그 알림이 닫혔으면 { type: "alert_closed", boot_id, seq }
--   voice    : 기기가 voice_version(p_voice_version)을 보냈고, 기기의 지금 가구에 그보다 큰 버전이 있으면
--              가장 큰 버전의 { version, path }. path는 voice 버킷 안의 경로이고, 수신 함수가 서명 주소로 바꾼다.
--              voice_version을 보내지 않았거나(지금 펌웨어), 새 버전이 없거나, 가구에 등록되지 않은 기기면 null
--
-- 기록의 알림: 그 기록으로 만든 알림(device_id, boot_id, seq가 같은 알림).
--   없으면 emergency 기록은 합쳐진 알림이다. 같은 부팅에서 그 기록보다 앞에 만든, 기기의 지금 가구의
--   가장 나중 비상 알림이다 (B3 트리거의 비상 합치기). 기기가 가구에 등록되지 않았으면 없다 (alert_id null).
-- notified: 알림이 있고, 그 알림 가구에 보호자(members.role = 'guardian')가 1명 이상 있다.
--   푸시(B6) 성공은 넣지 않는다. 기기의 응답 제한 시간(연결 8초, 응답 10초) 안에 끝난다고 장담할 수 없다.
-- 알림의 상태는 state만 읽는다. 트리거(records_create_alert)와 알림 처리 함수는 바꾸지 않는다.
create function public.ingest_response(
  p_device_id text,
  p_boot_id bigint,
  p_seqs bigint[],
  p_voice_version integer default null
)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with latest_state as (
    -- 기기의 알림 상태(빨강)를 여닫는 기록 가운데 지금 부팅의 가장 나중 기록
    select r.seq
    from public.records r
    where r.device_id = p_device_id
      and r.boot_id = p_boot_id
      and r.type = 'event'
      and r.name in ('emergency', 'check_no_response', 'check_ok_late', 'alert_closed')
    order by r.seq desc
    limit 1
  ),
  targets as (
    select
      r.seq,
      r.name,
      r.seq = any(coalesce(p_seqs, '{}')) and r.name in ('emergency', 'check_no_response', 'temp_high', 'temp_low') as reported,
      r.seq = (select l.seq from latest_state l) as latest
    from public.records r
    where r.device_id = p_device_id
      and r.boot_id = p_boot_id
      and r.type = 'event'
      and (
        (r.seq = any(coalesce(p_seqs, '{}')) and r.name in ('emergency', 'check_no_response', 'temp_high', 'temp_low'))
        or r.seq = (select l.seq from latest_state l)
      )
  ),
  resolved as (
    select t.seq, t.name, t.reported, t.latest, a.id as alert_id, a.state, a.household_id
    from targets t
    left join lateral (
      select a.id, a.state, a.household_id
      from public.alerts a
      where a.device_id = p_device_id
        and a.boot_id = p_boot_id
        and (
          a.seq = t.seq
          or (
            t.name = 'emergency'
            and a.kind = 'emergency'
            and a.seq < t.seq
            and a.household_id = (select d.household_id from public.devices d where d.device_id = p_device_id)
          )
        )
      order by a.seq desc
      limit 1
    ) a on true
  ),
  latest_voice as (
    -- 기기의 지금 가구의 가장 큰 음성 버전
    select v.version, v.storage_path
    from public.devices d
    join public.voice_messages v on v.household_id = d.household_id
    where d.device_id = p_device_id
    order by v.version desc
    limit 1
  )
  select jsonb_build_object(
    'alerts', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'seq', x.seq,
            'alert_id', x.alert_id,
            'notified', x.alert_id is not null and exists (
              select 1
              from public.household_members hm
              join public.members m on m.id = hm.member_id
              where hm.household_id = x.household_id
                and m.role = 'guardian'
            )
          )
          order by x.seq
        )
        from resolved x
        where x.reported
      ),
      '[]'::jsonb
    ),
    'commands', coalesce(
      (
        select jsonb_agg(jsonb_build_object('type', 'alert_closed', 'boot_id', p_boot_id, 'seq', x.seq))
        from resolved x
        where x.latest
          and x.name in ('emergency', 'check_no_response')
          and x.state = 'closed'
      ),
      '[]'::jsonb
    ),
    'voice', (
      select jsonb_build_object('version', lv.version, 'path', lv.storage_path)
      from latest_voice lv
      where p_voice_version is not null
        and lv.version > p_voice_version
    )
  )
$$;

-- 수신 함수(service_role)만 부른다. 앱(anon·authenticated)에는 열지 않는다.
revoke all on function public.ingest_response(text, bigint, bigint[], integer) from public, anon, authenticated;
grant execute on function public.ingest_response(text, bigint, bigint[], integer) to service_role;
