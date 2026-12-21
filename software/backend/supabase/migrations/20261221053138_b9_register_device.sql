-- B9 QR 기기 등록 (I3 제안 6절 register_device·"QR 등록 코드 (B9)", 10절 19~21번).
-- 1. devices에 등록 코드 해시와 사용 시각을 더한다
-- 2. register_device: 보호자가 QR의 기기 ID와 등록 코드로 가구를 만들고 기기를 연결한다 (앱 RPC)
-- 3. 운영자 함수: 기기 추가(토큰·등록 코드를 함께 만든다), 등록 코드 다시 만들기, 기기 이동
-- 운영자 결정 (2026-12-21, 구승민. I3 10절 20번): 시범 운영 동안 운영자는 클라우드 관리자 노정운이다.
-- 운영 작업은 SQL Editor에서 관리자 권한으로만 부르는 함수로 한다. 운영자 함수는 private에 두고
-- service_role(과 소유자 postgres)만 실행한다. 절차는 software/backend/docs/B9_기기_등록_운영.md에 있다.

create extension if not exists pgcrypto with schema extensions;


-- 1. 등록 코드
-- 원래 코드는 저장하지 않고 SHA-256 해시(16진수)만 둔다. 코드는 80비트 무작위라 소금 없는 해시로 충분하다.
-- claim_code_used_at이 있으면 그 코드는 무효다 (한 번만 쓴다). 새 코드를 만들면 다시 비운다.
-- 앱(authenticated)에는 이 열을 열지 않는다 (B2 열 권한: device_id, household_id, created_at만).
alter table public.devices
  add column claim_code_hash text check (claim_code_hash ~ '^[0-9a-f]{64}$'),
  add column claim_code_used_at timestamptz;


-- 2. 도우미

-- 등록 코드 16자. 헷갈리는 글자(0·1·I·O)를 뺀 32글자에서 고르므로 한 글자가 5비트, 모두 80비트다.
-- 256이 32의 배수라 바이트를 32로 나눈 나머지도 고르게 나온다.
create function private.new_claim_code()
returns text
language sql
volatile
set search_path = ''
as $$
  select pg_catalog.string_agg(
    pg_catalog.substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (pg_catalog.get_byte(b.bytes, i) % 32) + 1, 1),
    '' order by i)
  from (select extensions.gen_random_bytes(16) as bytes) b
  cross join pg_catalog.generate_series(0, 15) as i
$$;

-- 입력한 코드를 맞춘다: 공백과 '-'를 빼고 대문자로. 라벨에 4자씩 끊어 인쇄해도 그대로 넣을 수 있다.
create function private.claim_code_hash(p_claim_code text)
returns text
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.encode(
    pg_catalog.sha256(pg_catalog.convert_to(
      pg_catalog.upper(pg_catalog.regexp_replace(coalesce(p_claim_code, ''), '[[:space:]-]', '', 'g')),
      'UTF8')),
    'hex')
$$;

-- 기기 토큰 해시. 수신 함수(functions/ingest)의 sha256과 같은 16진수 소문자다.
create function private.device_token_hash(p_token text)
returns text
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(p_token, 'UTF8')), 'hex')
$$;

create function private.claim_qr(p_device_id text, p_claim_code text)
returns text
language sql
immutable
set search_path = ''
as $$ select 'anbu-light://device/' || p_device_id || '?c=' || p_claim_code $$;

revoke all on function private.new_claim_code() from public;
revoke all on function private.claim_code_hash(text) from public;
revoke all on function private.device_token_hash(text) from public;
revoke all on function private.claim_qr(text, text) from public;


-- 3. register_device (I3 6절)
-- 오류 키:
--   not_guardian: 보호자가 아님 (members 행이 없을 때 포함)
--   invalid_input: 가구 별칭이 비었거나 30자 초과
--   claim_failed: 없는 기기, 코드가 없거나 틀림, 이미 쓴 코드로 가구에서 뗀 기기. 어느 경우인지 가르지 않는다
--   device_taken: 코드가 맞지만 기기가 이미 가구에 연결됨 (같은 코드로 두 번 부른 경우 포함)
-- 기기 행을 잠가 같은 기기의 등록이 차례로 돈다. 늦은 쪽은 device_taken을 받는다.
-- 등록 직후 가구에는 담당자가 없다 (household_status.staff_count = 0, I3 10절 19번). 운영자가 배정한다.
-- 배정 이력(device_assignments)은 devices 트리거가 남긴다.
create function private.register_device(p_device_id text, p_claim_code text, p_household_alias text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  new_alias text := pg_catalog.btrim(coalesce(p_household_alias, ''));
  dev public.devices;
  new_household uuid;
begin
  if not exists (select 1 from public.members m where m.id = caller and m.role = 'guardian') then
    raise exception 'not_guardian' using errcode = 'P0001';
  end if;

  if new_alias !~ '[^[:space:]]' or char_length(new_alias) > 30 then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  select d.* into dev
  from public.devices d
  where d.device_id = p_device_id
  for update;

  if dev.device_id is null
    or dev.claim_code_hash is null
    or dev.claim_code_hash <> private.claim_code_hash(p_claim_code) then
    raise exception 'claim_failed' using errcode = 'P0001';
  end if;

  if dev.household_id is not null then
    raise exception 'device_taken' using errcode = 'P0001';
  end if;

  if dev.claim_code_used_at is not null then
    raise exception 'claim_failed' using errcode = 'P0001';
  end if;

  insert into public.households (alias)
  values (new_alias)
  returning id into new_household;

  insert into public.household_members (member_id, household_id)
  values (caller, new_household);

  update public.devices d
  set household_id = new_household, claim_code_used_at = pg_catalog.now()
  where d.device_id = dev.device_id;

  return new_household;
end;
$$;

revoke all on function private.register_device(text, text, text) from public;
grant execute on function private.register_device(text, text, text) to authenticated;

create function public.register_device(p_device_id text, p_claim_code text, p_household_alias text)
returns uuid
language sql
security invoker
set search_path = ''
as $$ select private.register_device(p_device_id, p_claim_code, p_household_alias) $$;

revoke all on function public.register_device(text, text, text) from public, anon, authenticated;
grant execute on function public.register_device(text, text, text) to authenticated;


-- 4. 운영자 함수 (SQL Editor, 관리자 권한)
-- security invoker로 둔다. 부르는 역할(postgres 또는 service_role)의 표 권한으로 돈다. 앱에는 열지 않는다.
-- 오류 키: invalid_input, device_exists, device_not_found, household_not_found, household_has_device,
--          device_has_open_alerts

-- 기기 추가. 기기 토큰과 등록 코드를 함께 만들고 서버에는 둘 다 해시만 저장한다.
-- 원래 값(토큰, 등록 코드, QR 문자열)은 이 결과에서 한 번만 보인다. 다시 볼 수 없다.
-- 토큰은 32바이트 무작위 16진수 64자다 (지금 절차의 openssl rand -hex 32와 같은 모양).
create function private.add_device(p_device_id text)
returns table (device_id text, device_token text, claim_code text, qr text)
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_token text := pg_catalog.encode(extensions.gen_random_bytes(32), 'hex');
  v_code text := private.new_claim_code();
begin
  if p_device_id is null or p_device_id !~ '^[A-Za-z0-9_-]{1,32}$' then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  if exists (select 1 from public.devices d where d.device_id = p_device_id) then
    raise exception 'device_exists' using errcode = 'P0001';
  end if;

  insert into public.devices (device_id, token_hash, claim_code_hash)
  values (p_device_id, private.device_token_hash(v_token), private.claim_code_hash(v_code));

  return query select p_device_id, v_token, v_code, private.claim_qr(p_device_id, v_code);
end;
$$;

-- 등록 코드를 새로 만든다 (새 라벨). 이전 코드는 무효가 된다. 이미 있는 기기(B9 전에 넣은 기기 포함)에 쓴다.
-- 가구에 연결된 기기의 새 코드는 device_taken만 받으므로, 다시 등록하게 할 때는 먼저 move_device로 뗀다.
create function private.reissue_claim_code(p_device_id text)
returns table (device_id text, claim_code text, qr text)
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_code text := private.new_claim_code();
begin
  update public.devices d
  set claim_code_hash = private.claim_code_hash(v_code), claim_code_used_at = null
  where d.device_id = p_device_id;

  if not found then
    raise exception 'device_not_found' using errcode = 'P0001';
  end if;

  return query select p_device_id, v_code, private.claim_qr(p_device_id, v_code);
end;
$$;

-- 기기를 다른 가구로 옮긴다. p_household_id가 null이면 가구에서 뗀다. 돌려주는 값은 옮긴 뒤의 가구다.
-- - 이전 가구에 그 기기의 열린 알림(closed가 아닌 것)이 있으면 device_has_open_alerts로 거절한다.
--   사람이 먼저 닫는다 (I3 10절 21번).
-- - 옮길 가구에 다른 기기가 있으면 household_has_device로 거절한다 (가구당 기기 하나, I3 3절).
-- - 지금 등록 코드는 무효가 된다. 다시 등록하게 할 때는 reissue_claim_code로 새 라벨을 만든다.
-- - 같은 가구로 옮기면 아무것도 바꾸지 않는다.
-- 배정 이력은 devices 트리거가 남긴다. 끊긴 채 옮기면 열린 끊김 구간은 B5가 이전 배정이 끝난 시각으로 닫는다.
create function private.move_device(p_device_id text, p_household_id uuid)
returns uuid
language plpgsql
volatile
set search_path = ''
as $$
declare
  dev public.devices;
begin
  select d.* into dev
  from public.devices d
  where d.device_id = p_device_id
  for update;

  if dev.device_id is null then
    raise exception 'device_not_found' using errcode = 'P0001';
  end if;

  if dev.household_id is not distinct from p_household_id then
    return dev.household_id;
  end if;

  if p_household_id is not null then
    -- 옮길 가구 행을 잠근다. 서로 다른 기기를 같은 빈 가구로 옮기는 두 호출이 차례로 돌아,
    -- 늦은 쪽이 앞 기기를 보고 household_has_device를 받는다 (devices.household_id에는 유일 제약이 없다).
    perform 1 from public.households h where h.id = p_household_id for update;
    if not found then
      raise exception 'household_not_found' using errcode = 'P0001';
    end if;

    if exists (
      select 1 from public.devices d
      where d.household_id = p_household_id and d.device_id <> dev.device_id
    ) then
      raise exception 'household_has_device' using errcode = 'P0001';
    end if;
  end if;

  if dev.household_id is not null and exists (
    select 1 from public.alerts a
    where a.device_id = dev.device_id
      and a.household_id = dev.household_id
      and a.state <> 'closed'
  ) then
    raise exception 'device_has_open_alerts' using errcode = 'P0001';
  end if;

  update public.devices d
  set household_id = p_household_id,
      claim_code_used_at = coalesce(d.claim_code_used_at, pg_catalog.now())
  where d.device_id = dev.device_id;

  return p_household_id;
end;
$$;

revoke all on function private.add_device(text) from public;
revoke all on function private.reissue_claim_code(text) from public;
revoke all on function private.move_device(text, uuid) from public;

-- service_role이 운영자 함수와 그 도우미를 부를 수 있게 한다. private의 다른 함수는 service_role에 열지 않는다.
grant usage on schema private to service_role;
grant execute on function private.new_claim_code() to service_role;
grant execute on function private.claim_code_hash(text) to service_role;
grant execute on function private.device_token_hash(text) to service_role;
grant execute on function private.claim_qr(text, text) to service_role;
grant execute on function private.add_device(text) to service_role;
grant execute on function private.reissue_claim_code(text) to service_role;
grant execute on function private.move_device(text, uuid) to service_role;
