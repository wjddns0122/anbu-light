-- B2 접근 제어 시험. 실행: supabase test db --workdir software/backend
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(81);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 담당자 A, 담당자 AB / 가구 B: 보호자 B, 담당자 AB / 가구 없음: 사용자 N
-- members 행이 없는 Auth 사용자: 사용자 X (auth.users 트리거가 만든 행을 지운 경우)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'guardian-a@example.com'),
  ('00000000-0000-0000-0000-0000000000b1', 'guardian-b@example.com'),
  ('00000000-0000-0000-0000-0000000000c1', 'staff-a@example.com'),
  ('00000000-0000-0000-0000-0000000000c2', 'staff-ab@example.com'),
  ('00000000-0000-0000-0000-0000000000d1', 'no-household@example.com'),
  ('00000000-0000-0000-0000-0000000000e1', 'no-member-row@example.com');

-- auth.users 트리거가 보호자 행을 만들므로, 역할만 맞춘다 (운영자가 Studio에서 staff로 바꾸는 것과 같다).
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000000a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000000b1', 'guardian'),
  ('00000000-0000-0000-0000-0000000000c1', 'staff'),
  ('00000000-0000-0000-0000-0000000000c2', 'staff'),
  ('00000000-0000-0000-0000-0000000000d1', 'guardian')
on conflict (id) do update set role = excluded.role;
-- 사용자 X: 트리거가 만든 행을 운영자가 지운 경우
delete from public.members where id = '00000000-0000-0000-0000-0000000000e1';

insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-00000000000a', '시험 가구 A'),
  ('10000000-0000-0000-0000-00000000000b', '시험 가구 B');

insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-00000000000b'),
  ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000b');

insert into public.devices (device_id, token_hash, household_id) values
  ('rls-dev-a', 'test-hash', '10000000-0000-0000-0000-00000000000a'),
  ('rls-dev-b', 'test-hash', '10000000-0000-0000-0000-00000000000b'),
  ('rls-dev-none', 'test-hash', null);

insert into public.alerts (id, household_id, kind, stage) values
  ('20000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-00000000000a', 'no_response', 'guardian'),
  ('20000000-0000-0000-0000-00000000000b', '10000000-0000-0000-0000-00000000000b', 'emergency', 'agency');

-- actor가 system인 행은 예약 작업 같은 시스템이 남긴 처리 이력이다 (member_id는 비어 있다).
insert into public.alert_actions (id, alert_id, actor, member_id, type) values
  ('30000000-0000-0000-0000-0000000000a1', '20000000-0000-0000-0000-00000000000a', 'member', '00000000-0000-0000-0000-0000000000a1', 'acknowledged'),
  ('30000000-0000-0000-0000-0000000000a0', '20000000-0000-0000-0000-00000000000a', 'system', null, 'notified_agency'),
  ('30000000-0000-0000-0000-0000000000b1', '20000000-0000-0000-0000-00000000000b', 'member', '00000000-0000-0000-0000-0000000000b1', 'acknowledged'),
  ('30000000-0000-0000-0000-0000000000b0', '20000000-0000-0000-0000-00000000000b', 'system', null, 'notified_agency');

-- 음성 번호는 모든 가구가 함께 쓴다 (가구끼리 겹치지 않는다).
insert into public.voice_messages (household_id, version, storage_path) values
  ('10000000-0000-0000-0000-00000000000a', 1, 'rls-test/a/1.wav'),
  ('10000000-0000-0000-0000-00000000000b', 2, 'rls-test/b/2.wav');

-- 시간대별 집계(A1)는 예약 작업이 만든다. 권한 시험에는 가구마다 한 행씩 넣는다.
-- 배정 이력(device_assignments)은 위에서 기기를 넣을 때 트리거가 가구 A·B에 하나씩 만들었다.
insert into public.hourly_activity (household_id, hour, motion, covered_min, test_n, alive_slots, lost_slots) values
  ('10000000-0000-0000-0000-00000000000a', '2026-11-20 09:00:00+09', 1, 60, 0, 4095, 0),
  ('10000000-0000-0000-0000-00000000000b', '2026-11-20 09:00:00+09', 0, 60, 0, 4095, 0);

-- 원본 기록은 행이 있어도 앱 사용자에게 권한 오류가 나야 한다.
insert into public.records (device_id, boot_id, seq, type, test_mode, data) values
  ('rls-dev-a', 1, 1, 'event', true, '{"type": "event"}');
insert into public.rejected_records (device_id, data) values
  ('rls-dev-a', '{"bad": true}');

-- 권한 시험 대상. public에 표나 뷰를 새로 만들면 여기에 넣고 권한을 확인한다.
create temp table b2_tables (tbl regclass primary key);
insert into b2_tables values
  ('public.households'), ('public.members'), ('public.household_members'),
  ('public.devices'), ('public.alerts'), ('public.alert_actions'),
  ('public.voice_messages'), ('public.records'), ('public.rejected_records'),
  ('public.push_tokens'), ('public.hourly_activity'), ('public.device_assignments'),
  ('public.member_phones'), ('public.device_status'), ('public.device_offline_spans'),
  ('public.household_status'), ('public.visit_results'), ('public.visit_result_pushes'),
  ('public.weather_warnings'), ('public.weather_fetch_status'), ('public.household_warning_regions'),
  ('public.voice_pushes'), ('public.household_settings'), ('public.household_settings_changes'),
  ('public.household_settings_effective'), ('public.alert_pushes'), ('public.alert_push_deliveries');

-- authenticated에 실행을 여는 public 함수(B7 RPC 등). 함수를 열면 여기에 넣는다. anon에는 열지 않는다.
create temp table b2_rpc (fn regprocedure primary key);
insert into b2_rpc values
  ('public.register_push_token(text, text)'), ('public.unregister_push_token(text)'),
  ('public.update_my_profile(text)'), ('public.update_my_phone(text)'),
  ('public.ack_alert(uuid)'), ('public.close_alert(uuid, text)'),
  ('public.request_visit(uuid)'),
  ('public.submit_visit_result(uuid, text, timestamptz, text, text, boolean)'),
  ('public.add_voice_message(uuid, text, integer)'),
  ('public.register_device(text, text, text)'),
  ('public.send_voice_push(uuid, text, integer, timestamptz)'),
  ('public.update_household_settings(uuid, time, time, integer, timestamptz)');

-- 서버(service_role)만 부르는 public 함수(I2 응답 등). anon·authenticated에는 열지 않는다.
create temp table b2_service_rpc (fn regprocedure primary key);
insert into b2_service_rpc values
  ('public.ingest_response(text, bigint, bigint[], integer)'),
  ('public.save_weather_warnings(jsonb)'),
  ('public.claim_voice_push(text)'), ('public.ack_voice_push(text, uuid, text)'),
  ('public.claim_alert_push(uuid, boolean)'), ('public.mark_alert_push_sent(uuid, text)');

-- 표·뷰·시퀀스 규칙 위반.
-- public의 뷰는 security_invoker로 만들어야 RLS를 따른다 (없거나 꺼져 있으면 뷰 소유자 권한으로 RLS를 건너뛴다).
--   그리고 public의 표·뷰만 읽는다. public 밖에는 RLS 없이 anon·authenticated가 읽을 수 있는 관계가 있다 (realtime.subscription 등).
--   뷰가 읽는 관계는 pg_depend에 남은 의존으로 찾는다. 함수 호출과 pg_class 같은 고정 시스템 카탈로그 참조는
--   관계 의존으로 남지 않아 이 검사가 보지 못한다 (README의 리뷰 확인 항목).
-- public의 구체화 뷰와 외부 표에는 RLS를 켤 수 없으므로 앱에 열지 않는다.
-- private에는 되도록 함수만 두고, 표·뷰·시퀀스를 두더라도 anon·authenticated에 아무 권한도 주지 않는다.
--   이 권한을 열면 public의 security_invoker 뷰나 함수로 감싸 RLS를 건너뛸 수 있다.
-- 앱 객체(마이그레이션을 돌리는 postgres가 소유하고 확장에 속하지 않는 것)는 public·private에만 둔다.
--   extensions 같은 다른 schema는 anon·authenticated에 USAGE가 열려 있어 private과 같은 우회 경로가 생긴다.
--   supabase_migrations는 Supabase CLI가 만드는 이력 표라 뺀다.
create function pg_temp.b2_relation_violations()
returns table (obj text, problem text)
language sql
stable
as $$
  select format('%s.%s', c.relnamespace::regnamespace, c.relname), 'security_invoker가 켜져 있지 않음'
  from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relkind = 'v'
    and not exists (
      select 1
      from pg_options_to_table(c.reloptions) o
      where o.option_name = 'security_invoker' and o.option_value::boolean
    )
  union all
  select format('%s.%s', c.relnamespace::regnamespace, c.relname), 'authenticated가 읽을 수 있는 구체화 뷰·외부 표'
  from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relkind in ('m', 'f')
    and has_any_column_privilege('authenticated', c.oid, 'SELECT')
  union all
  select format('%s.%s', c.relnamespace::regnamespace, c.relname), 'anon·authenticated에 열린 private의 표·뷰·시퀀스'
  from pg_class c
  where c.relnamespace = 'private'::regnamespace
    and c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
    and exists (
      select 1
      from unnest(array['anon', 'authenticated']::name[]) as r(role_name)
      where case
        when c.relkind = 'S' then has_sequence_privilege(r.role_name, c.oid, 'USAGE, SELECT, UPDATE')
        else has_any_column_privilege(r.role_name, c.oid, 'SELECT, INSERT, UPDATE, REFERENCES')
          or has_table_privilege(r.role_name, c.oid, 'DELETE, TRUNCATE, TRIGGER, MAINTAIN')
      end
    )
  union all
  select format('%s.%s', c.relnamespace::regnamespace, c.relname), 'public 밖의 표·뷰를 읽는 뷰'
  from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relkind = 'v'
    and exists (
      select 1
      from pg_rewrite rw
      join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = rw.oid and d.refclassid = 'pg_class'::regclass
      join pg_class ref on ref.oid = d.refobjid
      where rw.ev_class = c.oid
        and ref.oid <> c.oid
        and ref.relnamespace <> 'public'::regnamespace
    )
  union all
  select format('%s.%s', c.relnamespace::regnamespace, c.relname), 'public·private 밖에 만든 표·뷰·시퀀스'
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where c.relowner = 'postgres'::regrole
    and c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
    and n.nspname not in ('public', 'private', 'information_schema', 'supabase_migrations')
    and n.nspname not like 'pg\_%'
    and not exists (
      select 1 from pg_depend d
      where d.classid = 'pg_class'::regclass and d.objid = c.oid and d.deptype = 'e'
    )
$$;

-- 함수 규칙 위반. Supabase는 public에 새로 만든 함수를 anon·authenticated에 기본으로 연다.
-- public은 Data API로 노출되므로 security definer 함수를 두지 않는다. 높은 권한이 필요하면
-- private에 security definer 함수를 만들고 public의 security invoker 함수가 부른다.
-- private 함수는 PostgreSQL 기본값으로 PUBLIC에 실행 권한이 열리므로 회수한다.
--   anon에는 private 함수를 직접 열지 않으므로, anon이 실행할 수 있으면 PUBLIC 권한이 남은 것이다.
-- public·private 함수는 모두 search_path를 빈 값으로 정하고 다른 설정(set role 등)은 붙이지 않는다.
--   집계 함수는 SET을 쓸 수 없어 search_path 검사에서 뺀다.
-- 앱 함수는 public·private에만 둔다 (표·뷰·시퀀스 규칙과 같은 이유).
create function pg_temp.b2_function_violations()
returns table (fn text, problem text)
language sql
stable
as $$
  select format('public.%s(%s)', p.proname, pg_get_function_identity_arguments(p.oid)), 'anon이 실행할 수 있음'
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and has_function_privilege('anon', p.oid, 'EXECUTE')
  union all
  select format('public.%s(%s)', p.proname, pg_get_function_identity_arguments(p.oid)), 'authenticated가 실행할 수 있지만 b2_rpc에 없음'
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and has_function_privilege('authenticated', p.oid, 'EXECUTE')
    and p.oid not in (select fn::oid from b2_rpc)
  union all
  select format('public.%s(%s)', p.proname, pg_get_function_identity_arguments(p.oid)), 'public에 있는 security definer 함수'
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.prosecdef
  union all
  select format('private.%s(%s)', p.proname, pg_get_function_identity_arguments(p.oid)), 'PUBLIC 실행 권한이 남은 private 함수'
  from pg_proc p
  where p.pronamespace = 'private'::regnamespace
    and has_function_privilege('anon', p.oid, 'EXECUTE')
  union all
  select format('%s.%s(%s)', p.pronamespace::regnamespace, p.proname, pg_get_function_identity_arguments(p.oid)),
    'search_path를 빈 값으로 정하지 않음'
  from pg_proc p
  where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
    and p.prokind <> 'a'
    and not coalesce(p.proconfig @> array['search_path=""'], false)
  union all
  select format('%s.%s(%s)', p.pronamespace::regnamespace, p.proname, pg_get_function_identity_arguments(p.oid)),
    'search_path 말고 다른 설정이 있음'
  from pg_proc p
  where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
    and exists (select 1 from unnest(p.proconfig) as s(setting) where s.setting not like 'search_path=%')
  union all
  select format('%s.%s(%s)', p.pronamespace::regnamespace, p.proname, pg_get_function_identity_arguments(p.oid)),
    'public·private 밖에 만든 함수'
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where p.proowner = 'postgres'::regrole
    and n.nspname not in ('public', 'private', 'information_schema', 'supabase_migrations')
    and n.nspname not like 'pg\_%'
    and not exists (
      select 1 from pg_depend d
      where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e'
    )
$$;


-- 1. 권한 (postgres로 확인)

select is_empty(
  $$
    select c.oid::regclass::text
    from pg_class c
    where c.relnamespace = 'public'::regnamespace
      and c.relkind in ('r', 'p', 'v', 'm', 'f')
      and c.oid not in (select tbl from b2_tables)
  $$,
  'public의 표와 뷰가 모두 권한 시험 대상에 있다'
);

select is_empty(
  $$
    select t.tbl::text
    from b2_tables t
    where has_any_column_privilege('anon', t.tbl::oid, 'SELECT')
  $$,
  'anon은 시험 대상 표의 어느 열도 읽을 권한이 없다'
);

select is_empty(
  $$
    select r.role_name, t.tbl::text, p.privilege
    from unnest(array['anon', 'authenticated']::name[]) as r(role_name)
    cross join b2_tables t
    cross join unnest(array['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) as p(privilege)
    where case
      when p.privilege in ('INSERT', 'UPDATE', 'REFERENCES') then has_any_column_privilege(r.role_name, t.tbl::oid, p.privilege)
      else has_table_privilege(r.role_name, t.tbl::oid, p.privilege)
    end
  $$,
  'anon·authenticated는 시험 대상 표에 읽기 말고는 권한이 없다 (INSERT·UPDATE·DELETE·TRUNCATE·REFERENCES·TRIGGER·MAINTAIN)'
);

select is_empty(
  $$ select obj, problem from pg_temp.b2_relation_violations() $$,
  'public의 뷰는 security_invoker로 만들고 public 밖 관계를 참조하지 않으며, public의 구체화 뷰·외부 표와 private의 표·뷰·시퀀스는 앱에 열지 않고, public·private 밖에 앱 관계가 없다'
);

select is_empty(
  $$ select fn, problem from pg_temp.b2_function_violations() $$,
  'public 함수는 anon이 실행하지 못하고 authenticated에는 b2_rpc에 넣은 것만 열며 security definer가 아니고, private 함수는 PUBLIC 실행 권한이 없으며, public·private 함수는 search_path만 빈 값으로 정하고, 그 밖에 앱 함수가 없다'
);

select is_empty(
  $$
    select s.fn::text, r.role_name
    from b2_service_rpc s
    cross join unnest(array['anon', 'authenticated', 'service_role']::name[]) as r(role_name)
    where has_function_privilege(r.role_name, s.fn::oid, 'EXECUTE') <> (r.role_name = 'service_role')
       or s.fn::oid in (select fn::oid from b2_rpc)
  $$,
  'b2_service_rpc의 함수는 service_role만 실행하고 anon·authenticated는 실행하지 못한다'
);

select has_sequence('public', 'rejected_records_id_seq', 'rejected_records 번호 시퀀스가 있다');

select is_empty(
  $$
    select r.role_name, c.oid::regclass::text, p.privilege
    from pg_class c
    cross join unnest(array['anon', 'authenticated']::name[]) as r(role_name)
    cross join unnest(array['USAGE', 'SELECT', 'UPDATE']) as p(privilege)
    where c.relkind = 'S'
      and c.relnamespace = 'public'::regnamespace
      and has_sequence_privilege(r.role_name, c.oid, p.privilege)
  $$,
  'anon·authenticated는 public의 시퀀스를 쓰지 못한다 (rejected_records_id_seq 포함)'
);

select ok(
  not has_any_column_privilege('authenticated', 'public.records', 'SELECT')
  and not has_any_column_privilege('authenticated', 'public.rejected_records', 'SELECT'),
  'authenticated는 원본 기록(records, rejected_records)을 읽을 권한이 없다'
);

select set_eq(
  $$
    select a.attname::text
    from pg_attribute a
    where a.attrelid = 'public.devices'::regclass
      and a.attnum > 0
      and not a.attisdropped
      and has_column_privilege('authenticated', 'public.devices', a.attnum, 'SELECT')
  $$,
  array['device_id', 'household_id', 'created_at'],
  'authenticated가 읽을 수 있는 devices 열은 device_id, household_id, created_at뿐이다'
);

select set_eq(
  $$
    select a.attname::text
    from pg_attribute a
    where a.attrelid = 'public.device_assignments'::regclass
      and a.attnum > 0
      and not a.attisdropped
      and has_column_privilege('authenticated', 'public.device_assignments', a.attnum, 'SELECT')
  $$,
  array['household_id', 'valid_from', 'valid_to'],
  'authenticated가 읽을 수 있는 device_assignments 열은 household_id, valid_from, valid_to뿐이다'
);

-- pg_cron은 확장 정의대로 pg_catalog에 설치하고, 확장이 만든 cron schema(예약 작업 등록, 실행 기록)는 앱 역할에 열지 않는다.
select ok(
  not has_schema_privilege('anon', 'cron', 'USAGE')
  and not has_schema_privilege('authenticated', 'cron', 'USAGE'),
  'anon·authenticated는 cron schema를 쓰지 못한다'
);

select ok(
  not has_schema_privilege('anon', 'private', 'USAGE')
  and not has_function_privilege('anon', 'private.member_household_ids()', 'EXECUTE'),
  'anon은 private schema와 가구 찾기 함수를 쓰지 못한다'
);

select ok(
  (
    select p.prosecdef and p.proconfig = array['search_path=""']
    from pg_proc p
    where p.oid = 'private.member_household_ids()'::regprocedure
  ),
  '가구 찾기 함수는 security definer이고 search_path를 비워 둔다'
);

select is_empty(
  $$
    select c.oid::regclass::text
    from pg_class c
    join b2_tables t on t.tbl = c.oid
    where c.relkind in ('r', 'p')
      and not c.relrowsecurity
  $$,
  '시험 대상 표는 모두 RLS가 켜져 있다'
);

select is_empty(
  $$
    select tablename::text, policyname::text
    from pg_policies
    where schemaname = 'public'
      and (cmd <> 'SELECT' or roles <> array['authenticated']::name[])
  $$,
  'public의 정책은 모두 authenticated의 읽기 정책이다'
);


-- 2. 수신 함수(service_role)는 B2 뒤에도 그대로 동작한다
set local role service_role;

select isnt_empty(
  $$ select token_hash from public.devices where device_id = 'rls-dev-a' $$,
  'service_role: 기기 토큰 해시를 읽는다'
);

select lives_ok(
  $$
    insert into public.records (device_id, boot_id, seq, type, test_mode, data)
    values ('rls-dev-a', 1, 2, 'event', true, '{"type": "event"}')
    on conflict (device_id, boot_id, seq) do nothing
    returning seq
  $$,
  'service_role: records에 기록을 넣는다'
);

select lives_ok(
  $$ insert into public.rejected_records (device_id, data) values ('rls-dev-a', '{"bad": true}') $$,
  'service_role: 시퀀스 권한을 닫은 뒤에도 rejected_records에 넣는다'
);

reset role;


-- 3. 로그인하지 않은 사용자 (anon)
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';

select throws_ok($$ select id from public.households $$, '42501', null, 'anon: households를 읽지 못한다');
select throws_ok($$ select device_id from public.devices $$, '42501', null, 'anon: devices를 읽지 못한다');
select throws_ok($$ select seq from public.records $$, '42501', null, 'anon: records를 읽지 못한다');
select throws_ok($$ select hour from public.hourly_activity $$, '42501', null, 'anon: hourly_activity를 읽지 못한다');
select throws_ok($$ select valid_from from public.device_assignments $$, '42501', null, 'anon: device_assignments를 읽지 못한다');
select throws_ok(
  $$ select last_value from public.rejected_records_id_seq $$,
  '42501', null,
  'anon: rejected_records 번호 시퀀스를 읽지 못한다'
);

reset role;


-- 4. 로그인한 앱 사용자 (authenticated)
set local role authenticated;

-- 보호자 A
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000a']::uuid[],
  '보호자 A: households는 가구 A만'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000a1'::uuid, '10000000-0000-0000-0000-00000000000a'::uuid),
    ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a') $$,
  '보호자 A: household_members는 가구 A의 연결 3개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000c1',
        '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '보호자 A: members는 자기와 가구 A의 담당자 2명'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-a'],
  '보호자 A: devices는 가구 A의 기기만 (미배정 기기 제외)'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000a']::uuid[],
  '보호자 A: alerts는 가구 A만'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000a1', '30000000-0000-0000-0000-0000000000a0']::uuid[],
  '보호자 A: alert_actions는 가구 A 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values ('10000000-0000-0000-0000-00000000000a'::uuid, 1) $$,
  '보호자 A: voice_messages는 가구 A만'
);
select set_eq(
  $$ select household_id, hour from public.hourly_activity $$,
  $$ values ('10000000-0000-0000-0000-00000000000a'::uuid, '2026-11-20 09:00:00+09'::timestamptz) $$,
  '보호자 A: hourly_activity는 가구 A만'
);
select set_eq(
  $$ select household_id from public.device_assignments $$,
  array['10000000-0000-0000-0000-00000000000a']::uuid[],
  '보호자 A: device_assignments는 가구 A만'
);

select throws_ok($$ select token_hash from public.devices $$, '42501', null, '보호자 A: token_hash 열은 읽지 못한다');
select throws_ok(
  $$ select * from public.device_assignments $$,
  '42501', null,
  '보호자 A: device_assignments를 select *로 읽으면 거부된다 (device_id·id 열은 열지 않음)'
);
select throws_ok($$ select * from public.devices $$, '42501', null, '보호자 A: devices를 select *로 읽으면 거부된다');
select throws_ok($$ select seq from public.records $$, '42501', null, '보호자 A: records를 읽지 못한다');
select throws_ok($$ select id from public.rejected_records $$, '42501', null, '보호자 A: rejected_records를 읽지 못한다');
select throws_ok(
  $$ update public.alerts set state = 'acknowledged' where id = '20000000-0000-0000-0000-00000000000a' $$,
  '42501', null,
  '보호자 A: 알림 상태를 직접 바꾸지 못한다'
);
select throws_ok(
  $$
    insert into public.household_members (member_id, household_id)
    values ('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-00000000000b')
  $$,
  '42501', null,
  '보호자 A: 다른 가구에 자기를 연결하지 못한다'
);
select throws_ok(
  $$ delete from public.alert_actions where alert_id = '20000000-0000-0000-0000-00000000000a' $$,
  '42501', null,
  '보호자 A: 처리 이력을 지우지 못한다'
);

-- 보호자 B
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000b1", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000b']::uuid[],
  '보호자 B: households는 가구 B만'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000b1'::uuid, '10000000-0000-0000-0000-00000000000b'::uuid),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000b') $$,
  '보호자 B: household_members는 가구 B의 연결 2개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '보호자 B: members는 자기와 가구 B의 담당자 1명'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-b'],
  '보호자 B: devices는 가구 B의 기기만'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000b']::uuid[],
  '보호자 B: alerts는 가구 B만'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000b1', '30000000-0000-0000-0000-0000000000b0']::uuid[],
  '보호자 B: alert_actions는 가구 B 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values ('10000000-0000-0000-0000-00000000000b'::uuid, 2) $$,
  '보호자 B: voice_messages는 가구 B만'
);
select set_eq(
  $$ select household_id, hour from public.hourly_activity $$,
  $$ values ('10000000-0000-0000-0000-00000000000b'::uuid, '2026-11-20 09:00:00+09'::timestamptz) $$,
  '보호자 B: hourly_activity는 가구 B만'
);
select set_eq(
  $$ select household_id from public.device_assignments $$,
  array['10000000-0000-0000-0000-00000000000b']::uuid[],
  '보호자 B: device_assignments는 가구 B만'
);

-- 담당자 A (가구 A만 배정)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000c1", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000a']::uuid[],
  '담당자 A: households는 배정된 가구 A만'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000a1'::uuid, '10000000-0000-0000-0000-00000000000a'::uuid),
    ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a') $$,
  '담당자 A: household_members는 가구 A의 연결 3개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000c1',
        '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '담당자 A: members는 가구 A의 구성원 3명'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-a'],
  '담당자 A: devices는 가구 A의 기기만'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000a']::uuid[],
  '담당자 A: alerts는 가구 A만'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000a1', '30000000-0000-0000-0000-0000000000a0']::uuid[],
  '담당자 A: alert_actions는 가구 A 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values ('10000000-0000-0000-0000-00000000000a'::uuid, 1) $$,
  '담당자 A: voice_messages는 가구 A만'
);
select set_eq(
  $$ select household_id, hour from public.hourly_activity $$,
  $$ values ('10000000-0000-0000-0000-00000000000a'::uuid, '2026-11-20 09:00:00+09'::timestamptz) $$,
  '담당자 A: hourly_activity는 가구 A만'
);
select set_eq(
  $$ select household_id from public.device_assignments $$,
  array['10000000-0000-0000-0000-00000000000a']::uuid[],
  '담당자 A: device_assignments는 가구 A만'
);

-- 담당자 AB (가구 A·B 배정)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000c2", "role": "authenticated"}';

select set_eq(
  $$ select id from public.households $$,
  array['10000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-00000000000b']::uuid[],
  '담당자 AB: households는 배정된 가구 A·B'
);
select set_eq(
  $$ select member_id, household_id from public.household_members $$,
  $$ values
    ('00000000-0000-0000-0000-0000000000a1'::uuid, '10000000-0000-0000-0000-00000000000a'::uuid),
    ('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000a'),
    ('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-00000000000b'),
    ('00000000-0000-0000-0000-0000000000c2', '10000000-0000-0000-0000-00000000000b') $$,
  '담당자 AB: household_members는 가구 A·B의 연결 5개'
);
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000b1',
        '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000c2']::uuid[],
  '담당자 AB: members는 가구 A·B의 구성원 4명 (가구 없는 사용자 제외)'
);
select set_eq(
  $$ select device_id from public.devices $$,
  array['rls-dev-a', 'rls-dev-b'],
  '담당자 AB: devices는 가구 A·B의 기기 (미배정 기기 제외)'
);
select set_eq(
  $$ select id from public.alerts $$,
  array['20000000-0000-0000-0000-00000000000a', '20000000-0000-0000-0000-00000000000b']::uuid[],
  '담당자 AB: alerts는 가구 A·B'
);
select set_eq(
  $$ select id from public.alert_actions $$,
  array['30000000-0000-0000-0000-0000000000a1', '30000000-0000-0000-0000-0000000000a0',
        '30000000-0000-0000-0000-0000000000b1', '30000000-0000-0000-0000-0000000000b0']::uuid[],
  '담당자 AB: alert_actions는 가구 A·B 알림의 처리 이력 (시스템 처리 포함)'
);
select set_eq(
  $$ select household_id, version from public.voice_messages $$,
  $$ values
    ('10000000-0000-0000-0000-00000000000a'::uuid, 1),
    ('10000000-0000-0000-0000-00000000000b', 2) $$,
  '담당자 AB: voice_messages는 가구 A·B'
);
select set_eq(
  $$ select household_id, hour from public.hourly_activity $$,
  $$ values
    ('10000000-0000-0000-0000-00000000000a'::uuid, '2026-11-20 09:00:00+09'::timestamptz),
    ('10000000-0000-0000-0000-00000000000b', '2026-11-20 09:00:00+09') $$,
  '담당자 AB: hourly_activity는 가구 A·B'
);
select set_eq(
  $$ select household_id from public.device_assignments $$,
  array['10000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-00000000000b']::uuid[],
  '담당자 AB: device_assignments는 가구 A·B (미배정 기기 제외)'
);

-- 가구 없음: 사용자 N (members 행은 있다)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000d1", "role": "authenticated"}';

select is_empty($$ select id from public.households $$, '가구 없는 사용자: households 0행');
select is_empty($$ select member_id from public.household_members $$, '가구 없는 사용자: household_members 0행');
select set_eq(
  $$ select id from public.members $$,
  array['00000000-0000-0000-0000-0000000000d1']::uuid[],
  '가구 없는 사용자: members는 자기 행만'
);
select is_empty($$ select device_id from public.devices $$, '가구 없는 사용자: devices 0행');
select is_empty($$ select id from public.alerts $$, '가구 없는 사용자: alerts 0행');
select is_empty($$ select id from public.alert_actions $$, '가구 없는 사용자: alert_actions 0행');
select is_empty($$ select household_id from public.voice_messages $$, '가구 없는 사용자: voice_messages 0행');
select is_empty($$ select hour from public.hourly_activity $$, '가구 없는 사용자: hourly_activity 0행');
select is_empty($$ select valid_from from public.device_assignments $$, '가구 없는 사용자: device_assignments 0행');

-- members 행이 없는 Auth 사용자: 사용자 X (트리거가 만든 행을 운영자가 지운 경우)
set local request.jwt.claims to '{"sub": "00000000-0000-0000-0000-0000000000e1", "role": "authenticated"}';

select is_empty(
  $$
    select 'households'::text, id::text from public.households
    union all select 'members', id::text from public.members
    union all select 'household_members', member_id::text from public.household_members
    union all select 'devices', device_id from public.devices
    union all select 'alerts', id::text from public.alerts
    union all select 'alert_actions', id::text from public.alert_actions
    union all select 'voice_messages', storage_path from public.voice_messages
    union all select 'hourly_activity', household_id::text from public.hourly_activity
    union all select 'device_assignments', household_id::text from public.device_assignments
    union all select 'member_phones', member_id::text from public.member_phones
  $$,
  'members 행이 없는 Auth 사용자: 10개 표 모두 0행'
);

reset role;


-- 5. 1절의 표·뷰·시퀀스·함수 검사가 규칙을 어긴 객체를 실제로 잡는지 확인 (postgres. 만든 객체는 끝나면 되돌린다)
-- 잡아야 하는 것:
--   표·뷰·시퀀스: security_invoker를 빼거나 끈 public 뷰, public 밖 관계를 읽는 public 뷰, authenticated가 읽는 public 구체화 뷰·외부 표,
--     authenticated에 SELECT를 연 private 뷰, authenticated에 USAGE를 연 private 시퀀스, anon에 DELETE를 연 private 표,
--     public·private 밖 schema에 만든 표
--   함수: 기본 실행 권한이 남은 public 함수, public의 security definer 함수, PUBLIC 실행 권한이 남은 private 함수,
--     search_path를 빈 값으로 정하지 않은 함수, set role을 붙인 함수, extensions에 만든 함수
-- 넘겨야 하는 것: public 관계만 읽는 security_invoker 뷰, 권한을 닫은 구체화 뷰·외부 표, 앱에 열지 않은 private 표와 그 시퀀스,
--   권한을 회수하고 authenticated에만 열어 b2_rpc에 넣은 security invoker 함수,
--   PUBLIC 실행 권한을 회수하고 authenticated에만 열었으며 search_path를 빈 값으로 정한 private의 security definer 함수
-- 외부 표는 postgres_fdw 서버를 만들어 두기만 한다 (접속하지 않는다).
create view public.b2_guard_bad_view as select id from public.households;
create view public.b2_guard_off_view with (security_invoker = off) as select id from public.households;
create view public.b2_guard_good_view with (security_invoker = on) as select id from public.households;
create materialized view public.b2_guard_bad_matview as select id from public.households;
grant select on public.b2_guard_bad_matview to authenticated;
create materialized view public.b2_guard_closed_matview as select id from public.households;
revoke all on public.b2_guard_closed_matview from public, anon, authenticated;
create extension if not exists postgres_fdw with schema extensions;
create server b2_guard_server foreign data wrapper postgres_fdw;
create foreign table public.b2_guard_bad_foreign (id integer) server b2_guard_server;
grant select on public.b2_guard_bad_foreign to authenticated;
create foreign table public.b2_guard_closed_foreign (id integer) server b2_guard_server;
revoke all on public.b2_guard_closed_foreign from public, anon, authenticated;

create view private.b2_guard_open_view as select id from public.households;
grant select on private.b2_guard_open_view to authenticated;
create sequence private.b2_guard_open_seq;
grant usage on sequence private.b2_guard_open_seq to authenticated;
create table private.b2_guard_delete_table (id integer);
grant delete on private.b2_guard_delete_table to anon;
create table private.b2_guard_closed_table (id integer generated always as identity);
create view public.b2_guard_outside_view with (security_invoker = on) as select id from private.b2_guard_closed_table;

create schema b2_guard_schema;
create table b2_guard_schema.outside_table (id integer);

create function public.b2_guard_open_fn() returns integer language sql as $$ select 1 $$;

create function public.b2_guard_definer_fn() returns integer
language sql security definer set search_path = '' as $$ select 1 $$;
revoke all on function public.b2_guard_definer_fn() from public, anon, authenticated;

create function public.b2_guard_rpc_fn() returns integer
language sql security invoker set search_path = '' as $$ select 1 $$;
revoke all on function public.b2_guard_rpc_fn() from public, anon, authenticated;
grant execute on function public.b2_guard_rpc_fn() to authenticated;
insert into b2_rpc values ('public.b2_guard_rpc_fn()');

create function public.b2_guard_role_fn() returns integer
language sql security invoker set search_path = '' set role = 'service_role' as $$ select 1 $$;
revoke all on function public.b2_guard_role_fn() from public, anon, authenticated;
grant execute on function public.b2_guard_role_fn() to authenticated;
insert into b2_rpc values ('public.b2_guard_role_fn()');

create function private.b2_guard_helper() returns integer
language sql security definer set search_path = '' as $$ select 1 $$;
revoke all on function private.b2_guard_helper() from public;
grant execute on function private.b2_guard_helper() to authenticated;

create function private.b2_guard_public_path_fn() returns integer
language sql security definer set search_path = public as $$ select 1 $$;
revoke all on function private.b2_guard_public_path_fn() from public;

create function private.b2_guard_open_helper() returns integer
language sql security definer set search_path = '' as $$ select 1 $$;

create function extensions.b2_guard_ext_fn() returns integer
language sql security definer set search_path = '' as $$ select 1 $$;

select set_eq(
  $$ select obj, problem from pg_temp.b2_relation_violations() $$,
  $$ values
    ('public.b2_guard_bad_view', 'security_invoker가 켜져 있지 않음'),
    ('public.b2_guard_off_view', 'security_invoker가 켜져 있지 않음'),
    ('public.b2_guard_outside_view', 'public 밖의 표·뷰를 읽는 뷰'),
    ('public.b2_guard_bad_matview', 'authenticated가 읽을 수 있는 구체화 뷰·외부 표'),
    ('public.b2_guard_bad_foreign', 'authenticated가 읽을 수 있는 구체화 뷰·외부 표'),
    ('private.b2_guard_open_view', 'anon·authenticated에 열린 private의 표·뷰·시퀀스'),
    ('private.b2_guard_open_seq', 'anon·authenticated에 열린 private의 표·뷰·시퀀스'),
    ('private.b2_guard_delete_table', 'anon·authenticated에 열린 private의 표·뷰·시퀀스'),
    ('b2_guard_schema.outside_table', 'public·private 밖에 만든 표·뷰·시퀀스')
  $$,
  '검사 확인: security_invoker를 빼거나 끈 뷰, public 밖 관계를 읽는 뷰, authenticated가 읽는 구체화 뷰·외부 표, 앱에 연 private 뷰·시퀀스·표, public·private 밖의 표를 잡고, public 관계만 읽는 security_invoker 뷰, 닫은 구체화 뷰·외부 표, 열지 않은 private 표와 시퀀스는 넘긴다'
);

select set_eq(
  $$ select fn, problem from pg_temp.b2_function_violations() $$,
  $$ values
    ('public.b2_guard_open_fn()', 'anon이 실행할 수 있음'),
    ('public.b2_guard_open_fn()', 'authenticated가 실행할 수 있지만 b2_rpc에 없음'),
    ('public.b2_guard_open_fn()', 'search_path를 빈 값으로 정하지 않음'),
    ('public.b2_guard_definer_fn()', 'public에 있는 security definer 함수'),
    ('public.b2_guard_role_fn()', 'search_path 말고 다른 설정이 있음'),
    ('private.b2_guard_public_path_fn()', 'search_path를 빈 값으로 정하지 않음'),
    ('private.b2_guard_open_helper()', 'PUBLIC 실행 권한이 남은 private 함수'),
    ('extensions.b2_guard_ext_fn()', 'public·private 밖에 만든 함수')
  $$,
  '검사 확인: 기본 실행 권한이 남은 함수, public의 security definer 함수, search_path를 빈 값으로 정하지 않거나 다른 설정을 붙인 함수, public·private 밖의 함수를 잡고, b2_rpc에 넣은 invoker 함수와 PUBLIC 실행 권한을 회수하고 authenticated에만 연 private 보조 함수는 넘긴다'
);

select * from finish();
rollback;
