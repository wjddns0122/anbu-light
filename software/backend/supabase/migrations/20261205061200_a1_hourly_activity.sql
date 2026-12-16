-- A1 시간대별 활동·온습도 집계.
-- 설계: software/ai/docs/A1_시간대별_집계_설계.md 2.1절, 3~5절, 7~8절.
-- 요약 표 hourly_activity를 예약 작업(Supabase Cron, pg_cron)이 1분마다 원본 기록(records)에서 다시 계산한다.
-- 수신 경로(수신 함수와 records 트리거)는 바꾸지 않는다. 집계가 실패해도 수신과 B3 알림에는 영향이 없다.
-- 한 행은 (가구, KST 정시) 한 칸이다. 가구는 기록의 발생 시각에 기기가 배정돼 있던 가구다 (device_assignments).

-- pg_cron은 확장 정의(pg_cron.control)가 schema를 pg_catalog로 고정하고 옮길 수 없다.
-- 그래서 B2 규칙 "확장은 with schema extensions"의 예외다. 확장이 만드는 cron schema는 앱 역할에 열지 않는다.
create extension if not exists pg_cron with schema pg_catalog;

-- 재계산은 받은 시각으로 원본을 고른다. records에는 기본 키 말고 색인이 없었다.
create index records_received_at_idx on public.records (received_at);

create table public.hourly_activity (
  household_id uuid not null references public.households (id) on delete cascade,
  hour timestamptz not null,                -- KST 정시가 시작되는 순간
  motion integer not null,                  -- 실제 모드 motion 가운데 value 1(감지 시작)의 수
  temp numeric(4,1)[],                      -- 온도 [최저, 평균, 최고]. 통계에 쓸 env가 없으면 null
  hum numeric(4,1)[],                       -- 습도 [최저, 평균, 최고]
  covered_min integer not null,             -- 기록 칸이면서 유실 칸이 아닌 5분 칸의 수 × 5
  test_n integer not null,                  -- 통계에서 뺀 시험 모드 기록의 수
  last_motion_at timestamptz,               -- 그 시간의 마지막 감지 시작 시각
  alive_slots integer not null,             -- 실제 모드 기록이 있는 5분 칸 비트 (비트 i = 정시 + 5i분)
  lost_slots integer not null,              -- seq 빈 번호로 빠진 기록이 있을 수 있는 5분 칸 비트
  updated_at timestamptz not null default now(),
  primary key (household_id, hour)
);

-- [p_from, p_to)와 겹치는 시간 칸을 원본에서 다시 계산해 표에 맞추고, 바뀐 행 수(넣기 + 고치기 + 지우기)를 돌려준다.
-- 인자가 없으면 [지금 − 74시간의 정시, 지금의 정시 + 2시간)이다 (설계 4.1절). 운영자는 범위를 넣어 지난 칸을 다시 계산한다.
-- 범위는 바깥쪽 KST 정시로 넓힌다. 정시가 아닌 경계로 계산하면 경계 시간 칸을 일부 기록만으로 덮어쓰거나 지우기 때문이다.
-- 시간 계산은 세션 시간대와 상관없게 '72 hours'처럼 시간 단위로 쓰고, 칸은 Asia/Seoul로 자른다.
create function private.refresh_hourly_activity(
  p_from timestamptz default null,
  p_to timestamptz default null
)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  v_from timestamptz := pg_catalog.date_trunc('hour',
    coalesce(p_from, pg_catalog.now() - interval '74 hours'), 'Asia/Seoul');
  v_to timestamptz := coalesce(
    pg_catalog.date_trunc('hour', p_to - interval '1 microsecond', 'Asia/Seoul') + interval '1 hour',
    pg_catalog.date_trunc('hour', pg_catalog.now(), 'Asia/Seoul') + interval '2 hours');
  changed integer;
begin
  -- 예약 실행과 운영자의 수동 실행이 겹치면 차례로 돈다.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('private.refresh_hourly_activity'));

  with picked as (
    -- 발생 시각이 [v_from, v_to)인 기록은 모두 [v_from − 5분, v_to + 72시간)에 받았다 (발생 시각 범위, 설계 4.2절).
    select r.device_id, r.boot_id, r.seq, r.type, r.name, r.value, r.temp_c, r.humidity, r.simulated,
      r.test_mode, r.uptime_ms, r.t_ms, r.received_at
    from public.records r
    where r.received_at >= v_from - interval '5 minutes'
      and r.received_at < v_to + interval '72 hours'
  ),
  previous as (
    -- 부팅마다 고른 기록의 첫 번호 바로 앞 기록. 범위보다 먼저 받았어도 빈 번호를 같은 값으로 찾게 한다 (5.2절).
    select p.*
    from (
      select distinct on (k.device_id, k.boot_id) k.device_id, k.boot_id, k.seq
      from picked k
      order by k.device_id, k.boot_id, k.seq
    ) f
    cross join lateral (
      select r.device_id, r.boot_id, r.seq, r.type, r.name, r.value, r.temp_c, r.humidity, r.simulated,
        r.test_mode, r.uptime_ms, r.t_ms, r.received_at
      from public.records r
      where r.device_id = f.device_id
        and r.boot_id = f.boot_id
        and r.seq < f.seq
      order by r.seq desc
      limit 1
    ) p
  ),
  following as (
    -- 부팅마다 고른 기록의 마지막 번호 바로 뒤 기록. 범위 끝 + 72시간 뒤에 받았어도 마지막 기록 뒤의 빈 번호를
    -- 같은 값으로 찾게 한다. 발생 시각이 있으면 늘 v_to 뒤라 집계 대상(facts)에는 들어가지 않는다.
    select n.*
    from (
      select distinct on (k.device_id, k.boot_id) k.device_id, k.boot_id, k.seq
      from picked k
      order by k.device_id, k.boot_id, k.seq desc
    ) l
    cross join lateral (
      select r.device_id, r.boot_id, r.seq, r.type, r.name, r.value, r.temp_c, r.humidity, r.simulated,
        r.test_mode, r.uptime_ms, r.t_ms, r.received_at
      from public.records r
      where r.device_id = l.device_id
        and r.boot_id = l.boot_id
        and r.seq > l.seq
      order by r.seq
      limit 1
    ) n
  ),
  src as (
    -- 발생 시각은 t_ms가 [받은 시각 − 72시간, 받은 시각 + 5분] 안일 때만 정한다.
    -- case 안에서 범위를 먼저 확인해야 극단값에서 to_timestamp가 오류를 내지 않는다 (where는 평가 순서가 정해져 있지 않다).
    select x.device_id, x.boot_id, x.seq, x.type, x.name, x.value, x.temp_c, x.humidity, x.simulated,
      x.test_mode, x.uptime_ms,
      case
        when x.t_ms >= extract(epoch from x.received_at - interval '72 hours') * 1000
         and x.t_ms <= extract(epoch from x.received_at + interval '5 minutes') * 1000
        then pg_catalog.to_timestamp(x.t_ms / 1000.0)
      end as event_at
    from (select * from picked union all select * from previous union all select * from following) x
  ),
  gaps as (
    -- 같은 부팅에서 seq 순서로 앞 기록 P와 지금 기록 N 사이에 빈 번호가 있으면 [P 발생, N 발생]이 유실 구간이다.
    -- P의 발생 시각이 없으면 uptime_ms 차이로, P가 없고 N.seq > 1이면 부팅 시각(N 발생 − N.uptime_ms)부터로 잡는다.
    -- uptime_ms는 펌웨어 millis()의 범위(0~4294967295)일 때만 쓴다. 잘못된 값 하나로 시각 계산이 범위를 넘어
    -- 작업 전체가 실패하지 않게 case 안에서 먼저 검사한다. 시작이 끝보다 늦으면(P가 N보다 늦거나 uptime_ms 차이가
    -- 음수) 표시하지 않는다 (lost의 gap_from <= gap_to).
    select n.device_id,
      case
        when n.prev_seq is null then
          case when n.uptime_ms between 0 and 4294967295 then n.event_at - n.uptime_ms * interval '1 millisecond' end
        when n.prev_at is not null then n.prev_at
        when n.uptime_ms between 0 and 4294967295 and n.prev_uptime between 0 and 4294967295 then
          n.event_at - (n.uptime_ms - n.prev_uptime) * interval '1 millisecond'
      end as gap_from,
      n.event_at as gap_to
    from (
      select s.device_id, s.seq, s.event_at, s.uptime_ms,
        pg_catalog.lag(s.seq) over w as prev_seq,
        pg_catalog.lag(s.event_at) over w as prev_at,
        pg_catalog.lag(s.uptime_ms) over w as prev_uptime
      from src s
      window w as (partition by s.device_id, s.boot_id order by s.seq)
    ) n
    where n.event_at is not null
      and (n.seq > n.prev_seq + 1 or (n.prev_seq is null and n.seq > 1))
  ),
  lost as (
    -- 유실 구간을 배정 구간마다 잘라, 그 가구 몫과 겹치는 5분 칸을 모두 켠다. 기록 칸(facts)처럼 시각으로 가구를 정하므로,
    -- 이동 시각이 5분 칸 중간이면 그 칸은 두 가구 모두 켜질 수 있다. 길이 0 구간 [T, T)은 어떤 시각도 덮지 않으므로 뺀다.
    select a.household_id,
      pg_catalog.date_trunc('hour', t.slot_start, 'Asia/Seoul') as hour,
      pg_catalog.bit_or(1 << pg_catalog.floor(
        extract(epoch from t.slot_start - pg_catalog.date_trunc('hour', t.slot_start, 'Asia/Seoul')) / 300)::integer) as bits
    from gaps g
    join public.device_assignments a
      on a.device_id = g.device_id
     and a.valid_from <= g.gap_to
     and (a.valid_to is null or (a.valid_to > g.gap_from and a.valid_to > a.valid_from))
    cross join lateral pg_catalog.generate_series(
      pg_catalog.date_bin('5 minutes', greatest(g.gap_from, a.valid_from, v_from), '2000-01-01 00:00:00+00'::timestamptz),
      least(g.gap_to, v_to, a.valid_to - interval '1 microsecond'),
      interval '5 minutes'
    ) as t(slot_start)
    where g.gap_from is not null
      and g.gap_from <= g.gap_to
    group by 1, 2
  ),
  facts as (
    -- 집계 대상 기록(env, motion, sht31_error)에 발생 시각의 가구를 붙인다. 맞는 배정 구간이 없으면 뺀다.
    select a.household_id,
      pg_catalog.date_trunc('hour', s.event_at, 'Asia/Seoul') as hour,
      s.event_at, s.type, s.value, s.test_mode,
      s.temp_c::double precision as temp, s.humidity::double precision as hum,
      coalesce(not s.test_mode and s.type = 'env' and s.simulated is not true
        and s.temp_c between -40 and 125 and s.humidity between 0 and 100, false) as stat_ok
    from src s
    join public.device_assignments a
      on a.device_id = s.device_id
     and s.event_at >= a.valid_from
     and (a.valid_to is null or s.event_at < a.valid_to)
    where s.event_at >= v_from
      and s.event_at < v_to
      and (s.type in ('env', 'motion') or (s.type = 'event' and s.name = 'sht31_error'))
  ),
  agg as (
    select f.household_id, f.hour,
      (pg_catalog.count(*) filter (where not f.test_mode and f.type = 'motion' and f.value = 1))::integer as motion,
      pg_catalog.max(f.event_at) filter (where not f.test_mode and f.type = 'motion' and f.value = 1) as last_motion_at,
      coalesce(pg_catalog.bit_or(1 << pg_catalog.floor(extract(epoch from f.event_at - f.hour) / 300)::integer)
        filter (where not f.test_mode), 0) as alive_slots,
      (pg_catalog.count(*) filter (where f.test_mode))::integer as test_n,
      case when pg_catalog.count(*) filter (where f.stat_ok) > 0 then
        array[pg_catalog.min(f.temp) filter (where f.stat_ok), pg_catalog.avg(f.temp) filter (where f.stat_ok),
              pg_catalog.max(f.temp) filter (where f.stat_ok)]::numeric(4,1)[]
      end as temp,
      case when pg_catalog.count(*) filter (where f.stat_ok) > 0 then
        array[pg_catalog.min(f.hum) filter (where f.stat_ok), pg_catalog.avg(f.hum) filter (where f.stat_ok),
              pg_catalog.max(f.hum) filter (where f.stat_ok)]::numeric(4,1)[]
      end as hum
    from facts f
    group by f.household_id, f.hour
  ),
  result as (
    select g.household_id, g.hour, g.motion, g.temp, g.hum,
      (5 * pg_catalog.bit_count((g.alive_slots & ~coalesce(l.bits, 0))::bit(12)))::integer as covered_min,
      g.test_n, g.last_motion_at, g.alive_slots, coalesce(l.bits, 0) as lost_slots
    from agg g
    left join lost l on l.household_id = g.household_id and l.hour = g.hour
  ),
  upserted as (
    -- 값이 같으면 행을 다시 쓰지 않는다.
    insert into public.hourly_activity as h
      (household_id, hour, motion, temp, hum, covered_min, test_n, last_motion_at, alive_slots, lost_slots)
    select household_id, hour, motion, temp, hum, covered_min, test_n, last_motion_at, alive_slots, lost_slots
    from result
    on conflict (household_id, hour) do update set
      motion = excluded.motion,
      temp = excluded.temp,
      hum = excluded.hum,
      covered_min = excluded.covered_min,
      test_n = excluded.test_n,
      last_motion_at = excluded.last_motion_at,
      alive_slots = excluded.alive_slots,
      lost_slots = excluded.lost_slots,
      updated_at = pg_catalog.now()
    where (h.motion, h.temp, h.hum, h.covered_min, h.test_n, h.last_motion_at, h.alive_slots, h.lost_slots)
      is distinct from
      (excluded.motion, excluded.temp, excluded.hum, excluded.covered_min, excluded.test_n,
       excluded.last_motion_at, excluded.alive_slots, excluded.lost_slots)
    returning 1
  ),
  deleted as (
    -- 범위 안에서 더는 근거 기록이 없는 행 (배정 이력을 고쳤거나 원본이 지워진 경우).
    delete from public.hourly_activity h
    where h.hour >= v_from
      and h.hour < v_to
      and not exists (select 1 from result r where r.household_id = h.household_id and r.hour = h.hour)
    returning 1
  )
  select (select pg_catalog.count(*) from upserted) + (select pg_catalog.count(*) from deleted)
  into changed;

  return changed;
end;
$$;

revoke all on function private.refresh_hourly_activity(timestamptz, timestamptz) from public;

alter table public.hourly_activity enable row level security;

revoke all on table public.hourly_activity from public, anon, authenticated, service_role;

-- 쓰기는 계산 함수(소유자 postgres로 도는 예약 작업)만 한다. 서버 코드(Edge Function)는 읽기만 한다.
grant select on table public.hourly_activity to authenticated, service_role;

create policy "members read hourly activity of their households"
on public.hourly_activity for select to authenticated
using (household_id in (select private.member_household_ids()));

-- 예약 작업. 시각은 pg_cron 기본값인 UTC 기준이다 (18:30 UTC = 03:30 KST).
-- pg_cron은 실행 기록(cron.job_run_details)을 지우지 않으므로 7일이 지난 기록을 날마다 지운다 (pg_cron README).
select cron.schedule('a1-refresh-hourly-activity', '* * * * *', 'select private.refresh_hourly_activity()');
select cron.schedule('cron-delete-run-details', '30 18 * * *',
  'delete from cron.job_run_details where end_time < now() - interval ''7 days''');
