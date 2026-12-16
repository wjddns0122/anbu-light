-- A1 기기 배정 이력. 기록은 발생 시각에 기기가 배정돼 있던 가구에 속한다.
-- 설계: software/ai/docs/A1_시간대별_집계_설계.md 2.2~2.4절, 6절, 7절.
-- 유효 기간 이력(slowly changing dimension 2형)으로 남긴다. 구간은 [valid_from, valid_to) 반열림이고,
-- valid_to가 비어 있으면 지금 배정이다. devices 트리거가 남기므로 B9 등록 함수, Studio, 수신 함수 역할의
-- 어느 경로로 devices.household_id를 바꿔도 이력이 남는다.

-- text 열의 =를 GiST 배제 제약에 쓰려면 btree_gist가 필요하다.
create extension if not exists btree_gist with schema extensions;

-- 가구를 지우면 이력도 함께 지운다 (그 가구의 집계 행도 함께 지워진다). 기기 행은 이력이 남아 있으면 지울 수 없다.
-- 집계 행은 기기가 아니라 가구에 붙어 남으므로, 이력은 B12 보관 일정으로만 지운다 (설계 9절).
create table public.device_assignments (
  id uuid primary key default gen_random_uuid(),
  device_id text not null references public.devices (device_id),
  household_id uuid not null references public.households (id) on delete cascade,
  valid_from timestamptz not null default now(),
  valid_to timestamptz,
  constraint device_assignments_valid_range check (valid_to >= valid_from),
  -- 기기마다 어떤 두 구간도 겹치지 않는다 (PostgreSQL 문서 8.17.10). 길이 0 구간 [T, T)는 빈 범위라 겹치지 않는다.
  constraint device_assignments_no_overlap
    exclude using gist (device_id with =, tstzrange(valid_from, valid_to) with &&)
);

create index device_assignments_household_id_idx on public.device_assignments (household_id);

-- 가구가 바뀌면 열린 구간을 닫고 새 구간을 연다.
-- 바꾼 시각은 now()(트랜잭션 시작 시각)이되, 그 기기 이력의 가장 늦은 시작·끝보다 이르지 않게 한다.
-- 먼저 시작해 devices 행 잠금을 기다린 트랜잭션은 now()가 이미 커밋된 구간의 시작이나 끝보다 이를 수 있다.
-- 그대로 쓰면 check(valid_to >= valid_from) 위반(23514)이나 구간 겹침(23P01)으로 devices 갱신 전체가 실패한다
-- (B3 closed_at과 같은 방어). greatest는 null을 무시한다.
-- 같은 트랜잭션에서 넣고 바로 옮기면 앞 구간은 길이 0이 되고, 어떤 기록도 그 구간에 맞지 않는다.
create function private.track_device_assignment()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  changed_at timestamptz;
begin
  if tg_op = 'UPDATE' and new.household_id is not distinct from old.household_id then
    return null;
  end if;

  select greatest(pg_catalog.now(), pg_catalog.max(a.valid_from), pg_catalog.max(a.valid_to))
  into changed_at
  from public.device_assignments a
  where a.device_id = new.device_id;

  update public.device_assignments
  set valid_to = changed_at
  where device_id = new.device_id
    and valid_to is null;

  if new.household_id is not null then
    insert into public.device_assignments (device_id, household_id, valid_from)
    values (new.device_id, new.household_id, changed_at);
  end if;

  return null;
end;
$$;

revoke all on function private.track_device_assignment() from public;

create trigger devices_track_assignment
after insert or update of household_id on public.devices
for each row
execute function private.track_device_assignment();

-- 이미 배정된 기기는 이 마이그레이션 시각부터 배정된 것으로 둔다. 배정 전 기록이 소급해서 보이지 않게 한다.
insert into public.device_assignments (device_id, household_id, valid_from)
select d.device_id, d.household_id, now()
from public.devices d
where d.household_id is not null;

alter table public.device_assignments enable row level security;

revoke all on table public.device_assignments from public, anon, authenticated, service_role;

-- 수신 함수 역할(service_role)이 devices를 바꾸면 트리거가 이 역할로 이력을 쓴다.
grant select, insert, update, delete on table public.device_assignments to service_role;

-- 앱은 화면에 필요한 열만 읽는다 (최소 공개). devices의 token_hash와 같은 방식이라 select *는 실패한다.
grant select (household_id, valid_from, valid_to) on table public.device_assignments to authenticated;

create policy "members read device assignments of their households"
on public.device_assignments for select to authenticated
using (household_id in (select private.member_household_ids()));
