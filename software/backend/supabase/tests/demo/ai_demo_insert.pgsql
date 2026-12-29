-- AI 시연용 가구 여섯 곳과 두 주 치 지어낸 자료를 넣는다. 마이그레이션이 아니다.
-- 쓰는 법: software/backend/docs/AI_시연_준비.md. 이 파일 전체를 Supabase SQL Editor에 붙여 넣고 실행한다.
-- 바꿀 곳은 아래 이메일 두 줄뿐이다. 실제 이메일은 저장소에 적지 않는다.
-- 다시 실행하면 시연 자료를 지우고 그때 시각에 맞춰 새로 넣는다. 가구 ID는 늘 같다.
-- 블록 하나로 되어 있어 전부 되거나 전혀 안 된다. 시험: supabase/tests/database/ai_demo_data.test.sql (이 파일을 그대로 돌린다)
do $ai_demo$
declare
  -- ▼▼ 바꿀 곳 ▼▼  Authentication 화면에서 먼저 만든 계정
  staff_email    constant text := 'demo-staff@example.com';
  guardian_email constant text := 'demo-guardian@example.com';
  -- ▲▲ 바꿀 곳 ▲▲

  homes constant uuid[] := array(
    select ('a1de0000-0000-4000-8000-00000000000' || n)::uuid from generate_series(1, 6) n);
  devs constant text[] := array(select 'ai-demo-' || n from generate_series(1, 6) n);
  -- 한국 시간 0시부터 23시까지, 시간마다 움직임이 많은 정도
  bands constant numeric[] := '{0,0,0,0,0,0,0.5,1,1,0.8,0.7,0.7,0.9,0.7,0.6,0.6,0.7,0.8,1,0.9,0.7,0.5,0,0}';

  today constant timestamptz := date_trunc('day', now(), 'Asia/Seoul');
  -- 열린 알림을 둘 날. 12시 45분이 지났으면 오늘, 아니면 어제
  open_day constant integer := case when now() >= today + interval '12 hours 45 minutes' then 0 else 1 end;
  -- A1 예약 작업이 원본에서 다시 계산하는 범위의 시작. 이 뒤는 records로, 앞은 hourly_activity로 넣는다
  raw_from constant timestamptz := date_trunc('hour', now() - interval '74 hours', 'Asia/Seoul');

  staff_id uuid;
  guardian_id uuid;
  person uuid;
  tbl record;
  home record;
  plan record;
  alert uuid;
  alert_count integer := 0;
  made timestamptz;
  happened timestamptz;
  ended timestamptz;
  moved timestamptz;
  still tstzmultirange[] := array_fill('{}'::tstzmultirange, array[6]);  -- 움직임이 없는 때
  gone tstzmultirange[] := array_fill('{}'::tstzmultirange, array[6]);   -- 기록이 없는 때
  cold tstzmultirange[] := array_fill('{}'::tstzmultirange, array[6]);   -- 집이 추운 때
  hour_at timestamptz;
  stop_at timestamptz;
  clock integer;
  moves integer;
  temp numeric;
  next_seq bigint;
  added integer;
begin
  -- 상태 계산 예약 작업(A1, B5)과 겹치지 않게 차례를 기다린다. 두 작업이 스스로 쓰는 잠금과 같다.
  perform pg_advisory_xact_lock(hashtext('private.refresh_hourly_activity'));
  perform pg_advisory_xact_lock(hashtext('private.refresh_device_status'));

  -- 1. 계정 확인. 하나라도 어긋나면 아무것도 바꾸지 않는다.
  select u.id into staff_id from auth.users u where lower(u.email) = lower(btrim(staff_email));
  select u.id into guardian_id from auth.users u where lower(u.email) = lower(btrim(guardian_email));
  if staff_id is null or guardian_id is null then
    raise exception '넣지 않음: % 이메일의 계정이 없습니다. Authentication 화면에서 먼저 만드십시오.',
      case when staff_id is null then '담당자' else '보호자' end;
  end if;
  if staff_id = guardian_id then
    raise exception '넣지 않음: 담당자와 보호자는 다른 계정이어야 합니다.';
  end if;
  foreach person in array array[staff_id, guardian_id] loop
    if exists (select 1 from public.household_members hm where hm.member_id = person and hm.household_id <> all (homes)) then
      raise exception '넣지 않음: % 계정이 이미 다른 가구에 배정되어 있습니다. 시연용 새 계정을 쓰십시오.',
        case when person = staff_id then '담당자' else '보호자' end;
    end if;
    if exists (select 1 from public.push_tokens t where t.member_id = person)
      or exists (select 1 from public.member_phones p where p.member_id = person)
      or (not exists (select 1 from public.household_members hm where hm.member_id = person)
        and exists (select 1 from public.members m where m.id = person and (m.role = 'staff' or m.display_name is not null)))
    then
      raise exception '넣지 않음: % 계정을 이미 쓰고 있습니다 (역할, 이름, 연락처, 앱 알림 가운데 하나가 있음). 시연용 새 계정을 쓰십시오.',
        case when person = staff_id then '담당자' else '보호자' end;
    end if;
  end loop;

  -- 2. 전에 넣은 시연 자료 지우기 (다시 실행한 경우). ai_demo_delete.pgsql과 같은 순서다.
  perform 1 from public.devices d where d.device_id = any (devs) for update;
  update public.members m
  set role = 'guardian', display_name = null
  where m.id in (select hm.member_id from public.household_members hm where hm.household_id = any (homes))
    and not exists (select 1 from public.household_members hm where hm.member_id = m.id and hm.household_id <> all (homes));
  for tbl in
    select c.relname as name, min(a.attname) filter (where a.attname = 'alert_id') as by_alert,
      string_agg(case a.attname
        when 'alert_id' then 'alert_id in (select id from public.alerts where household_id = any ($1))'
        when 'household_id' then 'household_id = any ($1)'
        when 'device_id' then 'device_id = any ($2)'
        else 'id = any ($1)' end, ' or ') as mine
    from pg_class c
    join pg_attribute a on a.attrelid = c.oid and not a.attisdropped
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
      and (a.attname in ('alert_id', 'household_id', 'device_id') or (c.relname = 'households' and a.attname = 'id'))
    group by c.relname
    order by by_alert nulls last, c.relname = 'households', c.relname = 'devices', c.relname
  loop
    execute format('delete from public.%I where %s', tbl.name, tbl.mine) using homes, devs;
  end loop;

  -- 3. 가구, 사람, 기기. 토큰 해시는 쓸 수 없는 값이라 이 기기 ID로는 수신 함수를 부를 수 없다.
  -- 특보구역 코드는 넣지 않는다 (B10이 온도 알림을 기관 단계로 올리지 않는다).
  insert into public.households (id, alias, agency_name)
  select homes[n], '시연 ' || n || '호', '시연 기관' from generate_series(1, 6) n;
  insert into public.members (id, role, display_name) values
    (staff_id, 'staff', '시연 담당자'), (guardian_id, 'guardian', '시연 보호자')
  on conflict (id) do update set role = excluded.role, display_name = excluded.display_name;
  insert into public.household_members (member_id, household_id)
  select p.id, h.id from unnest(array[staff_id, guardian_id]) p(id) cross join unnest(homes) h(id);
  insert into public.household_settings (household_id, idle_limit_min) select h.id, 240 from unnest(homes) h(id);
  insert into public.devices (device_id, token_hash, household_id)
  select devs[n], 'ai-demo-no-token', homes[n] from generate_series(1, 6) n;
  update public.device_assignments set valid_from = today - interval '312 hours' where device_id = any (devs);

  -- 4. 알림과 처리 기록. day는 며칠 전, at은 한국 시간이고, 나머지 숫자는 알림이 생긴 뒤 몇 분인지다.
  for plan in
    select * from (values
      -- n, kind,        stage,      state,             day,      at,      보호자, 담당자, 방문 요청(누가), 방문 결과, 종료(누가), 사유
      (2, 'no_response', 'agency',   'open',            open_day, '12:05', null, null, null, null,       null, null, null,       null),
      (3, 'temp_low',    'guardian', 'acknowledged',    open_day, '06:40', 12,   null, null, null,       null, null, null,       null),
      (4, 'no_response', 'agency',   'visit_requested', 1,        '13:05', 15,   null, 20,   'guardian', null, null, null,       null),
      (5, 'offline',     'agency',   'open',            open_day, '05:50', null, null, null, null,       null, null, null,       null),
      -- 최근 7일
      (6, 'no_response', 'guardian', 'closed',          2,        '13:05', 22,   null, null, null,       null, 31,   'guardian', 'normal'),
      (6, 'no_response', 'agency',   'closed',          3,        '14:05', null, 38,   40,   'staff',    100,  100,  'staff',    'hospital'),
      (3, 'temp_low',    'guardian', 'closed',          4,        '05:20', null, null, null, null,       null, 70,   'system',   'normal'),
      (5, 'offline',     'guardian', 'closed',          4,        '13:00', null, null, null, null,       null, 60,   'system',   'device_issue'),
      (1, 'no_response', 'guardian', 'closed',          5,        '14:05', 9,    null, null, null,       null, 20,   'guardian', 'outing'),
      (4, 'emergency',   'agency',   'closed',          6,        '10:12', 2,    null, null, null,       null, 5,    'guardian', 'false_alarm'),
      -- 그 전 7일
      (6, 'no_response', 'guardian', 'closed',          8,        '14:05', 12,   null, null, null,       null, 25,   'guardian', 'outing'),
      (2, 'no_response', 'guardian', 'closed',          9,        '15:05', 14,   null, null, null,       null, 26,   'guardian', 'normal'),
      (1, 'temp_low',    'guardian', 'closed',          10,       '05:20', null, null, null, null,       null, 70,   'system',   'normal'),
      (4, 'no_response', 'agency',   'closed',          12,       '14:05', null, 35,   50,   'staff',    95,   95,   'staff',    'hospital')
    ) v(n, kind, stage, state, day, at, guardian_min, staff_min, visit_min, visit_by, result_min, closed_min, closed_by, reason)
  loop
    happened := today - make_interval(hours => 24 * plan.day) + plan.at::interval;
    made := happened + case plan.kind when 'offline' then interval '1 hour' else interval '5 seconds' end;
    ended := made + make_interval(mins => plan.closed_min);
    -- 움직임은 시간마다 50분에 끝나고 밤(22~6시)에는 없다. 무응답은 마지막 움직임 4시간 뒤 확인을 시작하고 15분 뒤 생긴다.
    moved := case
      when plan.kind = 'no_response' then happened - interval '4 hours 15 minutes'
      when plan.at < '07:00' then date_trunc('day', happened, 'Asia/Seoul') - interval '130 minutes'
      else date_trunc('hour', happened, 'Asia/Seoul') - interval '10 minutes'
    end;
    alert_count := alert_count + 1;

    -- alert_no를 직접 넣어 실제 알림의 번호를 건너뛰지 않게 한다.
    insert into public.alerts (alert_no, household_id, kind, stage, state, test_mode, device_id, occurred_at, created_at,
      last_motion_at, check_started_at, closed_at, close_reason)
    overriding system value
    values (900000 + alert_count, homes[plan.n], plan.kind, plan.stage, plan.state, false, devs[plan.n], happened, made,
      moved, case plan.kind when 'no_response' then happened - interval '15 minutes' end, ended, plan.reason)
    returning id into alert;

    insert into public.alert_actions (alert_id, actor, member_id, type, created_at)
    select alert, case when x.who = 'system' then 'system' else 'member' end,
      case x.who when 'staff' then staff_id when 'guardian' then guardian_id end, x.type, made + x.after
    from (values
      ('system', 'notified_guardian', interval '3 seconds'),
      ('system', 'notified_agency', case
        when plan.stage = 'guardian' then null
        when plan.kind = 'emergency' then interval '0'
        when plan.kind = 'offline' then interval '5 hours'
        else make_interval(mins => least(plan.visit_min, 30), secs => 1) end),
      ('guardian', 'acknowledged', make_interval(mins => plan.guardian_min)),
      ('staff', 'acknowledged', make_interval(mins => plan.staff_min)),
      (plan.visit_by, 'visit_requested', make_interval(mins => plan.visit_min)),
      ('system', 'check_ok_late', case when plan.state = 'visit_requested' then interval '35 minutes' end),
      ('system', 'temp_normal', case when plan.kind = 'temp_low' then ended - made end),
      ('system', 'reconnected', case when plan.kind = 'offline' then ended - made end),
      ('staff', 'visit_result', make_interval(mins => plan.result_min)),
      (plan.closed_by, 'closed', ended - made + interval '1 second')
    ) x(who, type, after)
    where x.after is not null;

    if plan.result_min is not null then
      -- notify_guardian이 거짓이라 방문 결과 푸시를 부르지 않는다.
      insert into public.visit_results (alert_id, member_id, visited_at, met_with, reason, notify_guardian, created_at)
      values (alert, staff_id, ended - interval '10 minutes', 'family', plan.reason, false, ended);
    end if;

    if plan.kind = 'no_response' then
      still[plan.n] := still[plan.n] + tstzmultirange(tstzrange(moved + interval '1 minute',
        case when plan.state = 'open' then null else happened end));
    elsif plan.kind = 'offline' then
      gone[plan.n] := gone[plan.n] + tstzmultirange(tstzrange(happened, ended));
      if ended is null then
        stop_at := happened - interval '5 seconds';  -- 열린 구간은 8번의 B5 계산이 만든다
      else
        insert into public.device_offline_spans (device_id, household_id, started_at, ended_at, test_mode)
        values (devs[plan.n], homes[plan.n], happened, ended, false);
      end if;
    elsif plan.kind = 'temp_low' then
      cold[plan.n] := cold[plan.n] + tstzmultirange(tstzrange(happened, ended));
    end if;
  end loop;

  -- 5. 푸시 호출 취소. 알림을 넣으면 B6 트리거가 pg_net 대기열에 요청을 넣는다. 커밋 전이라 아직 나가지 않았으므로 지운다.
  -- 시연 보호자는 앱 알림 토큰이 없어, 지우지 못해도 휴대폰으로 가는 것은 없다.
  begin
    delete from net.http_request_queue q
    using public.alerts a
    where a.household_id = any (homes)
      and position(convert_to(a.id::text, 'UTF8') in q.body) > 0;
  exception when insufficient_privilege or undefined_table or undefined_column then
    raise notice '푸시 호출을 취소하지 못했습니다. 받을 휴대폰이 없어 그대로 두어도 됩니다.';
  end;

  -- 6. 두 주 치 활동과 온습도
  for home in
    select v.*, case v.n when 5 then stop_at else now() - interval '15 seconds' end as last_at
    from (values
      -- n, 시간당 움직임(그 전 7일), (최근 7일), 온도, 습도
      (1, 4.0, 4.2, 22.0, 44), (2, 3.6, 3.2, 21.0, 41), (3, 3.0, 4.4, 17.4, 38),
      (4, 4.6, 4.0, 21.6, 46), (5, 3.4, 3.4, 20.8, 43), (6, 6.4, 3.2, 22.6, 40)
    ) v(n, before_rate, recent_rate, temp_c, humidity)
  loop
    next_seq := 0;
    hour_at := today - interval '312 hours';
    while hour_at <= home.last_at loop
      clock := extract(hour from hour_at at time zone 'Asia/Seoul');
      moves := case when still[home.n] @> hour_at + interval '49 minutes' then 0 else round(bands[clock + 1]
        * case when hour_at < today - interval '144 hours' then home.before_rate else home.recent_rate end
        * (0.8 + abs(hashtext(home.n || ':' || extract(epoch from hour_at)::bigint)::bigint) % 41 / 100.0)) end;
      temp := case when cold[home.n] @> hour_at + interval '30 minutes' then 14.3
        else home.temp_c + round(sin((clock - 9) / 24.0 * 2 * pi())::numeric, 1) end;

      if hour_at < raw_from then
        insert into public.hourly_activity (household_id, hour, motion, temp, hum, covered_min, test_n, last_motion_at,
          alive_slots, lost_slots)
        select homes[home.n], hour_at, moves, array[temp - 0.2, temp, temp + 0.2],
          array[home.humidity - 1, home.humidity, home.humidity + 1], 60, 0,
          case when moves > 0 then hour_at + interval '50 minutes' end, 4095, 0
        where not gone[home.n] @> hour_at + interval '30 minutes';
      else
        -- 움직임(value 1)은 그 시간의 50분까지 고르게, 온습도는 15분마다 넣는다. 5분마다 기록이 있어야 "기록이 있는 시간"이
        -- 되므로 나머지 칸은 움직임 끝(value 0, 횟수로 세지 않음)으로 채운다. 온습도가 많으면 B5의 1분 작업이 느려진다.
        -- seq는 빈 번호 없이 잇는다 (비면 유실로 센다).
        insert into public.records (device_id, boot_id, seq, type, value, temp_c, humidity, simulated, t_ms, test_mode, fw,
          received_at, data)
        select devs[home.n], 1, next_seq + row_number() over (order by e.at), e.type,
          e.value, case e.type when 'env' then temp end,
          case e.type when 'env' then home.humidity end, case e.type when 'env' then false end,
          extract(epoch from e.at) * 1000, false, 'demo', e.at + interval '5 seconds', '{"demo": true}'
        from (
          select case when i % 3 = 0 then 'env' else 'motion' end as type, case when i % 3 > 0 then 0 end as value,
            hour_at + i * interval '5 minutes' + interval '1 minute' as at
          from generate_series(0, 11) i
          union all
          select 'motion', 1, hour_at + interval '50 minutes' * i / moves from generate_series(1, moves) i
        ) e
        where e.at < home.last_at;
        get diagnostics added = row_count;
        next_seq := next_seq + added;
      end if;
      hour_at := hour_at + interval '1 hour';
    end loop;

    -- 마지막 수신. 5호는 끊긴 시각, 나머지는 지금이다.
    insert into public.records (device_id, boot_id, seq, type, temp_c, humidity, simulated, t_ms, test_mode, fw, received_at, data)
    values (devs[home.n], 1, next_seq + 1, 'env', temp, home.humidity, false, extract(epoch from home.last_at) * 1000,
      false, 'demo', home.last_at + interval '5 seconds', '{"demo": true}');
  end loop;

  -- 7. 5호를 뺀 기기의 기록을 4분마다 이어 넣는 예약 작업. 10분 동안 기록이 없으면 끊김이 되기 때문이다.
  -- 온습도는 15분마다, 나머지는 움직임 끝(value 0). 움직임은 어제 같은 시간의 횟수만큼 더한다 (2호는 넣지 않는다).
  -- 3주가 지나면 스스로 아무것도 넣지 않는다.
  perform cron.schedule('ai-demo-keepalive', '*/4 * * * *', format($job$
    insert into public.records (device_id, boot_id, seq, type, value, temp_c, humidity, simulated, t_ms, test_mode, fw, received_at, data)
    select d.device_id, 1, last.seq + k.i, k.type, k.value, case k.type when 'env' then v.temp_c end,
      case k.type when 'env' then v.humidity end, case k.type when 'env' then false end,
      extract(epoch from now()) * 1000 - 5000 + k.i, false, 'demo', now(), '{"demo": true}'
    from (values ('ai-demo-1', 22.0, 44, true), ('ai-demo-2', 21.0, 41, false), ('ai-demo-3', 14.3, 38, true),
      ('ai-demo-4', 21.6, 46, true), ('ai-demo-6', 22.6, 40, true)) v(device_id, temp_c, humidity, moving)
    join public.devices d on d.device_id = v.device_id
    cross join lateral (select max(r.seq) as seq from public.records r where r.device_id = d.device_id and r.boot_id = 1) last
    cross join lateral (values
      (1, case when mod(extract(minute from now())::integer, 15) < 4 then 'env' else 'motion' end,
        case when mod(extract(minute from now())::integer, 15) < 4 then null else 0 end),
      (2, 'motion', 1)) k(i, type, value)
    where now() < %L::timestamptz
      and (k.i = 1 or (v.moving and random() * 20 < (
        select h.motion from public.hourly_activity h
        where h.household_id = d.household_id
          and h.hour = date_trunc('hour', now(), 'Asia/Seoul') - interval '24 hours')))
  $job$, now() + interval '21 days'));

  -- 8. 예약 작업과 같은 계산을 한 번 돌려 화면에 바로 보이게 한다.
  perform private.refresh_hourly_activity();
  perform private.refresh_device_status();
end
$ai_demo$;

-- 결과. 여섯 줄이 나와야 한다. status는 차례로 normal, alert, alert, alert, offline, normal이다.
select s.alias, s.status, s.open_alert_kind, s.open_alert_stage, s.open_alert_state, s.household_id
from public.household_status s
where s.device_id like 'ai-demo-%'
order by s.alias;
