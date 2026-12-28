-- B6 알림 푸시 다시 보내기 (2026-12-28). 설계는 software/backend/docs/B6_푸시.md 2.2절
-- 한 명에게도 가지 않았거나 일부 휴대폰에만 간 알림 푸시를 1분 예약 작업이 다시 보낸다.
-- 1. 표: alert_pushes(알림마다 다음에 다시 볼 시각), alert_push_deliveries(알림과 휴대폰마다 보낸 기록)
-- 2. 발송 함수(Edge Function push)가 부르는 함수: 보낼 토큰 잡기(claim_alert_push), 보냄 적기(mark_alert_push_sent)
-- 3. 새 알림 트리거 함수 바꾸기: 다시 보낼 대상으로 적은 뒤 지금처럼 바로 부른다
-- 4. 예약 작업: 못 간 휴대폰이 있는 알림만 다시 부른다. 없으면 Edge Function을 부르지 않는다
-- 이 마이그레이션 전에 생긴 알림은 alert_pushes에 행이 없으므로 다시 보내지 않는다. 채워 넣지 않는다.
-- 방문 결과 푸시(visit_result_pushes)는 바꾸지 않는다.

-- 1. 표. 앱(anon·authenticated)에는 열지 않는다.

-- 다시 보낼 대상. 새 알림마다 트리거가 한 행을 넣는다.
-- retries: 예약 작업이 다시 부른 횟수. 첫 호출은 세지 않는다.
-- 끝난 표시는 두지 않는다. 보낼 것이 남았는지는 늘 alert_push_deliveries와 지금 토큰으로 정한다.
create table public.alert_pushes (
  alert_id uuid primary key references public.alerts (id) on delete cascade,
  retries smallint not null default 0 check (retries >= 0),
  next_attempt_at timestamptz not null
);

create index alert_pushes_next_attempt_at_idx on public.alert_pushes (next_attempt_at);

-- 알림과 휴대폰(토큰)마다 한 행. 발송 함수가 보내기 전에 잡고(claimed_until), FCM이 받으면 sent_at을 적는다.
-- 토큰 원문 대신 SHA-256 해시를 둔다. push_tokens를 가리키지 않는 까닭: 로그아웃했다가 같은 토큰을 다시 등록해도
-- 이미 받은 휴대폰인지 알아야 하고, 지운 토큰의 원문을 남기지 않으려는 것이다.
create table public.alert_push_deliveries (
  alert_id uuid not null references public.alerts (id) on delete cascade,
  token_hash text not null check (token_hash ~ '^[0-9a-f]{64}$'),
  claimed_until timestamptz not null,
  sent_at timestamptz,
  primary key (alert_id, token_hash)
);

alter table public.alert_pushes enable row level security;
alter table public.alert_push_deliveries enable row level security;
revoke all on table public.alert_pushes, public.alert_push_deliveries from public, anon, authenticated, service_role;
grant select, insert, update on table public.alert_push_deliveries to service_role;


-- 2. 발송 함수 쪽

create function private.push_token_hash(p_token text)
returns text
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(p_token, 'UTF8')), 'hex')
$$;

-- 그 알림을 지금 보내야 하는 토큰. 예약 작업과 claim_alert_push가 같은 규칙을 쓴다.
-- - 그 가구의 보호자 토큰 가운데 이미 보냈거나 다른 호출이 보내는 중인 것을 뺀다.
-- - 이미 받은 사람이 있으면(notified_guardian) 전에 잡았다가 못 보낸 토큰만 준다. 뒤에 등록된 토큰은
--   이미 받은 휴대폰의 바뀐 토큰일 수 있어 보내지 않는다. 아무도 못 받았으면 새 토큰에도 보낸다.
create function private.pending_alert_push_tokens(p_alert_id uuid)
returns setof text
language sql
stable
set search_path = ''
as $$
  select t.token
  from public.alerts a
  join public.household_members hm on hm.household_id = a.household_id
  join public.members m on m.id = hm.member_id and m.role = 'guardian'
  join public.push_tokens t on t.member_id = m.id
  left join public.alert_push_deliveries d
    on d.alert_id = a.id and d.token_hash = private.push_token_hash(t.token)
  where a.id = p_alert_id
    and d.sent_at is null
    and (d.claimed_until is null or d.claimed_until <= pg_catalog.now())
    and (
      d.alert_id is not null
      or not exists (
        select 1 from public.alert_actions x where x.alert_id = a.id and x.type = 'notified_guardian'
      )
    )
$$;

revoke all on function private.push_token_hash(text) from public;
revoke all on function private.pending_alert_push_tokens(uuid) from public;
grant execute on function private.push_token_hash(text) to service_role;
grant execute on function private.pending_alert_push_tokens(uuid) to service_role;

-- 보낼 토큰을 50초 동안 잡고 돌려준다. 겹친 호출은 같은 토큰을 받지 못한다 (기본 키 충돌과 행 잠금).
-- 발송 함수는 잡기 전부터 40초 안에만 FCM에 보내므로(push.ts의 SEND_BUDGET_MS), 50초가 지난 토큰은 더 보내는 중이 아니다.
-- 닫힌 알림은 보내지 않는다. 다시 보내기(p_retry)는 누가 확인했거나 만든 지 1시간이 지난 알림도 보내지 않는다.
create function public.claim_alert_push(p_alert_id uuid, p_retry boolean)
returns setof text
language sql
volatile
set search_path = ''
as $$
  with pending as materialized (
    select t.token, private.push_token_hash(t.token) as token_hash
    from private.pending_alert_push_tokens(p_alert_id) as t (token)
    where exists (
      select 1
      from public.alerts a
      where a.id = p_alert_id
        and a.state <> 'closed'
        and (not p_retry or (a.state = 'open' and a.created_at > now() - interval '1 hour'))
    )
  ), claimed as (
    insert into public.alert_push_deliveries as d (alert_id, token_hash, claimed_until)
    select p_alert_id, p.token_hash, now() + interval '50 seconds'
    from pending p
    on conflict (alert_id, token_hash) do update
    set claimed_until = excluded.claimed_until
    where d.sent_at is null and d.claimed_until <= now()
    returning d.token_hash
  )
  select p.token from pending p join claimed c on c.token_hash = p.token_hash
$$;

-- FCM이 받은 토큰을 적는다. 그 알림에서 처음이면 notified_guardian 처리 기록(시스템)을 함께 남긴다 (알림 하나에 한 번).
-- 같은 토큰으로 다시 불러도 결과가 같다.
create function public.mark_alert_push_sent(p_alert_id uuid, p_token text)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  -- 여러 휴대폰의 결과가 동시에 와도 처리 기록이 두 번 남지 않게 차례로 돈다.
  perform 1 from public.alerts a where a.id = p_alert_id for no key update;

  update public.alert_push_deliveries d
  set sent_at = now()
  where d.alert_id = p_alert_id
    and d.token_hash = private.push_token_hash(p_token)
    and d.sent_at is null;

  if found and not exists (
    select 1 from public.alert_actions x where x.alert_id = p_alert_id and x.type = 'notified_guardian'
  ) then
    insert into public.alert_actions (alert_id, actor, type) values (p_alert_id, 'system', 'notified_guardian');
  end if;
end;
$$;

revoke all on function public.claim_alert_push(uuid, boolean) from public, anon, authenticated;
revoke all on function public.mark_alert_push_sent(uuid, text) from public, anon, authenticated;
grant execute on function public.claim_alert_push(uuid, boolean) to service_role;
grant execute on function public.mark_alert_push_sent(uuid, text) to service_role;


-- 3. 새 알림 → 바로 부르기

-- Edge Function `push`를 부른다. Vault에 주소·비밀값이 없으면 부르지 않고 false.
-- p_type: INSERT 새 알림, RETRY 다시 보내기. 본문에는 알림 ID만 넣는다.
create function private.post_alert_push(p_type text, p_alert_id uuid)
returns boolean
language plpgsql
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
    return false;
  end if;

  perform net.http_post(
    url := pg_catalog.rtrim(base_url, '/') || '/functions/v1/push',
    headers := pg_catalog.jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || webhook_secret
    ),
    body := pg_catalog.jsonb_build_object(
      'type', p_type,
      'table', 'alerts',
      'schema', 'public',
      'record', pg_catalog.jsonb_build_object('id', p_alert_id)
    ),
    timeout_milliseconds := 10000
  );
  return true;
end;
$$;

revoke all on function private.post_alert_push(text, uuid) from public;

-- 트리거(alerts_request_push)는 그대로 두고 함수만 바꾼다. security definer인 까닭은 20261216120000_b6_push.sql과 같다.
-- 두 일을 따로 감싼다. 호출을 못 넣어도 다시 보낼 대상으로는 남고, 어느 쪽이 실패해도 알림은 만들어진다.
create or replace function private.request_alert_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  begin
    insert into public.alert_pushes (alert_id, next_attempt_at)
    values (new.id, pg_catalog.now() + interval '1 minute');
  exception when others then
    raise warning 'B6 push retry not queued for alert %: %', new.id, sqlerrm;
  end;

  begin
    perform private.post_alert_push('INSERT', new.id);
  exception when others then
    raise warning 'B6 push request failed for alert %: %', new.id, sqlerrm;
  end;
  return null;
end;
$$;


-- 4. 다시 보내기 (1분 예약 작업)
-- - 대상: 아무도 확인하지 않은(open), 만든 지 1시간이 안 된, 보낼 토큰이 남은 알림. 토큰이 없으면 부르지 않고 기다린다.
-- - 간격: 첫 호출 뒤 1분, 그다음 2·4·8분, 그 뒤로는 10분. 만든 지 약 1·3·7·15·25·35·45·55분에 부른다 (1분 단위로 돌아 1분까지 늦을 수 있다).
--   최대 간격이 15분이면 45분 다음 차례가 1시간을 넘겨 마지막 15분을 비운다.
-- - next_attempt_at은 created_at보다 앞설 수 없으므로 최근 1시간만 색인으로 훑는다.
-- - Vault 값이 없으면 횟수를 세지 않고 끝낸다. 요청을 못 넣은 알림은 횟수를 세고 다음 간격에 다시 한다.
create function private.retry_alert_pushes()
returns void
language plpgsql
set search_path = ''
as $$
declare
  job record;
begin
  for job in
    select p.alert_id, p.retries
    from public.alert_pushes p
    join public.alerts a on a.id = p.alert_id
    where p.next_attempt_at <= pg_catalog.now()
      and p.next_attempt_at > pg_catalog.now() - interval '1 hour'
      and a.state = 'open'
      and a.created_at > pg_catalog.now() - interval '1 hour'
      and exists (select 1 from private.pending_alert_push_tokens(p.alert_id))
    order by p.next_attempt_at
    for update of p skip locked
  loop
    begin
      if not private.post_alert_push('RETRY', job.alert_id) then
        return;
      end if;
    exception when others then
      raise warning 'B6 push retry failed for alert %: %', job.alert_id, sqlerrm;
    end;

    -- 분 단위로 맞춘다. 예약 작업이 몇 밀리초 일찍 돌아 한 번을 건너뛰지 않게 한다.
    update public.alert_pushes p
    set retries = job.retries + 1,
        next_attempt_at = pg_catalog.date_trunc('minute', pg_catalog.now())
          + least(interval '1 minute' * pg_catalog.power(2, job.retries + 1), interval '10 minutes')
    where p.alert_id = job.alert_id;
  end loop;
end;
$$;

revoke all on function private.retry_alert_pushes() from public;

-- 명령에는 키·토큰을 넣지 않는다 (실행 기록에 남는다).
select cron.schedule('b6-retry-alert-pushes', '* * * * *', 'select private.retry_alert_pushes()');
