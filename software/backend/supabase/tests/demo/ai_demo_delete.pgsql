-- AI 시연용 가구 여섯 곳의 모든 자료와 예약 작업을 지운다. 바꿀 곳은 없다.
-- 쓰는 법: software/backend/docs/AI_시연_준비.md. 이 파일 전체를 Supabase SQL Editor에 붙여 넣고 실행한다.
-- 다른 가구의 행이 하나라도 지워지거나 바뀌면 오류를 내고 전부 되돌린다. 여러 번 실행해도 된다.
-- 시험: supabase/tests/database/ai_demo_data.test.sql (이 파일을 그대로 돌린다)
do $ai_demo$
declare
  homes constant uuid[] := array(
    select ('a1de0000-0000-4000-8000-00000000000' || n)::uuid from generate_series(1, 6) n);
  devs constant text[] := array(select 'ai-demo-' || n from generate_series(1, 6) n);
  tbl record;
  stat record;
  tables jsonb := '[]';
  mine bigint;
  expected jsonb := '{}';  -- 표마다 지울 시연 행 수
  before jsonb;            -- 이 블록 전에 이 트랜잭션이 바꾼 행 수
  restored integer;
begin
  -- 상태 계산 예약 작업(A1, B5)과 이어 넣기 작업이 도중에 끼어들지 않게 한다.
  perform pg_advisory_xact_lock(hashtext('private.refresh_hourly_activity'));
  perform pg_advisory_xact_lock(hashtext('private.refresh_device_status'));
  perform cron.unschedule(j.jobid) from cron.job j where j.jobname = 'ai-demo-keepalive';
  perform 1 from public.devices d where d.device_id = any (devs) for update;

  select coalesce(jsonb_object_agg(s.relname, jsonb_build_array(s.n_tup_ins, s.n_tup_upd, s.n_tup_del)), '{}')
  into before
  from pg_stat_xact_user_tables s where s.schemaname = 'public';

  -- 1. 알림, 가구, 기기로 이어진 표를 모두 찾아 시연 행을 센다. 나중에 생긴 표도 열 이름으로 찾는다.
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
    execute format('select count(*) from public.%I where %s', tbl.name, tbl.mine) into mine using homes, devs;
    expected := expected || jsonb_build_object(tbl.name, mine);
    tables := tables || jsonb_build_object('name', tbl.name, 'mine', tbl.mine);
  end loop;

  -- 2. 시연 계정을 처음 상태(보호자, 이름 없음)로 되돌린다. 다른 가구에도 배정된 사람은 그대로 둔다.
  update public.members m
  set role = 'guardian', display_name = null
  where m.id in (select hm.member_id from public.household_members hm where hm.household_id = any (homes))
    and not exists (select 1 from public.household_members hm where hm.member_id = m.id and hm.household_id <> all (homes));
  get diagnostics restored = row_count;

  -- 3. 지운다. 알림에 딸린 표, 가구와 기기에 딸린 표, 기기, 가구 순서다.
  for tbl in select t.value ->> 'name' as name, t.value ->> 'mine' as mine
    from jsonb_array_elements(tables) with ordinality t(value, i) order by t.i
  loop
    execute format('delete from public.%I where %s', tbl.name, tbl.mine) using homes, devs;
  end loop;

  -- 4. 이 실행이 표마다 실제로 지운 행 수(딸려 지워진 행 포함)가 위에서 센 시연 행 수와 같은지 본다.
  -- 그 사이 실제 기기가 보낸 기록은 다른 트랜잭션이라 이 수에 섞이지 않는다.
  for stat in
    select s.relname as name,
      s.n_tup_ins - coalesce((before -> s.relname ->> 0)::bigint, 0) as inserted,
      s.n_tup_upd - coalesce((before -> s.relname ->> 1)::bigint, 0) as updated,
      s.n_tup_del - coalesce((before -> s.relname ->> 2)::bigint, 0) as deleted
    from pg_stat_xact_user_tables s where s.schemaname = 'public'
  loop
    if stat.inserted <> 0
      or stat.updated <> (case stat.name when 'members' then restored else 0 end)
      or stat.deleted <> coalesce((expected ->> stat.name)::bigint, 0)
    then
      raise exception '지우지 않음: % 표에서 시연 자료가 아닌 행이 바뀝니다 (시연 %행, 지움 %행, 바꿈 %행).',
        stat.name, coalesce(expected ->> stat.name, '0'), stat.deleted, stat.updated;
    end if;
  end loop;

  perform set_config('ai_demo.deleted', expected::text, false);
end
$ai_demo$;

-- 결과. 표마다 지운 시연 행 수다. 다른 가구의 행은 지우지 않았다 (지웠으면 위에서 오류가 난다).
select d.key as "표", d.value::bigint as "지운 시연 행"
from jsonb_each_text(current_setting('ai_demo.deleted')::jsonb) d
order by d.key;
