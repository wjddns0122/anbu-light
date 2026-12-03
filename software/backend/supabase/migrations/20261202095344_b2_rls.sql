-- B2 접근 제어. 로그인한 앱 사용자(authenticated)는 household_members로 연결된 가구의 데이터를 읽기만 한다.
-- 보호자와 담당자 모두 같은 규칙을 따른다. 상태 변경은 B7 함수(RPC)로 연다.
-- 원본 기록(records, rejected_records)과 기기 토큰 해시는 앱에 열지 않는다.

-- 정책에서 쓰는 도우미는 API에 노출되지 않는 schema에 둔다.
create schema if not exists private;
grant usage on schema private to authenticated;

-- 로그인한 사용자가 연결된 가구 ID.
-- 정책 안에서 household_members의 RLS를 다시 타지 않도록 security definer로 실행한다.
create function private.member_household_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select household_id
  from public.household_members
  where member_id = (select auth.uid())
$$;

revoke all on function private.member_household_ids() from public;
grant execute on function private.member_household_ids() to authenticated;

grant select on table
  public.households, public.members, public.household_members,
  public.alerts, public.alert_actions, public.voice_messages
to authenticated;

-- token_hash는 열지 않는다. 앱은 열 이름을 적어서 읽어야 하며 select *는 실패한다.
grant select (device_id, household_id, created_at) on table public.devices to authenticated;

-- rejected_records의 번호 시퀀스는 B0 때 Supabase의 public schema 기본 권한으로 anon·authenticated에 열렸다.
-- 앱은 이 시퀀스를 쓰지 않으므로 닫는다. 수신 함수가 쓰는 service_role 권한은 그대로 둔다.
revoke all on sequence public.rejected_records_id_seq from public, anon, authenticated;

create policy "members read their households"
on public.households for select to authenticated
using (id in (select private.member_household_ids()));

create policy "members read memberships of their households"
on public.household_members for select to authenticated
using (household_id in (select private.member_household_ids()));

create policy "members read themselves and co-members"
on public.members for select to authenticated
using (
  id = (select auth.uid())
  or id in (
    select hm.member_id
    from public.household_members hm
    where hm.household_id in (select private.member_household_ids())
  )
);

create policy "members read devices of their households"
on public.devices for select to authenticated
using (household_id in (select private.member_household_ids()));

create policy "members read alerts of their households"
on public.alerts for select to authenticated
using (household_id in (select private.member_household_ids()));

create policy "members read actions on alerts of their households"
on public.alert_actions for select to authenticated
using (
  alert_id in (
    select a.id
    from public.alerts a
    where a.household_id in (select private.member_household_ids())
  )
);

create policy "members read voice messages of their households"
on public.voice_messages for select to authenticated
using (household_id in (select private.member_household_ids()));
