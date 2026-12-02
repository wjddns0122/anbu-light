create table public.households (
  id uuid primary key default gen_random_uuid(),
  alias text not null check (alias ~ '[^[:space:]]'),
  agency_name text,
  created_at timestamptz not null default now()
);

create table public.members (
  id uuid primary key references auth.users (id) on delete cascade,
  role text not null check (role in ('guardian', 'staff'))
);

create table public.household_members (
  member_id uuid not null references public.members (id) on delete cascade,
  household_id uuid not null references public.households (id) on delete cascade,
  primary key (member_id, household_id)
);

-- 기기 등록(B9) 전에도 기존 기기는 기록을 보낼 수 있다.
alter table public.devices
  add column household_id uuid references public.households (id);

create table public.alerts (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households (id),
  kind text not null check (kind in ('emergency', 'no_response', 'temp_high', 'temp_low', 'offline')),
  stage text not null check (stage in ('guardian', 'agency')),
  state text not null default 'open' check (state in ('open', 'acknowledged', 'visit_requested', 'closed')),
  test_mode boolean not null default true,
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  close_reason text check (close_reason in ('normal', 'outing', 'hospital', 'ems', 'device_issue', 'false_alarm')),
  constraint alerts_close_details_check check (
    (state = 'closed'
      and closed_at is not null
      and closed_at >= created_at
      and close_reason is not null)
    or (state <> 'closed' and closed_at is null and close_reason is null)
  )
);

create table public.alert_actions (
  id uuid primary key default gen_random_uuid(),
  alert_id uuid not null references public.alerts (id),
  member_id uuid references public.members (id) on delete set null,
  type text not null check (type ~ '[^[:space:]]'),
  created_at timestamptz not null default now()
);

create table public.voice_messages (
  household_id uuid not null references public.households (id),
  version integer not null check (version > 0),
  storage_path text not null unique check (storage_path ~ '[^[:space:]]'),
  created_at timestamptz not null default now(),
  primary key (household_id, version)
);

create index household_members_household_id_idx on public.household_members (household_id);
create index devices_household_id_idx on public.devices (household_id);
create index alerts_household_created_at_idx on public.alerts (household_id, created_at);
create index alert_actions_alert_created_at_idx on public.alert_actions (alert_id, created_at);
create index alert_actions_member_id_idx on public.alert_actions (member_id);

alter table public.households enable row level security;
alter table public.members enable row level security;
alter table public.household_members enable row level security;
alter table public.alerts enable row level security;
alter table public.alert_actions enable row level security;
alter table public.voice_messages enable row level security;

-- 앱과 대시보드의 가구별 읽기 권한은 B2에서 연다.
revoke all on table
  public.households, public.members, public.household_members,
  public.alerts, public.alert_actions, public.voice_messages
from public, anon, authenticated, service_role;

grant select, insert, update, delete on table
  public.households, public.members, public.household_members,
  public.alerts, public.alert_actions, public.voice_messages
to service_role;
