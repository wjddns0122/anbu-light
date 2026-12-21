-- B7 방문 요청과 방문 결과 (I3 5·6절, 12절 "12.23"). 대시보드 D3·D4와 앱 F4가 쓴다.
-- 1. visit_results 표: 그 가구의 보호자와 배정된 담당자가 읽는다 (I3 10절 2번)
-- 2. request_visit: 보호자·담당자가 방문을 요청한다. 보호자 단계 알림이면 기관 단계로 올린다
-- 3. submit_visit_result: 담당자가 방문 결과를 넣는다. 열린 알림이면 그 사유로 닫는다
-- 함수는 기능 목록 B2 규칙을 따른다: 앱은 public의 security invoker 함수를 부르고, 높은 권한 처리는
-- private의 security definer 함수가 호출자를 확인한 뒤 한다. 오류는 SQLSTATE P0001과 메시지 키로 준다.
-- notify_guardian은 값만 저장한다. 보호자에게 보내는 "방문 결과" 푸시는 B6 발송 함수를 넓힐 때 붙인다
-- (B6 문서 7절).


-- 1. 방문 결과. 알림마다 한 행이고, 다시 넣으면 마지막 입력으로 바꾼다.
-- 사용자를 지우면 member_id는 null이 된다 (alert_actions와 같다).
create table public.visit_results (
  alert_id uuid primary key references public.alerts (id),
  member_id uuid references public.members (id) on delete set null,
  visited_at timestamptz not null,
  met_with text not null check (met_with in ('self', 'family', 'neighbor', 'none')),
  reason text not null check (reason in ('normal', 'outing', 'hospital', 'ems', 'device_issue', 'false_alarm')),
  memo text check (memo is null or (memo ~ '[^[:space:]]' and char_length(memo) <= 500)),
  notify_guardian boolean not null default false,
  created_at timestamptz not null default now()
);

create index visit_results_member_id_idx on public.visit_results (member_id);

alter table public.visit_results enable row level security;
revoke all on table public.visit_results from public, anon, authenticated, service_role;
grant select on table public.visit_results to authenticated;
grant select, insert, update, delete on table public.visit_results to service_role;

-- 알림을 읽을 수 있는 사람(그 가구의 보호자와 배정된 담당자)이 결과도 읽는다 (alert_actions와 같은 정책).
create policy "members read visit results on alerts of their households"
on public.visit_results for select to authenticated
using (
  alert_id in (
    select a.id
    from public.alerts a
    where a.household_id in (select private.member_household_ids())
  )
);


-- 2. 방문 요청. open·acknowledged이면 visit_requested로 바꾸고 호출자의 visit_requested 기록을 남긴다.
-- 보호자 단계(guardian)이면 기관 단계(agency)로 올리고 시스템 notified_agency 기록도 남긴다
-- (방문 요청은 기관에 부탁하는 일이므로 대시보드에 바로 위험으로 보인다).
-- 이미 visit_requested이면 바꾸지 않고 그대로 돌려준다. 그래서 다시 눌러도 안전하다.
-- 오류 키: alert_not_found, alert_already_closed
create function private.request_visit(p_alert_id uuid)
returns public.alerts
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  result public.alerts := private.lock_member_alert(p_alert_id);
  escalate boolean;
begin
  if result.state = 'closed' then
    raise exception 'alert_already_closed' using errcode = 'P0001';
  end if;
  if result.state = 'visit_requested' then
    return result;
  end if;

  escalate := result.stage = 'guardian';

  update public.alerts a
  set state = 'visit_requested', stage = 'agency'
  where a.id = result.id
  returning a.* into result;

  -- 같은 트랜잭션 안의 기록은 now()가 같으므로, 처리 기록의 순서가 보이게 clock_timestamp()를 쓴다.
  insert into public.alert_actions (alert_id, actor, member_id, type, created_at)
  values (result.id, 'member', caller, 'visit_requested', pg_catalog.clock_timestamp());

  if escalate then
    insert into public.alert_actions (alert_id, actor, type, created_at)
    values (result.id, 'system', 'notified_agency', pg_catalog.clock_timestamp());
  end if;
  return result;
end;
$$;


-- 3. 방문 결과. 담당자만 부른다.
-- - p_visited_at은 알림의 created_at 이상, 지금 + 5분 이하여야 한다.
-- - 메모는 앞뒤 공백·줄바꿈을 지워 저장하고, 비면 null이다. 500자를 넘으면 invalid_input이다.
-- - 알림이 열려 있으면 그 사유로 닫는다 (close_alert와 같다). 이미 닫혔으면 알림의 close_reason은 바꾸지 않는다.
-- - 이미 결과가 있으면 마지막 입력으로 바꾼다. 처리 기록에는 넣을 때마다 visit_result가 남는다.
-- 오류 키: not_staff, invalid_reason, invalid_input, alert_not_found
create function private.submit_visit_result(
  p_alert_id uuid,
  p_reason text,
  p_visited_at timestamptz,
  p_met_with text,
  p_memo text,
  p_notify_guardian boolean
)
returns public.visit_results
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  -- 공백·줄바꿈만 있으면 null이다 (표의 검사 제약에 걸리지 않게 함수에서 먼저 거른다).
  new_memo text := case when p_memo ~ '[^[:space:]]' then pg_catalog.btrim(p_memo, E' \t\r\n') end;
  target public.alerts;
  result public.visit_results;
begin
  if not exists (select 1 from public.members m where m.id = caller and m.role = 'staff') then
    raise exception 'not_staff' using errcode = 'P0001';
  end if;

  if p_reason is null
    or p_reason not in ('normal', 'outing', 'hospital', 'ems', 'device_issue', 'false_alarm') then
    raise exception 'invalid_reason' using errcode = 'P0001';
  end if;

  if p_met_with is null
    or p_met_with not in ('self', 'family', 'neighbor', 'none')
    or (new_memo is not null and char_length(new_memo) > 500)
    or p_visited_at is null then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  target := private.lock_member_alert(p_alert_id);

  if p_visited_at < target.created_at or p_visited_at > pg_catalog.now() + interval '5 minutes' then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  insert into public.visit_results (alert_id, member_id, visited_at, met_with, reason, memo, notify_guardian)
  values (target.id, caller, p_visited_at, p_met_with, p_reason, new_memo, coalesce(p_notify_guardian, false))
  on conflict (alert_id) do update
  set member_id = excluded.member_id,
      visited_at = excluded.visited_at,
      met_with = excluded.met_with,
      reason = excluded.reason,
      memo = excluded.memo,
      notify_guardian = excluded.notify_guardian,
      created_at = pg_catalog.now()
  returning * into result;

  insert into public.alert_actions (alert_id, actor, member_id, type, created_at)
  values (target.id, 'member', caller, 'visit_result', pg_catalog.clock_timestamp());

  if target.state <> 'closed' then
    -- closed_at은 created_at보다 이르면 안 된다 (B3와 같은 이유).
    update public.alerts a
    set state = 'closed', closed_at = greatest(pg_catalog.now(), a.created_at), close_reason = p_reason
    where a.id = target.id;

    insert into public.alert_actions (alert_id, actor, member_id, type, created_at)
    values (target.id, 'member', caller, 'closed', pg_catalog.clock_timestamp());
  end if;
  return result;
end;
$$;

revoke all on function private.request_visit(uuid) from public;
revoke all on function private.submit_visit_result(uuid, text, timestamptz, text, text, boolean) from public;
grant execute on function private.request_visit(uuid) to authenticated;
grant execute on function private.submit_visit_result(uuid, text, timestamptz, text, text, boolean) to authenticated;

-- 앱·대시보드가 부르는 함수 (supabase.rpc). 모양은 I3 6절과 같다.
create function public.request_visit(p_alert_id uuid)
returns public.alerts
language sql
security invoker
set search_path = ''
as $$ select private.request_visit(p_alert_id) $$;

create function public.submit_visit_result(
  p_alert_id uuid,
  p_reason text,
  p_visited_at timestamptz,
  p_met_with text,
  p_memo text,
  p_notify_guardian boolean
)
returns public.visit_results
language sql
security invoker
set search_path = ''
as $$
  select private.submit_visit_result(p_alert_id, p_reason, p_visited_at, p_met_with, p_memo, p_notify_guardian)
$$;

revoke all on function public.request_visit(uuid) from public, anon, authenticated;
revoke all on function public.submit_visit_result(uuid, text, timestamptz, text, text, boolean)
  from public, anon, authenticated;
grant execute on function public.request_visit(uuid) to authenticated;
grant execute on function public.submit_visit_result(uuid, text, timestamptz, text, text, boolean)
  to authenticated;
