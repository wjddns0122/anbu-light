-- B6 보호자 앱 푸시 (FCM HTTP v1). PRD D11을 다시 열어 Firebase를 푸시 전용으로 쓴다 (2026-12-16).
-- 1. 앱이 자기 FCM 등록 토큰을 함수로 등록·해제한다. 표는 앱에 열지 않는다.
-- 2. 알림(alerts)이 새로 생기면 트리거가 pg_net으로 Edge Function `push`를 부른다.
--    함수가 그 가구의 보호자 토큰으로 FCM에 보낸다. 받는 사람은 단계와 상관없이 그 가구의 보호자다
--    (PRD S2-1·S3·S4·S5: 모든 알림의 첫 알림은 보호자 푸시, 기관은 대시보드의 위험 표시).
-- 함수 주소와 호출 비밀값은 Vault에 둔다 (project_url, push_webhook_secret). 없으면 부르지 않는다.
-- 푸시 호출이 실패해도 알림 생성(기기 수신)은 실패하지 않는다.

create extension if not exists pg_net with schema extensions;

-- FCM 등록 토큰. 토큰은 앱 설치(기기)마다 하나이고, 마지막으로 등록한 로그인 사용자의 것이다.
-- 같은 폰에서 다른 사용자로 로그인해 등록하면 그 사용자로 옮겨 간다.
create table public.push_tokens (
  token text primary key check (token ~ '^[^[:space:]]+$' and char_length(token) <= 4096),
  member_id uuid not null references public.members (id) on delete cascade,
  platform text not null default 'android' check (platform in ('android')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index push_tokens_member_id_idx on public.push_tokens (member_id);

-- 앱은 토큰을 읽지 않는다. 등록·해제는 아래 함수로만 한다. 발송 함수는 service_role로 읽는다.
alter table public.push_tokens enable row level security;
revoke all on table public.push_tokens from public, anon, authenticated, service_role;
grant select, insert, update, delete on table public.push_tokens to service_role;


-- 등록·해제. 높은 권한 처리는 private의 security definer 함수가 하고, 호출자 본인(auth.uid())의 행만 다룬다.
-- 오류는 SQLSTATE P0001과 메시지 키로 준다 (I3 제안 6절과 같은 방식).
--   not_member    : 로그인하지 않았거나 members 행이 없다
--   invalid_input : 토큰이 비었거나 공백이 있거나 4096자를 넘는다, 모르는 platform
create function private.register_push_token(p_token text, p_platform text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
begin
  if caller is null or not exists (select 1 from public.members m where m.id = caller) then
    raise exception 'not_member' using errcode = 'P0001';
  end if;
  if p_token is null or p_token !~ '^[^[:space:]]+$' or char_length(p_token) > 4096 or p_platform is null or p_platform <> 'android' then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  insert into public.push_tokens (token, member_id, platform)
  values (p_token, caller, p_platform)
  on conflict (token) do update
  set member_id = excluded.member_id,
      platform = excluded.platform,
      updated_at = pg_catalog.now();
end;
$$;

create function private.unregister_push_token(p_token text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
begin
  if caller is null then
    raise exception 'not_member' using errcode = 'P0001';
  end if;

  delete from public.push_tokens t
  where t.token = p_token
    and t.member_id = caller;
end;
$$;

revoke all on function private.register_push_token(text, text) from public;
revoke all on function private.unregister_push_token(text) from public;
grant execute on function private.register_push_token(text, text) to authenticated;
grant execute on function private.unregister_push_token(text) to authenticated;

-- 앱이 부르는 함수 (supabase.rpc). 로그인할 때와 토큰이 바뀔 때(onTokenRefresh) 등록하고, 로그아웃할 때 해제한다.
create function public.register_push_token(p_token text, p_platform text default 'android')
returns void
language sql
security invoker
set search_path = ''
as $$
  select private.register_push_token(p_token, p_platform)
$$;

create function public.unregister_push_token(p_token text)
returns void
language sql
security invoker
set search_path = ''
as $$
  select private.unregister_push_token(p_token)
$$;

revoke all on function public.register_push_token(text, text) from public, anon, authenticated;
revoke all on function public.unregister_push_token(text) from public, anon, authenticated;
grant execute on function public.register_push_token(text, text) to authenticated;
grant execute on function public.unregister_push_token(text) to authenticated;


-- 새 알림 → Edge Function `push` 호출.
-- Supabase 데이터베이스 웹훅과 같은 모양의 본문(type, table, schema, record)을 보낸다. record에는 id만 넣고,
-- 함수는 그 id로 알림을 다시 읽는다. pg_net은 트랜잭션이 커밋된 뒤 백그라운드에서 보내므로 수신 함수의 응답을 늦추지 않는다.
-- 알림을 만드는 쪽(수신 함수의 service_role, 예약 작업)은 Vault를 읽지 못하므로 security definer로 실행한다.
-- 트리거 함수라 호출자 가구 확인(기능 목록 B2 규칙)은 해당하지 않는다. 앱은 이 함수를 부를 수 없다.
create function private.request_alert_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  base_url text;
  webhook_secret text;
begin
  select s.decrypted_secret into base_url
  from vault.decrypted_secrets s
  where s.name = 'project_url';

  select s.decrypted_secret into webhook_secret
  from vault.decrypted_secrets s
  where s.name = 'push_webhook_secret';

  if base_url is null or webhook_secret is null then
    return null;
  end if;

  perform net.http_post(
    url := pg_catalog.rtrim(base_url, '/') || '/functions/v1/push',
    headers := pg_catalog.jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || webhook_secret
    ),
    body := pg_catalog.jsonb_build_object(
      'type', 'INSERT',
      'table', 'alerts',
      'schema', 'public',
      'record', pg_catalog.jsonb_build_object('id', new.id)
    ),
    timeout_milliseconds := 10000
  );
  return null;
exception when others then
  -- 푸시 요청을 못 넣어도 알림은 남긴다. 대시보드와 앱의 1분 다시 읽기로 보인다.
  raise warning 'B6 push request failed for alert %: %', new.id, sqlerrm;
  return null;
end;
$$;

revoke all on function private.request_alert_push() from public;

create trigger alerts_request_push
after insert on public.alerts
for each row
execute function private.request_alert_push();
