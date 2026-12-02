-- 안부등 클라우드 시험 수신용 표. Supabase 프로젝트 anbu-light (서울).
-- 접근은 서버 키를 쓰는 수신 함수와 대시보드만. 공개 키로는 읽고 쓸 수 없다.

create table public.devices (
  device_id text primary key,
  token_hash text not null,  -- 토큰의 SHA-256 (16진수). 토큰 원문은 저장하지 않는다.
  created_at timestamptz not null default now()
);

create table public.records (
  device_id text not null references public.devices (device_id),
  boot_id bigint not null,
  seq bigint not null,
  type text not null,
  name text,
  value integer,
  temp_c real,
  humidity real,
  simulated boolean,
  uptime_ms bigint,
  t_ms bigint,
  test_mode boolean not null,
  fw text,
  data jsonb not null,  -- 받은 기록 원문
  received_at timestamptz not null default now(),
  primary key (device_id, boot_id, seq)
);

-- 형식이 틀린 기록. 묶음 전체를 거절하면 기기 전송이 막히므로 따로 둔다.
create table public.rejected_records (
  id bigint generated always as identity primary key,
  device_id text not null,
  data jsonb,
  received_at timestamptz not null default now()
);

alter table public.devices enable row level security;
alter table public.records enable row level security;
alter table public.rejected_records enable row level security;

revoke all on public.devices, public.records, public.rejected_records from anon, authenticated;
