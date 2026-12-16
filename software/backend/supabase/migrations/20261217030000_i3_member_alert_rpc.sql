-- I3 12절 "12.17 전" (2026-12-17). 통합 테스트 1의 앱 로그인(F2)·알림 처리(F4)가 쓰는 것.
-- 1. 로그인 뒤 members 행: auth.users에 행이 생기면 보호자(guardian) 행을 만든다 (I3 6절 "사용자 행")
-- 2. members.display_name과 update_my_profile
-- 3. member_phones와 update_my_phone (I3 10절 1번)
-- 4. alert_actions.actor와 type·actor 제약 (I3 5절)
-- 5. ack_alert, close_alert (I3 6절)
-- 함수는 기능 목록 B2 규칙을 따른다: 앱은 public의 security invoker 함수를 부르고, 높은 권한 처리는
-- private의 security definer 함수가 호출자를 확인한 뒤 한다. 오류는 SQLSTATE P0001과 메시지 키로 준다.


-- 1. 로그인 뒤 members 행
-- 앱에서 이메일 코드를 처음 요청할 때(코드 확인 전) auth.users 행이 생기고, 이 트리거가 보호자 행을 만든다.
-- 담당자는 운영자가 Studio에서 역할을 staff로 바꾼다. 이미 행이 있으면 그대로 둔다.
-- 트리거 함수라 호출자 가구 확인(B2 규칙)은 해당하지 않는다 (기능 목록 B2의 예외).
create function private.create_member_for_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.members (id, role)
  values (new.id, 'guardian')
  on conflict (id) do nothing;
  return null;
end;
$$;

revoke all on function private.create_member_for_user() from public;

create trigger on_auth_user_created_create_member
after insert on auth.users
for each row
execute function private.create_member_for_user();

-- 이 마이그레이션 전에 만든 사용자에게도 행을 만든다.
insert into public.members (id, role)
select u.id, 'guardian'
from auth.users u
on conflict (id) do nothing;


-- 2. 화면에 보일 이름. 실명 대신 별칭(예: "보호자1")을 넣도록 앱이 안내한다 (I3 10절 1번).
alter table public.members
  add column display_name text
  check (display_name is null or (display_name ~ '[^[:space:]]' and char_length(display_name) <= 30));


-- 3. 보호자 연락처 (I3 10절 1번). 읽는 사람은 본인과, 그 보호자가 속한 가구에 배정된 담당자뿐이다.
create table public.member_phones (
  member_id uuid primary key references public.members (id) on delete cascade,
  phone text not null check (phone ~ '^0[0-9]{8,10}$'),
  updated_at timestamptz not null default now()
);

alter table public.member_phones enable row level security;
revoke all on table public.member_phones from public, anon, authenticated, service_role;
grant select on table public.member_phones to authenticated;
grant select, insert, update, delete on table public.member_phones to service_role;

-- 호출자가 담당자이면, 배정된 가구의 보호자 ID. 담당자가 아니면 빈 집합.
-- 정책 안에서 members·household_members의 RLS를 다시 타지 않도록 security definer로 실행한다.
create function private.staff_visible_guardian_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select hm.member_id
  from public.household_members hm
  join public.members m on m.id = hm.member_id
  where m.role = 'guardian'
    and hm.household_id in (select private.member_household_ids())
    and exists (
      select 1 from public.members me
      where me.id = (select auth.uid()) and me.role = 'staff'
    )
$$;

revoke all on function private.staff_visible_guardian_ids() from public;
grant execute on function private.staff_visible_guardian_ids() to authenticated;

create policy "guardians read own phone and staff read assigned guardians' phones"
on public.member_phones for select to authenticated
using (
  member_id = (select auth.uid())
  or member_id in (select private.staff_visible_guardian_ids())
);


-- 4. 처리 기록의 사람·시스템 구분 (I3 5절). 사용자를 지우면 member_id가 null이 되므로 actor로 가른다.
-- 기본값 system은 B3 트리거처럼 actor를 적지 않는 시스템 기록을 위한 것이다. 사람 기록의 type은
-- 아래 제약이 member를 요구하므로, 사람 함수가 actor를 빠뜨리면 넣을 때 실패한다.
alter table public.alert_actions
  add column actor text not null default 'system' check (actor in ('member', 'system'));

update public.alert_actions set actor = 'member' where member_id is not null;

-- B1의 "빈 문자열 아님" 검사(같은 이름)를 정해진 값 목록으로 바꾼다.
alter table public.alert_actions
  drop constraint alert_actions_type_check,
  add constraint alert_actions_type_check check (type in (
    'notified_guardian', 'notified_agency', 'acknowledged', 'visit_requested', 'closed',
    'visit_result', 'emergency_repeated', 'temp_normal', 'check_ok_late', 'reconnected'
  )),
  add constraint alert_actions_actor_type_check check (
    (actor = 'system'
      and member_id is null
      and type in ('notified_guardian', 'notified_agency', 'closed', 'emergency_repeated',
                   'temp_normal', 'check_ok_late', 'reconnected'))
    or (actor = 'member'
      and type in ('acknowledged', 'visit_requested', 'closed', 'visit_result'))
  );

-- ack_alert는 사람마다 한 번만 확인 기록을 남긴다.
create unique index alert_actions_one_ack_per_member_idx
on public.alert_actions (alert_id, member_id)
where type = 'acknowledged';


-- 5. 함수

-- 오류 키: not_member (members 행이 없음), invalid_input (이름이 비었거나 30자 초과)
-- 빈 문자열이나 null이면 이름을 지운다.
create function private.update_my_profile(p_display_name text)
returns public.members
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  new_name text := nullif(pg_catalog.btrim(p_display_name), '');
  result public.members;
begin
  if new_name is not null and char_length(new_name) > 30 then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  update public.members m
  set display_name = new_name
  where m.id = caller
  returning m.* into result;

  if result.id is null then
    raise exception 'not_member' using errcode = 'P0001';
  end if;
  return result;
end;
$$;

-- 오류 키: not_guardian (보호자가 아님. members 행이 없을 때 포함), invalid_input (번호 모양)
-- 숫자만 남겨 0으로 시작하는 9~11자리로 저장한다. null이나 빈 문자열이면 지우고 null을 돌려준다.
create function private.update_my_phone(p_phone text)
returns public.member_phones
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  digits text := pg_catalog.regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  result public.member_phones;
begin
  if not exists (select 1 from public.members m where m.id = caller and m.role = 'guardian') then
    raise exception 'not_guardian' using errcode = 'P0001';
  end if;

  if p_phone is null or pg_catalog.btrim(p_phone) = '' then
    delete from public.member_phones p where p.member_id = caller;
    return null;
  end if;

  if digits !~ '^0[0-9]{8,10}$' then
    raise exception 'invalid_input' using errcode = 'P0001';
  end if;

  insert into public.member_phones (member_id, phone)
  values (caller, digits)
  on conflict (member_id) do update
  set phone = excluded.phone, updated_at = pg_catalog.now()
  returning * into result;
  return result;
end;
$$;

-- 호출자의 가구 알림을 잠가서 읽는다. 없거나 다른 가구이면 alert_not_found.
create function private.lock_member_alert(p_alert_id uuid)
returns public.alerts
language plpgsql
security definer
set search_path = ''
as $$
declare
  result public.alerts;
begin
  select a.* into result
  from public.alerts a
  where a.id = p_alert_id
    and a.household_id in (select private.member_household_ids())
  for update;

  if result.id is null then
    raise exception 'alert_not_found' using errcode = 'P0001';
  end if;
  return result;
end;
$$;

-- 닫히지 않은 알림이면 호출자의 acknowledged 기록을 남긴다 (사람마다 한 번). state는 open일 때만
-- acknowledged로 바꾼다. 닫힌 알림은 바꾸지 않는다. 누가 확인하든 B4의 30분 올림이 멈춘다 (12.17 결정).
create function private.ack_alert(p_alert_id uuid)
returns public.alerts
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  result public.alerts := private.lock_member_alert(p_alert_id);
begin
  if result.state = 'closed' then
    return result;
  end if;

  insert into public.alert_actions (alert_id, actor, member_id, type)
  values (result.id, 'member', caller, 'acknowledged')
  on conflict (alert_id, member_id) where type = 'acknowledged' do nothing;

  if result.state = 'open' then
    update public.alerts a
    set state = 'acknowledged'
    where a.id = result.id
    returning a.* into result;
  end if;
  return result;
end;
$$;

-- 열린 알림이면 닫고 호출자의 closed 기록을 남긴다. 이미 닫혔으면 바꾸지 않고 그대로 돌려준다
-- (먼저 닫은 사람 기준, I3 10절 3번). 단계·종류와 상관없이 닫는다 (기관 단계 offline 포함, 12.17 결정).
-- 오류 키: invalid_reason, alert_not_found
create function private.close_alert(p_alert_id uuid, p_reason text)
returns public.alerts
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := (select auth.uid());
  result public.alerts;
begin
  if p_reason is null
    or p_reason not in ('normal', 'outing', 'hospital', 'ems', 'device_issue', 'false_alarm') then
    raise exception 'invalid_reason' using errcode = 'P0001';
  end if;

  result := private.lock_member_alert(p_alert_id);
  if result.state = 'closed' then
    return result;
  end if;

  -- closed_at은 created_at보다 이르면 안 된다 (B3와 같은 이유).
  update public.alerts a
  set state = 'closed', closed_at = greatest(pg_catalog.now(), a.created_at), close_reason = p_reason
  where a.id = result.id
  returning a.* into result;

  insert into public.alert_actions (alert_id, actor, member_id, type)
  values (result.id, 'member', caller, 'closed');
  return result;
end;
$$;

revoke all on function private.update_my_profile(text) from public;
revoke all on function private.update_my_phone(text) from public;
revoke all on function private.lock_member_alert(uuid) from public;
revoke all on function private.ack_alert(uuid) from public;
revoke all on function private.close_alert(uuid, text) from public;
grant execute on function private.update_my_profile(text) to authenticated;
grant execute on function private.update_my_phone(text) to authenticated;
grant execute on function private.lock_member_alert(uuid) to authenticated;
grant execute on function private.ack_alert(uuid) to authenticated;
grant execute on function private.close_alert(uuid, text) to authenticated;

-- 앱·대시보드가 부르는 함수 (supabase.rpc). 모양은 I3 6절과 같다.
create function public.update_my_profile(p_display_name text)
returns public.members
language sql
security invoker
set search_path = ''
as $$ select private.update_my_profile(p_display_name) $$;

create function public.update_my_phone(p_phone text)
returns public.member_phones
language sql
security invoker
set search_path = ''
as $$ select private.update_my_phone(p_phone) $$;

create function public.ack_alert(p_alert_id uuid)
returns public.alerts
language sql
security invoker
set search_path = ''
as $$ select private.ack_alert(p_alert_id) $$;

create function public.close_alert(p_alert_id uuid, p_reason text)
returns public.alerts
language sql
security invoker
set search_path = ''
as $$ select private.close_alert(p_alert_id, p_reason) $$;

revoke all on function public.update_my_profile(text) from public, anon, authenticated;
revoke all on function public.update_my_phone(text) from public, anon, authenticated;
revoke all on function public.ack_alert(uuid) from public, anon, authenticated;
revoke all on function public.close_alert(uuid, text) from public, anon, authenticated;
grant execute on function public.update_my_profile(text) to authenticated;
grant execute on function public.update_my_phone(text) to authenticated;
grant execute on function public.ack_alert(uuid) to authenticated;
grant execute on function public.close_alert(uuid, text) to authenticated;
