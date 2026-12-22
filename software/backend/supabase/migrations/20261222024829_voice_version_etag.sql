-- 가족 음성 번호를 모든 가구가 함께 쓰는 번호로 바꾼다 (2026.12.22 결정, ETag 방식).
-- 규칙은 software/backend/docs/I2_응답_제안.md 5절이다.
-- 앞의 규칙(20261221052322_b8_voice.sql)은 번호를 가구마다 1부터 세고, 기기 번호보다 큰 번호가 있을 때만 음성을 줬다.
-- 그래서 기기를 다른 가구로 옮기면(B9 move_device, 다시 등록) 새 가구의 음성을 받지 못하거나 앞 가구의 음성이 기기에 남았다.
-- 1. 번호(시퀀스) private.voice_version_seq와 이미 있는 행의 번호
-- 2. 번호의 고유 조건을 가구별에서 전체로
-- 3. add_voice_message: 그 번호를 쓴다. 인자·이름·오류는 그대로다 (I3 8절)
-- 4. ingest_response: 기기 번호가 가구의 지금 음성 번호와 같은지만 본다

-- 1. 번호. 1부터 커지고 integer 범위(2147483647)를 넘으면 오류다 (돌아가지 않는다).
--    0은 "펌웨어 내장 음성만"이라는 뜻으로 남긴다.
create sequence private.voice_version_seq as integer minvalue 1 no cycle;

-- 이미 있는 행: 가구끼리 번호가 겹치면 모두 새로 매긴다. 지금 펌웨어는 번호를 저장하지 않으므로 바꿔도 된다.
-- 새 번호는 지금 가장 큰 번호 뒤에 잇고, (앞 번호, 가구) 순서로 매겨 한 가구 안의 순서를 지킨다.
-- 겹치지 않으면 그대로 둔다.
with renumbered as (
  select
    v.household_id,
    v.version,
    (select max(m.version) from public.voice_messages m)
      + row_number() over (order by v.version, v.household_id) as new_version
  from public.voice_messages v
)
update public.voice_messages v
set version = r.new_version
from renumbered r
where v.household_id = r.household_id
  and v.version = r.version
  and exists (
    select 1
    from public.voice_messages a
    join public.voice_messages b on b.version = a.version and b.household_id <> a.household_id
  );

-- 다음 번호가 지금 가장 큰 번호보다 크게 한다. 행이 없으면 1부터다.
select pg_catalog.setval('private.voice_version_seq', m.version)
from (select max(v.version) as version from public.voice_messages v) m
where m.version is not null;


-- 2. 고유 조건: (가구, 번호)에서 번호 하나로. 가구의 지금 음성(가장 큰 번호)을 찾는 색인을 따로 둔다.
alter table public.voice_messages
  drop constraint voice_messages_pkey,
  add constraint voice_messages_pkey primary key (version);

create index voice_messages_household_version_idx on public.voice_messages (household_id, version desc);


-- 3. add_voice_message (I3 8절). 20261221052322_b8_voice.sql의 정의에서 번호를 받는 곳만 바꿨다.
-- 오류 키: not_guardian (그 가구의 보호자가 아님. 담당자, 다른 가구 보호자, members 행 없음 포함),
--          invalid_path (경로가 <p_household_id>/<uuid>.wav가 아니거나 voice 버킷에 파일이 없음),
--          invalid_input (p_duration_ms가 1~20000 밖)
-- 새 행의 번호는 모든 가구가 함께 쓰는 번호의 다음 값이다. 한 가구 안에서 1, 2, 3으로 이어지지 않을 수 있다.
-- 가구 행을 잠근 뒤에 번호를 받는다. 같은 가구에 동시에 올려도 나중에 저장된 음성의 번호가 더 크다.
-- 같은 경로로 다시 부르면 (앱의 재시도) 새 번호를 만들지 않고 그 행을 돌려준다.
create or replace function private.add_voice_message(p_household_id uuid, p_storage_path text, p_duration_ms integer)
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
  values (
    p_household_id,
    pg_catalog.nextval('private.voice_version_seq'::pg_catalog.regclass),
    p_storage_path,
    caller,
    p_duration_ms
  )
  returning * into result;
  return result;
end;
$$;


-- 4. ingest_response. 20261221052322_b8_voice.sql의 정의에서 voice만 바꿨다. alerts·commands의 규칙은 그대로다.
--    인자와 권한(service_role 전용)은 바뀌지 않는다.
--
-- I2 서버 → 기기 응답. 수신 함수가 기록을 넣은 뒤 같은 요청에서 부른다 (service_role 전용).
-- 규칙은 software/backend/docs/I2_응답_제안.md 2~5절이다. 응답은 기록을 넣은 뒤의 DB 상태로 만든다.
-- 같은 묶음을 다시 보내면 같은 결과가 나온다 (알림은 B3 트리거가 한 번만 만든다).
--
-- 돌려주는 값: { "alerts": [...], "commands": [...], "voice": {...} 또는 null }
--   alerts   : 이 묶음(p_seqs)에 있는 emergency·check_no_response·temp_high·temp_low 기록마다
--              { seq, alert_id, notified }. 다시 보낸 기록도 넣는다. seq 순서
--   commands : 지금 부팅(p_boot_id)의 가장 나중 알림 상태 기록(emergency·check_no_response·check_ok_late·alert_closed)이
--              emergency·check_no_response이고 그 알림이 닫혔으면 { type: "alert_closed", boot_id, seq }
--   voice    : 기기가 보낸 voice_version(p_voice_version)이 기기의 지금 가구의 지금 음성 번호와 같은지만 본다.
--              크고 작음은 보지 않는다. 가구의 지금 음성 번호는 그 가구의 가장 큰 번호이고, 음성이 없으면 0이다.
--              같으면 null. 다르고 가구에 음성이 있으면 지금 음성의 { version, path }.
--              다르고 가구에 음성이 없으면 { version: 0, path: null } (내장 음성으로 돌아가라는 뜻. 옮긴 기기에
--              앞 가구의 음성이 남지 않게 한다). path는 voice 버킷 안의 경로이고, 수신 함수가 서명 주소로 바꾼다.
--              voice_version을 보내지 않았거나(지금 펌웨어) 0보다 작거나, 가구에 등록되지 않은 기기면 null
--
-- 기록의 알림: 그 기록으로 만든 알림(device_id, boot_id, seq가 같은 알림).
--   없으면 emergency 기록은 합쳐진 알림이다. 같은 부팅에서 그 기록보다 앞에 만든, 기기의 지금 가구의
--   가장 나중 비상 알림이다 (B3 트리거의 비상 합치기). 기기가 가구에 등록되지 않았으면 없다 (alert_id null).
-- notified: 알림이 있고, 그 알림 가구에 보호자(members.role = 'guardian')가 1명 이상 있다.
--   푸시(B6) 성공은 넣지 않는다. 기기의 응답 제한 시간(연결 8초, 응답 10초) 안에 끝난다고 장담할 수 없다.
-- 알림의 상태는 state만 읽는다. 트리거(records_create_alert)와 알림 처리 함수는 바꾸지 않는다.
create or replace function public.ingest_response(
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
  current_voice as (
    -- 기기의 지금 가구의 지금 음성 (가장 큰 번호). 음성이 없으면 번호 0, 경로 null이다.
    -- 가구에 등록되지 않은 기기는 행이 없다.
    select coalesce(lv.version, 0) as version, lv.storage_path
    from public.devices d
    left join lateral (
      select v.version, v.storage_path
      from public.voice_messages v
      where v.household_id = d.household_id
      order by v.version desc
      limit 1
    ) lv on true
    where d.device_id = p_device_id
      and d.household_id is not null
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
      select jsonb_build_object('version', cv.version, 'path', cv.storage_path)
      from current_voice cv
      where p_voice_version >= 0
        and cv.version <> p_voice_version
    )
  )
$$;
