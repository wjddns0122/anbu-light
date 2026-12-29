-- B6 비상 버튼을 다시 누르면 보호자에게 다시 알리기 (2026-12-29). 설계는 software/backend/docs/B6_푸시.md 2.3절
-- 비상 알림이 닫히기 전에 다시 누르면 B3 트리거가 emergency_repeated 처리 기록만 남긴다. 아무도 확인하지 않은(open)
-- 알림이면 그 기록을 보고 푸시를 새 차례로 다시 보낸다. 이미 받은 휴대폰에도 보낸다.
-- 1. 열 alert_pushes.repeated_at: 마지막으로 다시 알리기 시작한 시각. 비어 있으면 첫 푸시의 차례다
-- 2. 다시 보내기 함수(20261228113000_b6_push_retry.sql)가 "이미 받음"과 1시간을 지금 차례부터 세게 바꾼다
-- 3. 트리거: emergency_repeated → 새 차례를 시작하고 push 함수를 바로 부른다 (type RETRY)
-- repeated_at이 비어 있는 알림의 동작은 바뀌지 않는다. 발송 함수(Edge Function push)와 메시지 모양도 그대로다.

-- 1. 열. 표는 앱에 열려 있지 않다.
alter table public.alert_pushes add column repeated_at timestamptz;


-- 2. 지금 차례를 기준으로 세기

-- 그 알림을 지금 보내야 하는 토큰. 바뀐 것: 이번 차례(repeated_at) 전에 받은 기록은 받지 않은 것으로 본다.
-- - sent_at이 이번 차례보다 앞이면 다시 보낸다.
-- - 뒤에 등록된 토큰을 빼는 규칙도 이번 차례의 notified_guardian만 본다. 그래서 첫 푸시 뒤에 등록된 휴대폰도 새 차례에는 받는다.
create or replace function private.pending_alert_push_tokens(p_alert_id uuid)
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
  left join public.alert_pushes p on p.alert_id = a.id
  left join public.alert_push_deliveries d
    on d.alert_id = a.id and d.token_hash = private.push_token_hash(t.token)
  where a.id = p_alert_id
    and (d.sent_at is null or d.sent_at < p.repeated_at)
    and (d.claimed_until is null or d.claimed_until <= pg_catalog.now())
    and (
      d.alert_id is not null
      or not exists (
        select 1
        from public.alert_actions x
        where x.alert_id = a.id
          and x.type = 'notified_guardian'
          and (p.repeated_at is null or x.created_at >= p.repeated_at)
      )
    )
$$;

-- 바뀐 것: 다시 보내기의 1시간을 이번 차례부터 센다. 이번 차례 전에 받은 토큰도 잡는다. 잡는 시간(50초)은 그대로다.
create or replace function public.claim_alert_push(p_alert_id uuid, p_retry boolean)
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
      left join public.alert_pushes p on p.alert_id = a.id
      where a.id = p_alert_id
        and a.state <> 'closed'
        and (
          not p_retry
          or (a.state = 'open' and coalesce(p.repeated_at, a.created_at) > now() - interval '1 hour')
        )
    )
  ), claimed as (
    insert into public.alert_push_deliveries as d (alert_id, token_hash, claimed_until)
    select p_alert_id, p.token_hash, now() + interval '50 seconds'
    from pending p
    on conflict (alert_id, token_hash) do update
    set claimed_until = excluded.claimed_until
    where d.claimed_until <= now()
      and (
        d.sent_at is null
        or d.sent_at < (select r.repeated_at from public.alert_pushes r where r.alert_id = d.alert_id)
      )
    returning d.token_hash
  )
  select p.token from pending p join claimed c on c.token_hash = p.token_hash
$$;

-- 발송 함수의 역할로 도는 위 두 함수가 이번 차례를 읽는다. 쓰기는 열지 않는다.
grant select on table public.alert_pushes to service_role;

-- 바뀐 것: 이번 차례에 처음 받았으면 notified_guardian을 남긴다 (차례마다 한 번).
-- 보내기가 끝났으므로 잡아 둔 토큰도 푼다. 받은 직후에 다시 눌러도 50초를 기다리지 않고 바로 보낸다.
create or replace function public.mark_alert_push_sent(p_alert_id uuid, p_token text)
returns void
language plpgsql
volatile
set search_path = ''
as $$
declare
  round_started_at timestamptz;
begin
  -- 여러 휴대폰의 결과가 동시에 와도 처리 기록이 두 번 남지 않게 차례로 돈다.
  perform 1 from public.alerts a where a.id = p_alert_id for no key update;

  select p.repeated_at into round_started_at from public.alert_pushes p where p.alert_id = p_alert_id;

  update public.alert_push_deliveries d
  set sent_at = now(), claimed_until = now()
  where d.alert_id = p_alert_id
    and d.token_hash = private.push_token_hash(p_token)
    and (d.sent_at is null or d.sent_at < round_started_at);

  if found and not exists (
    select 1
    from public.alert_actions x
    where x.alert_id = p_alert_id
      and x.type = 'notified_guardian'
      and (round_started_at is null or x.created_at >= round_started_at)
  ) then
    insert into public.alert_actions (alert_id, actor, type) values (p_alert_id, 'system', 'notified_guardian');
  end if;
end;
$$;

-- 바뀐 것: 1시간을 이번 차례부터 센다. 간격과 그만두는 조건은 그대로다.
create or replace function private.retry_alert_pushes()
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
      and coalesce(p.repeated_at, a.created_at) > pg_catalog.now() - interval '1 hour'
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


-- 3. 비상 버튼을 다시 누름 → 새 차례

-- - 아무도 확인하지 않은(open) 비상 알림만. 확인·방문 요청된 알림에 합쳐진 누름은 처리 기록만 남는다
--   (마지막 사람 처리에서 10분이 지났으면 B3가 새 알림을 만든다. 20261229123100_b3_emergency_after_ack.sql).
-- - 최소 간격 1분: 첫 푸시(알림이 만들어진 때)나 앞의 다시 알리기를 시작한 지 1분이 안 됐으면 처리 기록만 남긴다.
--   토큰을 잡아 두는 50초보다 길어, 바로 앞 차례를 시작한 호출은 새 차례가 시작될 때 이미 끝났다.
--   예약 작업의 다시 보내기는 그때도 보내는 중일 수 있다. 그 발송이 성공하면 이번 차례에 받은 것이 되고,
--   실패하면 잡아 둔 시간이 지난 뒤 예약 작업이 보낸다. 받은 토큰은 mark_alert_push_sent가 바로 푼다.
--   기기가 같은 기록을 다시 보내면 records에 새 행이 없어 이 트리거까지 오지 않는다.
-- - 동시에 두 번 와도 alert_pushes의 행 잠금으로 하나만 새 차례를 시작한다.
-- - type이 RETRY이므로 발송 함수는 보내기 직전에 open인지 다시 본다.
-- - security definer인 까닭은 private.request_alert_push와 같다 (Vault). 트리거라 앱이 부를 수 없다.
-- - 여기서 난 오류로는 기기 기록 저장이 실패하지 않는다. 다만 잠금을 기다리다 문장 제한 시간(statement_timeout, 8초)을
--   넘기면 저장이 통째로 취소되고, 기기가 같은 기록을 다시 보낸다. 바로 부르지 못해도 새 차례는 남아 예약 작업이 1분 뒤 부른다.
create function private.request_repeated_emergency_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  begin
    insert into public.alert_pushes as p (alert_id, next_attempt_at, repeated_at)
    select a.id, pg_catalog.now() + interval '1 minute', pg_catalog.now()
    from public.alerts a
    where a.id = new.alert_id
      and a.kind = 'emergency'
      and a.state = 'open'
      and a.created_at <= pg_catalog.now() - interval '1 minute'
    on conflict (alert_id) do update
    set retries = 0,
        next_attempt_at = excluded.next_attempt_at,
        repeated_at = excluded.repeated_at
    where p.repeated_at is null or p.repeated_at <= pg_catalog.now() - interval '1 minute';
    if not found then
      return null;
    end if;
  exception when others then
    raise warning 'B6 repeated push not queued for alert %: %', new.alert_id, sqlerrm;
    return null;
  end;

  begin
    perform private.post_alert_push('RETRY', new.alert_id);
  exception when others then
    raise warning 'B6 repeated push request failed for alert %: %', new.alert_id, sqlerrm;
  end;
  return null;
end;
$$;

revoke all on function private.request_repeated_emergency_push() from public;

create trigger alert_actions_request_repeated_push
after insert on public.alert_actions
for each row
when (new.type = 'emergency_repeated')
execute function private.request_repeated_emergency_push();
