-- 생활 시간 설정 (B14, 2026-12-25 팀장 결정). 설계와 흐름은 software/backend/docs/B14_생활_시간_설정.md다.
-- 어르신마다 생활이 달라 가구마다 세 가지를 정한다. 보호자 앱(F14)과 기관 대시보드(F15)에서 바꾸고, 기기(H14)는 I2 응답으로 받는다.
--   주무시는 시간 (night_from~night_to, 한국 시간, 10분 단위, 자정을 넘을 수 있음, 길이 3~14시간. 기본 22:00~07:00)
--   확인 시작 시간 (idle_limit_min: 240·360·480·720분. 기본 480)
--   밤 길이 + 확인 시작은 24시간보다 짧아야 한다. 기기는 밤이 끝날 때부터 무동작을 새로 세고 밤에는 확인하지 않으므로,
--   같거나 길면 무응답 확인이 시작되지 않는다 (밤 12시간 이상 + 확인 12시간, 2026-12-28)
--   외출·부재 (away_until: 끝 시각, 지금부터 30일 안. 없으면 집에 계심)
-- 1. 표 household_settings, 바뀐 기록 household_settings_changes와 읽기 정책
-- 2. 기본값을 채운 실제 값: private.household_settings_of, 뷰 household_settings_effective
-- 3. update_household_settings: 그 가구의 보호자·담당자가 바꾼다 (앱 RPC)
-- 4. ingest_response: I2 응답에 settings를 늘 넣는다 (기기 응답 약속 변경, 팀장 승인)
-- 5. refresh_device_status: 부재 중에는 연결 끊김(B5) 알림을 만들지도 올리지도 않고, 부재가 끝나면 끝난 시각부터 다시 센다


-- 1. 표
-- 가구당 한 행. 행이 없으면 기본값이다 (2절). 앱은 읽기만 하고, 쓰기는 update_household_settings로만 한다.
-- 기본값은 2절의 private.household_settings_of와 같게 둔다 (b14 시험이 둘을 맞춰 본다).
-- 시각은 한국 시간의 벽시계 시각이다 (time, 시간대 없음). 기기는 0시부터의 분으로 받는다 (4절).
-- away_until 범위는 저장한 때(updated_at) 기준이다. 지난 값은 그대로 남지만 "부재 아님"으로 읽는다 (2절).
-- updated_by: 바꾼 사람을 지워도(auth.users 삭제 → members 삭제) 설정은 남기고 사람만 비운다.
create table public.household_settings (
  household_id uuid primary key references public.households (id) on delete cascade,
  night_from time not null default '22:00',
  night_to time not null default '07:00',
  idle_limit_min smallint not null default 480 check (idle_limit_min in (240, 360, 480, 720)),
  away_until timestamptz,
  -- 마지막 부재가 실제로 끝난 시각 (끝 시각이 지남 또는 앱에서 일찍 끝냄). 연결 끊김은 이때부터 다시 센다 (5절, 2026-12-27 팀장 결정).
  -- update_household_settings만 쓴다. 앱·기기에는 주지 않는다.
  away_ended_at timestamptz,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.members (id) on delete set null,
  -- 10분 단위 (초·마이크로초 없음). time은 24:00도 받으므로 막는다.
  constraint household_settings_night_step check (
    night_from < time '24:00'
    and night_to < time '24:00'
    and extract(epoch from night_from) % 600 = 0
    and extract(epoch from night_to) % 600 = 0
  ),
  -- 밤 길이 3~14시간. 끝이 시작보다 이르면 자정을 넘긴 것으로 센다 (22:00~07:00은 9시간). 같으면 0시간이라 거절한다.
  constraint household_settings_night_length check (
    (extract(epoch from night_to) - extract(epoch from night_from) + 86400) % 86400 between 10800 and 50400
  ),
  -- 깨어 있는 시간(24시간 - 밤) 안에 확인 시작이 와야 한다. 기기(H14)는 밤이 끝날 때 무동작을 0부터 다시 세고
  -- 밤에는 확인하지 않는다. 같으면 확인할 때와 밤이 시작하는 때가 겹쳐 시작되지 않을 수 있어 거절한다.
  constraint household_settings_idle_fits_day check (
    (extract(epoch from night_to) - extract(epoch from night_from) + 86400) % 86400 + idle_limit_min * 60 < 86400
  ),
  constraint household_settings_away_range check (
    away_until is null or (away_until > updated_at and away_until <= updated_at + interval '30 days')
  )
);

create index household_settings_updated_by_idx on public.household_settings (updated_by);

-- 바뀐 기록. 값이 실제로 바뀐 호출마다 한 행 (같은 값으로 다시 부르면 남기지 않는다).
-- before_values·after_values: { night_from, night_to, idle_limit_min, away_until } (2절의 실제 값. 행이 없었으면 기본값)
create table public.household_settings_changes (
  id bigint generated always as identity primary key,
  household_id uuid not null references public.households (id) on delete cascade,
  changed_by uuid references public.members (id) on delete set null,
  changed_at timestamptz not null default now(),
  before_values jsonb not null,
  after_values jsonb not null
);

create index household_settings_changes_household_changed_idx
on public.household_settings_changes (household_id, changed_at desc);
create index household_settings_changes_changed_by_idx on public.household_settings_changes (changed_by);

alter table public.household_settings enable row level security;
alter table public.household_settings_changes enable row level security;
revoke all on table public.household_settings, public.household_settings_changes
from public, anon, authenticated, service_role;
revoke all on sequence public.household_settings_changes_id_seq from public, anon, authenticated;
grant select on table public.household_settings, public.household_settings_changes to authenticated;
grant select, insert, update, delete on table public.household_settings, public.household_settings_changes to service_role;

-- 그 가구의 구성원(보호자·배정된 담당자)이 읽는다. 다른 가구는 0행이다.
create policy "members read settings of their households"
on public.household_settings for select to authenticated
using (household_id in (select private.member_household_ids()));

create policy "members read settings changes of their households"
on public.household_settings_changes for select to authenticated
using (household_id in (select private.member_household_ids()));


-- 2. 실제 값 (행이 없으면 기본값). 늘 한 행을 돌려준다. 가구 ID가 null이거나 없는 가구여도 기본값이다.
-- away_until은 지금보다 뒤일 때만 준다 (지난 부재는 null). updated_at·updated_by는 행이 없으면 null이다.
-- security invoker라 부르는 역할의 권한과 RLS로 household_settings를 읽는다.
--   앱(authenticated)은 자기 가구의 행만 보이므로, 남의 가구 ID를 넣으면 기본값만 나온다.
--   수신 함수(service_role)와 예약 작업·definer 함수(postgres)는 모든 가구를 읽는다.
create function private.household_settings_of(p_household_id uuid)
returns table (
  night_from time,
  night_to time,
  idle_limit_min smallint,
  away_until timestamptz,
  updated_at timestamptz,
  updated_by uuid
)
language sql
stable
set search_path = ''
as $$
  select
    coalesce(s.night_from, time '22:00'),
    coalesce(s.night_to, time '07:00'),
    coalesce(s.idle_limit_min, 480::smallint),
    case when s.away_until > pg_catalog.now() then s.away_until end,
    s.updated_at,
    s.updated_by
  from (select p_household_id as household_id) x
  left join public.household_settings s on s.household_id = x.household_id
$$;

revoke all on function private.household_settings_of(uuid) from public;
grant execute on function private.household_settings_of(uuid) to authenticated, service_role;

-- 앱·대시보드가 읽는 실제 값. 가구마다 한 행이고, 가구 RLS로 자기 가구(담당자는 배정된 가구)만 보인다.
-- 열은 update_household_settings가 돌려주는 jsonb의 키와 같다.
create view public.household_settings_effective
with (security_invoker = on)
as
select
  h.id as household_id,
  e.night_from,
  e.night_to,
  e.idle_limit_min,
  e.away_until,
  e.updated_at,
  e.updated_by
from public.households h
cross join lateral private.household_settings_of(h.id) e;

revoke all on table public.household_settings_effective from public, anon, authenticated, service_role;
grant select on table public.household_settings_effective to authenticated, service_role;


-- 3. update_household_settings
-- 오류 키: not_member (그 가구의 보호자·담당자가 아님. household_members에 연결되지 않은 사용자, 다른 가구, members 행 없음 포함),
--          invalid_input (값이 null, 시각이 10분 단위가 아님, 밤 길이가 3~14시간 밖, 확인 시작이 240·360·480·720이 아님,
--                         부재 끝이 지금부터 30일보다 뒤)
-- 담당자는 운영자가 household_members에 넣은 가구(배정된 가구)만 바꾼다 (B9 운영 4절). 보호자와 같은 표로 확인한다.
-- p_away_until: null이면 부재 없음. 초 아래는 버리고, 지금이거나 지난 시각이면 null로 저장한다.
-- 저장 전 실제 값(2절)과 다를 때만 저장하고 바뀐 기록을 남긴다. 같으면 아무것도 바꾸지 않는다 (앱의 재시도).
-- 돌려주는 값: 저장 뒤 실제 값 { household_id, night_from, night_to, idle_limit_min, away_until, updated_at, updated_by }
--   (household_settings_effective의 한 행과 같다)
create function private.update_household_settings(
  p_household_id uuid,
  p_night_from time,
  p_night_to time,
  p_idle_limit_min integer,
  p_away_until timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  away timestamptz := pg_catalog.date_trunc('second', p_away_until);
  old_away timestamptz;
  old_ended timestamptz;
  ended timestamptz;
  before_values jsonb;
  after_values jsonb;
  result jsonb;
begin
  if not exists (
    select 1
    from public.household_members hm
    join public.members m on m.id = hm.member_id
    where hm.member_id = caller
      and hm.household_id = p_household_id
      and m.role in ('guardian', 'staff')
  ) then
    raise exception 'not_member' using errcode = 'P0001';
  end if;

  if away <= pg_catalog.now() then
    away := null;
  end if;

  if p_night_from is null or p_night_to is null or p_idle_limit_min is null
    or p_night_from >= time '24:00' or p_night_to >= time '24:00'
    or extract(epoch from p_night_from) % 600 <> 0
    or extract(epoch from p_night_to) % 600 <> 0
    or (extract(epoch from p_night_to) - extract(epoch from p_night_from) + 86400) % 86400 not between 10800 and 50400
    or p_idle_limit_min not in (240, 360, 480, 720)
    -- 밤 길이 + 확인 시작이 24시간 이상이면 무응답 확인이 시작되지 않는다 (1절 household_settings_idle_fits_day)
    or (extract(epoch from p_night_to) - extract(epoch from p_night_from) + 86400) % 86400 + p_idle_limit_min * 60 >= 86400
    or away > pg_catalog.now() + interval '30 days' then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  -- 같은 가구를 동시에 바꾸면 차례로 한다. 바뀐 기록의 "전" 값이 앞 호출의 "뒤" 값과 이어진다.
  perform 1 from public.households h where h.id = p_household_id for update;

  select pg_catalog.jsonb_build_object(
    'night_from', e.night_from, 'night_to', e.night_to, 'idle_limit_min', e.idle_limit_min, 'away_until', e.away_until
  )
  into before_values
  from private.household_settings_of(p_household_id) e;

  after_values := pg_catalog.jsonb_build_object(
    'night_from', p_night_from, 'night_to', p_night_to, 'idle_limit_min', p_idle_limit_min, 'away_until', away
  );

  -- 부재가 끝난 시각을 남긴다. 저장하면 away_until을 덮으므로 그 전에 정한다.
  --   이미 끝난 부재(끝 시각이 지남): 그 끝 시각
  --   진행 중인 부재를 없앰(null 또는 지난 시각): 지금 (앱의 "집에 오셨어요")
  --   진행 중인 부재의 끝만 바꿈: 아직 부재 중이므로 그대로
  select hs.away_until, hs.away_ended_at into old_away, old_ended
  from public.household_settings hs where hs.household_id = p_household_id;
  ended := case
    when old_away is null then old_ended
    when old_away <= pg_catalog.now() then greatest(old_ended, old_away)
    when away is null then pg_catalog.now()
    else old_ended
  end;

  if before_values is distinct from after_values then
    insert into public.household_settings (
      household_id, night_from, night_to, idle_limit_min, away_until, away_ended_at, updated_at, updated_by
    )
    values (p_household_id, p_night_from, p_night_to, p_idle_limit_min, away, ended, pg_catalog.now(), caller)
    on conflict (household_id) do update set
      night_from = excluded.night_from,
      night_to = excluded.night_to,
      idle_limit_min = excluded.idle_limit_min,
      away_until = excluded.away_until,
      away_ended_at = excluded.away_ended_at,
      updated_at = excluded.updated_at,
      updated_by = excluded.updated_by;

    insert into public.household_settings_changes (household_id, changed_by, before_values, after_values)
    values (p_household_id, caller, before_values, after_values);
  end if;

  select pg_catalog.jsonb_build_object(
    'household_id', p_household_id,
    'night_from', e.night_from,
    'night_to', e.night_to,
    'idle_limit_min', e.idle_limit_min,
    'away_until', e.away_until,
    'updated_at', e.updated_at,
    'updated_by', e.updated_by
  )
  into result
  from private.household_settings_of(p_household_id) e;
  return result;
end;
$$;

revoke all on function private.update_household_settings(uuid, time, time, integer, timestamptz) from public;
grant execute on function private.update_household_settings(uuid, time, time, integer, timestamptz) to authenticated;

-- 앱·대시보드가 부르는 함수 (supabase.rpc). 다섯 값을 모두 보낸다 (부재를 끝낼 때는 p_away_until에 null).
create function public.update_household_settings(
  p_household_id uuid,
  p_night_from time,
  p_night_to time,
  p_idle_limit_min integer,
  p_away_until timestamptz
)
returns jsonb
language sql
security invoker
set search_path = ''
as $$
  select private.update_household_settings(p_household_id, p_night_from, p_night_to, p_idle_limit_min, p_away_until)
$$;

revoke all on function public.update_household_settings(uuid, time, time, integer, timestamptz) from public, anon, authenticated;
grant execute on function public.update_household_settings(uuid, time, time, integer, timestamptz) to authenticated;


-- 4. ingest_response. 20261222024829_voice_version_etag.sql의 정의에 settings만 더했다. alerts·commands·voice의 규칙은 그대로다.
--    인자와 권한(service_role 전용)은 바뀌지 않는다. 기기 응답 약속(I2)에 칸이 하나 는다 (2026-12-25 팀장 승인).
--
-- I2 서버 → 기기 응답. 수신 함수가 기록을 넣은 뒤 같은 요청에서 부른다 (service_role 전용).
-- 규칙은 software/backend/docs/I2_응답_제안.md 2~5절·9절이다. 응답은 기록을 넣은 뒤의 DB 상태로 만든다.
-- 같은 묶음을 다시 보내면 같은 결과가 나온다 (알림은 B3 트리거가 한 번만 만든다).
--
-- 돌려주는 값: { "alerts": [...], "commands": [...], "voice": {...} 또는 null, "settings": {...} }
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
--   settings : 기기의 지금 가구(devices.household_id)의 생활 시간 설정 (B14). 늘 넣는다. 가구가 없거나 설정 행이 없으면 기본값.
--              { night_from_min, night_to_min, idle_limit_min, away_until }. night_*_min은 한국 시간 0시부터의 분(0~1430),
--              away_until은 부재 끝 시각의 유닉스 초(정수)이고 부재가 아니거나 끝났으면 null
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
    ),
    'settings', (
      -- 기기의 지금 가구(devices.household_id)의 생활 시간 설정 (B14). 가구가 없거나 행이 없으면 기본값이다.
      -- night_*_min은 한국 시간 0시부터의 분, away_until은 지금보다 뒤일 때만 유닉스 초(정수), 아니면 null
      select jsonb_build_object(
        'night_from_min', (extract(epoch from e.night_from) / 60)::integer,
        'night_to_min', (extract(epoch from e.night_to) / 60)::integer,
        'idle_limit_min', e.idle_limit_min,
        'away_until', floor(extract(epoch from e.away_until))::bigint
      )
      from private.household_settings_of(
        (select d.household_id from public.devices d where d.device_id = p_device_id)
      ) e
    )
  )
$$;


-- 5. refresh_device_status. 20261217050100_b5_device_status.sql의 정의에서 5·6번(offline 알림 만들기와 기관 단계 올리기)의
--    끊긴 시간을 "마지막 수신·배정 시작·부재 끝 중 가장 늦은 때"부터 센다. 나머지(기기 상태, 끊긴 구간, 다시 연결)는 그대로다.
--    부재 중이면 away_until이 지금보다 뒤라 1시간·6시간이 차지 않으므로 알림을 만들지도 올리지도 않는다.
--    부재가 끝나면(away_until이 지남, 또는 일찍 끝내 away_ended_at이 남음) 끝난 시각부터 1시간·6시간을 센다 (2026-12-27 팀장 결정).
--    부재 중에도 device_status와 device_offline_spans는 그대로 계산하므로 가구 상태(household_status)는 offline으로 보인다.
create or replace function private.refresh_device_status()
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_activity_at timestamptz;
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('private.refresh_device_status'));

  -- A1 예약 작업이 마지막으로 성공한 시각 (I3 4절 activity_at). 실행 기록이 없으면(7일 정리 뒤 등) 이전 값을 둔다.
  -- A1의 스키마와 예약 작업 정의는 바꾸지 않는다.
  select d.end_time
  into v_activity_at
  from cron.job_run_details d
  where d.jobid in (select j.jobid from cron.job j where j.jobname = 'a1-refresh-hourly-activity')
    and d.status = 'succeeded'
  order by d.runid desc
  limit 1;

  -- 1. 기기 상태
  with current_device as (
    -- 기기, 지금 배정(valid_to가 빈 구간), 마지막으로 받은 기록(받은 시각이 같으면 seq가 큰 것)
    select d.device_id, a.household_id, a.valid_from, l.received_at, l.boot_id, l.fw, l.test_mode
    from public.devices d
    left join public.device_assignments a on a.device_id = d.device_id and a.valid_to is null
    left join lateral (
      select r.received_at, r.boot_id, r.fw, r.test_mode
      from public.records r
      where r.device_id = d.device_id
      order by r.received_at desc, r.seq desc
      limit 1
    ) l on true
  ),
  checking as (
    -- 지금 부팅에서 마지막 상태 기록. check_started이고 지금 배정 뒤에 생겼으면 확인 중이다.
    select c.device_id, k.seq,
      case when k.name = 'check_started' and k.at >= c.valid_from then k.at end as started_at
    from current_device c
    cross join lateral (
      select r.name, r.seq, coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) as at
      from public.records r
      where r.device_id = c.device_id
        and r.boot_id = c.boot_id
        and r.type = 'event'
        and r.name in ('check_started', 'check_ok', 'check_ok_late', 'check_no_response', 'button', 'emergency', 'alert_closed')
      order by r.seq desc
      limit 1
    ) k
    where c.household_id is not null
  ),
  sensor as (
    -- 마지막 env 뒤에 온 sht31_error 가운데 첫 기록 (I3 4절 "센서 오류"). 앞뒤는 받은 시각, 같으면 seq로 정한다.
    -- 지금 배정 뒤에 생긴 기록만 본다. 시험 모드 기록도 넣는다.
    select c.device_id, e.at
    from current_device c
    left join lateral (
      select r.received_at, r.seq
      from public.records r
      where r.device_id = c.device_id
        and r.received_at >= c.valid_from - interval '5 minutes'
        and r.type = 'env'
        and coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) >= c.valid_from
      order by r.received_at desc, r.seq desc
      limit 1
    ) v on true
    cross join lateral (
      select coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) as at
      from public.records r
      where r.device_id = c.device_id
        and r.received_at >= coalesce(v.received_at, c.valid_from - interval '5 minutes')
        and (v.received_at is null or (r.received_at, r.seq) > (v.received_at, v.seq))
        and r.type = 'event'
        and r.name = 'sht31_error'
        and coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at) >= c.valid_from
      order by r.received_at, r.seq
      limit 1
    ) e
    where c.household_id is not null
  )
  insert into public.device_status as s (
    device_id, household_id, last_seen_at, last_motion_at, temp_c, humidity, env_at, env_simulated,
    sensor_error_at, check_started_at, ask_times, fw, test_mode, updated_at, activity_at
  )
  select c.device_id, c.household_id, c.received_at, m.at, e.temp_c, e.humidity, e.at, e.simulated,
    se.at, k.started_at,
    case when k.started_at is null then '{}'::timestamptz[] else array(
      select coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at)
      from public.records r
      where r.device_id = c.device_id
        and r.boot_id = c.boot_id
        and r.seq > k.seq
        and r.type = 'event'
        and r.name = 'check_ask'
      order by r.seq
    ) end,
    c.fw, c.test_mode, pg_catalog.now(), v_activity_at
  from current_device c
  left join lateral private.latest_device_record(c.device_id, 'motion', c.valid_from) m on c.household_id is not null
  left join lateral private.latest_device_record(c.device_id, 'env', c.valid_from) e on c.household_id is not null
  left join checking k on k.device_id = c.device_id
  left join sensor se on se.device_id = c.device_id
  on conflict (device_id) do update set
    household_id = excluded.household_id,
    last_seen_at = excluded.last_seen_at,
    last_motion_at = excluded.last_motion_at,
    temp_c = excluded.temp_c,
    humidity = excluded.humidity,
    env_at = excluded.env_at,
    env_simulated = excluded.env_simulated,
    sensor_error_at = excluded.sensor_error_at,
    check_started_at = excluded.check_started_at,
    ask_times = excluded.ask_times,
    fw = excluded.fw,
    test_mode = excluded.test_mode,
    updated_at = excluded.updated_at,
    activity_at = coalesce(excluded.activity_at, s.activity_at);

  -- 2. 끊긴 구간 닫기: 구간 시작 뒤에 받은 첫 기록의 받은 시각, 또는 구간의 배정이 끝난 시각 가운데 이른 것.
  --    다시 연결된 뒤 큐에서 온 기록의 발생 시각은 보지 않는다 (받은 시각 기준).
  update public.device_offline_spans p
  set ended_at = x.ended_at
  from (
    select o.id, least(
      (
        select pg_catalog.min(r.received_at)
        from public.records r
        where r.device_id = o.device_id
          and r.received_at > o.started_at
      ),
      (
        select a.valid_to
        from public.device_assignments a
        where a.device_id = o.device_id
          and a.household_id = o.household_id
          and a.valid_from <= o.started_at
          and a.valid_to is not null
          and o.started_at <= a.valid_to
        order by a.valid_from desc
        limit 1
      )
    ) as ended_at
    from public.device_offline_spans o
    where o.ended_at is null
  ) x
  where p.id = x.id
    and x.ended_at is not null;

  -- 3. 끊긴 구간 열기 (10분). 지금 배정이 없거나 기록을 한 번도 받지 않은 기기는 열지 않는다.
  insert into public.device_offline_spans (device_id, household_id, started_at, test_mode)
  select s.device_id, s.household_id, greatest(s.last_seen_at, a.valid_from), s.test_mode
  from public.device_status s
  join public.device_assignments a on a.device_id = s.device_id and a.valid_to is null
  where s.household_id is not null
    and s.last_seen_at is not null
    and greatest(s.last_seen_at, a.valid_from) < pg_catalog.now() - interval '10 minutes'
  on conflict (device_id) where ended_at is null do nothing;

  -- 4. 다시 연결. 끊기기 전 마지막 수신(occurred_at) 뒤에 기록을 받은 offline 알림.
  with candidate as (
    select al.id, al.state, al.stage, al.created_at,
      (
        select pg_catalog.min(r.received_at)
        from public.records r
        where r.device_id = al.device_id
          and r.received_at > al.occurred_at
      ) as reconnected_at
    from public.alerts al
    where al.kind = 'offline'
      and al.device_id is not null
      and al.occurred_at is not null
      and (
        al.state <> 'closed'
        or al.id = (
          select l.id
          from public.alerts l
          where l.kind = 'offline'
            and l.device_id = al.device_id
          order by l.created_at desc, l.alert_no desc
          limit 1
        )
      )
      and not exists (
        select 1 from public.alert_actions x where x.alert_id = al.id and x.type = 'reconnected'
      )
  ),
  reconnected as (
    select c.* from candidate c where c.reconnected_at is not null
  ),
  logged as (
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select c.id, 'system', 'reconnected', greatest(c.reconnected_at, c.created_at)
    from reconnected c
  ),
  closed as (
    -- closed_at은 created_at보다 이르면 안 된다 (B3와 같은 방어).
    update public.alerts al
    set state = 'closed', closed_at = greatest(pg_catalog.now(), al.created_at), close_reason = 'device_issue'
    from reconnected c
    where al.id = c.id
      and c.state = 'open'
      and c.stage = 'guardian'
    returning al.id
  )
  insert into public.alert_actions (alert_id, actor, type, created_at)
  select c.id, 'system', 'closed', pg_catalog.clock_timestamp()
  from closed c;

  -- 5. 끊긴 지 1시간: 보호자 단계 offline 알림. 가구가 외출·부재 중이면 만들지 않는다 (B14).
  --    greatest는 null을 건너뛴다. 설정 행이 없거나 부재를 쓴 적이 없으면 지금까지와 같다.
  --    알림을 만들지 않으므로 보호자 푸시(B6 트리거)도 가지 않는다. 부재가 끝나고 1시간 뒤에도 끊겨 있으면 그때 만든다.
  insert into public.alerts (household_id, kind, stage, test_mode, device_id, occurred_at, last_motion_at, check_started_at)
  select s.household_id, 'offline', 'guardian', s.test_mode, s.device_id, s.last_seen_at, s.last_motion_at, s.check_started_at
  from public.device_status s
  join public.device_assignments a on a.device_id = s.device_id and a.valid_to is null
  left join public.household_settings hs on hs.household_id = s.household_id
  where s.household_id is not null
    and s.last_seen_at is not null
    and greatest(s.last_seen_at, a.valid_from, hs.away_until, hs.away_ended_at) < pg_catalog.now() - interval '1 hour'
  on conflict (device_id, household_id, occurred_at) where kind = 'offline' do nothing;

  -- 6. 끊긴 지 6시간: 기관 단계로 올린다. 30분 올림(B4)은 offline 알림에 쓰지 않는다.
  --    외출·부재 중인 가구는 올리지 않는다 (B14). 부재 전에 만든 보호자 단계 알림도 부재가 끝나고 6시간이 될 때까지 그대로 둔다.
  with escalated as (
    update public.alerts al
    set stage = 'agency'
    from public.device_status s
    join public.device_assignments a on a.device_id = s.device_id and a.valid_to is null
    left join public.household_settings hs on hs.household_id = s.household_id
    where al.kind = 'offline'
      and al.stage = 'guardian'
      and al.state <> 'closed'
      and al.device_id = s.device_id
      and al.household_id = s.household_id
      and al.occurred_at = s.last_seen_at
      and greatest(s.last_seen_at, a.valid_from, hs.away_until, hs.away_ended_at) < pg_catalog.now() - interval '6 hours'
    returning al.id
  )
  insert into public.alert_actions (alert_id, actor, type, created_at)
  select e.id, 'system', 'notified_agency', pg_catalog.clock_timestamp()
  from escalated e;
end;
$$;
