-- I2 서버 → 기기 응답 시험 (public.ingest_response). 실행: supabase test db --workdir software/backend
-- 응답 전체를 비교하는 시험은 settings(B14, 기본값)까지 함께 본다.
-- 기록은 수신 함수(service_role)처럼 records에 on conflict do nothing으로 넣고, 같은 역할로 응답을 계산한다.
-- 보호자·담당자가 알림을 닫는 일은 postgres로 alerts를 바꿔 흉내 낸다 (실제로는 I3 `close_alert`가 같은 열(`state`·`closed_at`·`close_reason`)을 바꾼다).
-- 시험 데이터는 이 트랜잭션 안에서만 만들고 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(40);

-- 준비 (postgres 권한)
-- 가구 A: 보호자 A, 담당자 S, 기기 i2-dev-a / 가구 C: 담당자 S만, 기기 i2-dev-c / 가구에 등록되지 않은 기기 i2-dev-none
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000012a1', 'i2-guardian-a@example.com'),
  ('00000000-0000-0000-0000-0000000012c1', 'i2-staff@example.com');
-- auth.users 트리거(I3)가 보호자 행을 만든다. 역할만 맞춘다 (담당자 S가 보호자로 남으면 5절 시험이 틀린다).
insert into public.members (id, role) values
  ('00000000-0000-0000-0000-0000000012a1', 'guardian'),
  ('00000000-0000-0000-0000-0000000012c1', 'staff')
on conflict (id) do update set role = excluded.role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000012aa', '시험 가구 A'),
  ('10000000-0000-0000-0000-0000000012cc', '시험 가구 C');
insert into public.household_members (member_id, household_id) values
  ('00000000-0000-0000-0000-0000000012a1', '10000000-0000-0000-0000-0000000012aa'),
  ('00000000-0000-0000-0000-0000000012c1', '10000000-0000-0000-0000-0000000012aa'),
  ('00000000-0000-0000-0000-0000000012c1', '10000000-0000-0000-0000-0000000012cc');
insert into public.devices (device_id, token_hash, household_id) values
  ('i2-dev-a', 'test-hash', '10000000-0000-0000-0000-0000000012aa'),
  ('i2-dev-c', 'test-hash', '10000000-0000-0000-0000-0000000012cc'),
  ('i2-dev-none', 'test-hash', null);

-- 기록 하나를 수신 함수와 같은 모양으로 넣는다. 사건이 아니면 name에 type을 준다 (예: 'motion').
create function pg_temp.i2_record(device text, boot bigint, seq bigint, name text)
returns void
language sql
as $$
  insert into public.records (device_id, boot_id, seq, type, name, value, test_mode, data)
  select device, boot, seq, t.type, t.name, 0, false, jsonb_build_object('seq', seq, 'type', t.type, 'name', t.name)
  from (
    select case when name in ('motion', 'env') then name else 'event' end as type,
      case when name in ('motion', 'env') then null else name end as name
  ) t
  on conflict (device_id, boot_id, seq) do nothing
$$;

-- 기록 열쇠로 그 기록이 만든 알림 ID를 찾는다.
create function pg_temp.i2_alert(p_device text, p_boot bigint, p_seq bigint)
returns uuid
language sql
as $$
  select a.id from public.alerts a where a.device_id = p_device and a.boot_id = p_boot and a.seq = p_seq
$$;

-- 보호자·담당자가 알림을 닫는다.
create function pg_temp.i2_close(p_device text, p_boot bigint, p_seq bigint)
returns void
language sql
as $$
  update public.alerts a
  set state = 'closed', closed_at = greatest(now(), a.created_at), close_reason = 'false_alarm'
  where a.device_id = p_device and a.boot_id = p_boot and a.seq = p_seq
$$;

-- 응답의 alerts 한 항목
create function pg_temp.i2_item(seq bigint, alert_id uuid, notified boolean)
returns jsonb
language sql
as $$ select jsonb_build_object('seq', seq, 'alert_id', alert_id, 'notified', notified) $$;

-- 응답의 settings (B14). 이 시험의 가구에는 생활 시간 설정 행이 없으므로 늘 기본값이다 (22:00~07:00, 480분, 부재 없음).
-- 설정 행이 있을 때와 부재는 b14_household_settings.test.sql 6절에서 본다.
create function pg_temp.i2_default_settings()
returns jsonb
language sql
as $$ select jsonb_build_object('night_from_min', 1320, 'night_to_min', 420, 'idle_limit_min', 480, 'away_until', null) $$;


-- 1. 권한
select ok(
  has_function_privilege('service_role', 'public.ingest_response(text, bigint, bigint[], integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.ingest_response(text, bigint, bigint[], integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.ingest_response(text, bigint, bigint[], integer)', 'EXECUTE'),
  'ingest_response는 service_role만 실행한다'
);


-- 2. 비상 알림과 합치기 (i2-dev-a 부팅 1)
set local role service_role;

-- 묶음: 움직임 9, 비상 10. 움직임은 alerts에 들어가지 않는다.
select pg_temp.i2_record('i2-dev-a', 1, 9, 'motion');
select pg_temp.i2_record('i2-dev-a', 1, 10, 'emergency');
select is(
  public.ingest_response('i2-dev-a', 1, array[9, 10]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(pg_temp.i2_item(10, pg_temp.i2_alert('i2-dev-a', 1, 10), true)),
    'commands', '[]'::jsonb,
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '새 비상 기록: 그 기록의 알림 ID와 notified true를 주고, 열린 알림이라 명령은 없다'
);

-- 같은 부팅에서 다시 누름(12). 새 알림 없이 10의 알림에 합쳐진다.
select pg_temp.i2_record('i2-dev-a', 1, 11, 'button');
select pg_temp.i2_record('i2-dev-a', 1, 12, 'emergency');
select is(
  public.ingest_response('i2-dev-a', 1, array[11, 12]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(pg_temp.i2_item(12, pg_temp.i2_alert('i2-dev-a', 1, 10), true)),
    'commands', '[]'::jsonb,
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '비상 합치기: 다시 누른 비상은 합쳐진 알림(10)의 ID와 notified true를 받는다'
);
select is(pg_temp.i2_alert('i2-dev-a', 1, 12), null::uuid, '합쳐진 비상 기록으로는 알림이 생기지 않았다 (B3)');

-- 같은 묶음을 다시 보냄. 기록은 중복으로 빠지고 응답은 같다.
select pg_temp.i2_record('i2-dev-a', 1, 9, 'motion');
select pg_temp.i2_record('i2-dev-a', 1, 10, 'emergency');
select is(
  public.ingest_response('i2-dev-a', 1, array[9, 10]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(pg_temp.i2_item(10, pg_temp.i2_alert('i2-dev-a', 1, 10), true)),
    'commands', '[]'::jsonb,
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '같은 묶음을 다시 보내면 같은 alert_id를 다시 준다'
);


-- 3. 알림 종료 명령
reset role;
select pg_temp.i2_close('i2-dev-a', 1, 10);
set local role service_role;

select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[]),
  jsonb_build_object(
    'alerts', '[]'::jsonb,
    'commands', jsonb_build_array(jsonb_build_object('type', 'alert_closed', 'boot_id', 1, 'seq', 12)),
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '알림이 닫히면 지금 부팅의 가장 나중 비상 기록(12)의 seq로 alert_closed 명령을 준다 (빈 묶음에도)'
);

select pg_temp.i2_record('i2-dev-a', 2, 1, 'env');
select is(
  public.ingest_response('i2-dev-a', 2, array[1]::bigint[]),
  jsonb_build_object('alerts', '[]'::jsonb, 'commands', '[]'::jsonb, 'voice', 'null'::jsonb, 'settings', pg_temp.i2_default_settings()),
  '부팅이 다르면 이전 부팅의 닫힌 알림으로 명령을 주지 않는다'
);

-- 닫힌 알림 뒤에 다시 누름(15). 새 알림이 생기고 명령은 멈춘다.
select pg_temp.i2_record('i2-dev-a', 1, 15, 'emergency');
select is(
  public.ingest_response('i2-dev-a', 1, array[15]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(pg_temp.i2_item(15, pg_temp.i2_alert('i2-dev-a', 1, 15), true)),
    'commands', '[]'::jsonb,
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '닫힌 알림 뒤에 다시 누르면 새 알림 ID를 주고 명령은 멈춘다'
);
select isnt(pg_temp.i2_alert('i2-dev-a', 1, 15), pg_temp.i2_alert('i2-dev-a', 1, 10), '다시 누른 비상은 닫힌 알림과 다른 새 알림이다');

-- 기기가 명령을 받아 alert_closed(value 1)를 남기면 명령이 멈춘다.
reset role;
select pg_temp.i2_close('i2-dev-a', 1, 15);
set local role service_role;
select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[]) -> 'commands',
  jsonb_build_array(jsonb_build_object('type', 'alert_closed', 'boot_id', 1, 'seq', 15)),
  '새 알림(15)이 닫히면 15로 명령을 준다'
);
select pg_temp.i2_record('i2-dev-a', 1, 16, 'alert_closed');
select is(
  public.ingest_response('i2-dev-a', 1, array[16]::bigint[]),
  jsonb_build_object('alerts', '[]'::jsonb, 'commands', '[]'::jsonb, 'voice', 'null'::jsonb, 'settings', pg_temp.i2_default_settings()),
  '기기의 alert_closed 기록이 가장 나중 기록이면 명령을 주지 않는다'
);

-- 무응답 알림이 닫히면 명령을 주고, 늦은 응답(check_ok_late)이 오면 멈춘다.
select pg_temp.i2_record('i2-dev-a', 1, 20, 'check_no_response');
reset role;
select pg_temp.i2_close('i2-dev-a', 1, 20);
set local role service_role;
select is(
  public.ingest_response('i2-dev-a', 1, array[20]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(pg_temp.i2_item(20, pg_temp.i2_alert('i2-dev-a', 1, 20), true)),
    'commands', jsonb_build_array(jsonb_build_object('type', 'alert_closed', 'boot_id', 1, 'seq', 20)),
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '닫힌 무응답 알림: 응답에 그 알림과 alert_closed 명령(20)이 함께 온다'
);
select pg_temp.i2_record('i2-dev-a', 1, 21, 'check_ok_late');
select is(
  public.ingest_response('i2-dev-a', 1, array[21]::bigint[]) -> 'commands',
  '[]'::jsonb,
  'check_ok_late가 가장 나중 기록이면 명령을 주지 않는다'
);


-- 3-1. 확인만 하고 닫지 않은 비상 뒤의 새 비상 (i2-dev-a 부팅 4, B6_푸시.md 2.4절)
select pg_temp.i2_record('i2-dev-a', 4, 1, 'emergency');
reset role;
update public.alerts set state = 'acknowledged' where id = pg_temp.i2_alert('i2-dev-a', 4, 1);
insert into public.alert_actions (alert_id, actor, member_id, type, created_at)
values (pg_temp.i2_alert('i2-dev-a', 4, 1), 'member', '00000000-0000-0000-0000-0000000012a1', 'acknowledged', now() - interval '11 minutes');
set local role service_role;
select pg_temp.i2_record('i2-dev-a', 4, 2, 'emergency');
select results_eq(
  $$ select r -> 'alerts', r -> 'commands' from public.ingest_response('i2-dev-a', 4, array[1, 2]::bigint[]) r $$,
  $$ values (jsonb_build_array(
    pg_temp.i2_item(1, pg_temp.i2_alert('i2-dev-a', 4, 1), true), pg_temp.i2_item(2, pg_temp.i2_alert('i2-dev-a', 4, 2), true)
  ), '[]'::jsonb) $$,
  '확인한 지 10분이 지난 비상 뒤에 누르면 새 알림의 ID와 notified true를 준다'
);
reset role;
select pg_temp.i2_close('i2-dev-a', 4, 1);
set local role service_role;
select is(
  public.ingest_response('i2-dev-a', 4, '{}'::bigint[]) -> 'commands', '[]'::jsonb,
  '옛 알림을 나중에 닫아도 새 비상을 푸는 명령을 주지 않는다'
);
select pg_temp.i2_record('i2-dev-a', 4, 3, 'emergency');
select is(
  public.ingest_response('i2-dev-a', 4, array[3]::bigint[]) -> 'alerts',
  jsonb_build_array(pg_temp.i2_item(3, pg_temp.i2_alert('i2-dev-a', 4, 2), true)),
  '그 뒤에 누른 비상은 새 알림의 ID를 받는다'
);
select pg_temp.i2_record('i2-dev-a', 4, 2, 'emergency');
select is(
  public.ingest_response('i2-dev-a', 4, array[2]::bigint[]) -> 'alerts',
  jsonb_build_array(pg_temp.i2_item(2, pg_temp.i2_alert('i2-dev-a', 4, 2), true)),
  '같은 기록을 다시 보내면 같은 새 알림의 ID를 준다'
);
reset role;
select pg_temp.i2_close('i2-dev-a', 4, 2);
set local role service_role;
select is(
  public.ingest_response('i2-dev-a', 4, '{}'::bigint[]) -> 'commands',
  jsonb_build_array(jsonb_build_object('type', 'alert_closed', 'boot_id', 4, 'seq', 3)),
  '새 알림을 닫으면 가장 나중 비상 기록(3)으로 명령을 준다'
);


-- 4. 온도 알림은 alerts에 넣지만 명령 대상이 아니다 (i2-dev-a 부팅 3)
select pg_temp.i2_record('i2-dev-a', 3, 1, 'temp_high');
reset role;
select pg_temp.i2_close('i2-dev-a', 3, 1);
set local role service_role;
select is(
  public.ingest_response('i2-dev-a', 3, array[1]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(pg_temp.i2_item(1, pg_temp.i2_alert('i2-dev-a', 3, 1), true)),
    'commands', '[]'::jsonb,
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '온도 알림: alert_id와 notified를 주고, 닫혀도 명령은 주지 않는다'
);


-- 5. 등록되지 않은 기기, 보호자가 없는 가구
select pg_temp.i2_record('i2-dev-none', 1, 1, 'emergency');
select pg_temp.i2_record('i2-dev-none', 1, 2, 'emergency');
select is(
  public.ingest_response('i2-dev-none', 1, array[1, 2]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(pg_temp.i2_item(1, null, false), pg_temp.i2_item(2, null, false)),
    'commands', '[]'::jsonb,
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '가구에 등록되지 않은 기기: alert_id null, notified false, 명령 없음'
);

select pg_temp.i2_record('i2-dev-c', 1, 1, 'emergency');
select pg_temp.i2_record('i2-dev-c', 1, 2, 'emergency');
select is(
  public.ingest_response('i2-dev-c', 1, array[1, 2]::bigint[]),
  jsonb_build_object(
    'alerts', jsonb_build_array(
      pg_temp.i2_item(1, pg_temp.i2_alert('i2-dev-c', 1, 1), false),
      pg_temp.i2_item(2, pg_temp.i2_alert('i2-dev-c', 1, 1), false)
    ),
    'commands', '[]'::jsonb,
    'voice', 'null'::jsonb,
    'settings', pg_temp.i2_default_settings()
  ),
  '보호자가 없는 가구(담당자만): 알림은 있지만 notified false (합쳐진 비상도 같다)'
);

-- 다른 기기·부팅의 기록은 이 응답에 섞이지 않는다 (i2-dev-a 부팅 1의 seq 1·2는 없다)
select is(
  public.ingest_response('i2-dev-a', 1, array[1, 2]::bigint[]) -> 'alerts',
  '[]'::jsonb,
  '다른 기기의 같은 seq는 alerts에 들어가지 않는다'
);



-- 6. 가족 음성 (B8, I2 5절). 기기가 보낸 voice_version이 기기의 지금 가구의 지금 음성 번호와 같은지만 본다.
-- 번호는 모든 가구가 함께 쓴다. 가구 A에 1·3, 가구 D에 5를 둔다. 가구 C·E에는 음성이 없다 (E에는 뒤에서 4를 넣는다).
-- 옮기는 기기 i2-dev-move는 가구 D에서 시작한다. 가구 E에는 기기가 없다.
-- 경로는 add_voice_message가 확인하므로 여기서는 행만 넣는다.
reset role;
insert into public.households (id, alias) values
  ('10000000-0000-0000-0000-0000000012dd', '시험 가구 D'),
  ('10000000-0000-0000-0000-0000000012ee', '시험 가구 E');
insert into public.devices (device_id, token_hash, household_id) values
  ('i2-dev-move', 'test-hash', '10000000-0000-0000-0000-0000000012dd');
insert into public.voice_messages (household_id, version, storage_path, recorded_by, duration_ms) values
  ('10000000-0000-0000-0000-0000000012aa', 1, '10000000-0000-0000-0000-0000000012aa/30000000-0000-4000-8000-0000000012a1.wav', '00000000-0000-0000-0000-0000000012a1', 5000),
  ('10000000-0000-0000-0000-0000000012aa', 3, '10000000-0000-0000-0000-0000000012aa/30000000-0000-4000-8000-0000000012a3.wav', '00000000-0000-0000-0000-0000000012a1', 8000),
  ('10000000-0000-0000-0000-0000000012dd', 5, '10000000-0000-0000-0000-0000000012dd/30000000-0000-4000-8000-0000000012d5.wav', null, 3000);
set local role service_role;

select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[]) -> 'voice',
  'null'::jsonb,
  'voice_version을 보내지 않으면(지금 펌웨어) 가구에 음성이 있어도 voice는 null'
);
select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[], -1) -> 'voice',
  'null'::jsonb,
  'voice_version이 0보다 작으면 보내지 않은 것으로 본다 (null)'
);
select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[], 0) -> 'voice',
  jsonb_build_object('version', 3, 'path', '10000000-0000-0000-0000-0000000012aa/30000000-0000-4000-8000-0000000012a3.wav'),
  '번호 0(펌웨어 내장 음성만): 가구의 지금 음성(가장 큰 번호 3)과 그 경로를 준다'
);
select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[], 1) -> 'voice',
  jsonb_build_object('version', 3, 'path', '10000000-0000-0000-0000-0000000012aa/30000000-0000-4000-8000-0000000012a3.wav'),
  '앞 음성(1)을 가진 기기: 지금 음성 3을 준다'
);
select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[], 3) -> 'voice',
  'null'::jsonb,
  '번호가 같으면 null'
);
select is(
  public.ingest_response('i2-dev-a', 1, '{}'::bigint[], 5) -> 'voice',
  jsonb_build_object('version', 3, 'path', '10000000-0000-0000-0000-0000000012aa/30000000-0000-4000-8000-0000000012a3.wav'),
  '기기 번호(5)가 더 커도, 다르면 지금 음성 3을 준다 (크고 작음은 보지 않는다)'
);
select is(
  public.ingest_response('i2-dev-c', 1, '{}'::bigint[], 0) -> 'voice',
  'null'::jsonb,
  '음성이 없는 가구의 기기가 번호 0을 보내면 null (같다)'
);
select is(
  public.ingest_response('i2-dev-c', 1, '{}'::bigint[], 3) -> 'voice',
  jsonb_build_object('version', 0, 'path', null),
  '음성이 없는 가구의 기기가 0이 아닌 번호를 보내면 { version: 0, path: null } (다른 가구 A의 음성을 주지 않는다)'
);
select is(
  public.ingest_response('i2-dev-none', 1, '{}'::bigint[], 0) -> 'voice',
  'null'::jsonb,
  '가구에 등록되지 않은 기기는 번호 0에 null'
);
select is(
  public.ingest_response('i2-dev-none', 1, '{}'::bigint[], 3) -> 'voice',
  'null'::jsonb,
  '가구에 등록되지 않은 기기는 0이 아닌 번호에도 null'
);

-- 옮긴 기기 (B9 move_device). 가구 D의 음성 5를 가진 기기를 옮긴다.
select is(
  public.ingest_response('i2-dev-move', 1, '{}'::bigint[], 5) -> 'voice',
  'null'::jsonb,
  '옮기기 전: 가구 D의 지금 음성 5를 가진 기기는 null'
);
select is(
  private.move_device('i2-dev-move', '10000000-0000-0000-0000-0000000012ee'),
  '10000000-0000-0000-0000-0000000012ee'::uuid,
  '기기를 음성이 없는 가구 E로 옮긴다'
);
select is(
  public.ingest_response('i2-dev-move', 1, '{}'::bigint[], 5) -> 'voice',
  jsonb_build_object('version', 0, 'path', null),
  '옮긴 기기: 새 가구에 음성이 없으면 { version: 0, path: null } (앞 가구 D의 음성을 남기지 않는다)'
);
reset role;
insert into public.voice_messages (household_id, version, storage_path, recorded_by, duration_ms) values
  ('10000000-0000-0000-0000-0000000012ee', 4, '10000000-0000-0000-0000-0000000012ee/30000000-0000-4000-8000-0000000012e4.wav', null, 3000);
set local role service_role;
select is(
  public.ingest_response('i2-dev-move', 1, '{}'::bigint[], 5) -> 'voice',
  jsonb_build_object('version', 4, 'path', '10000000-0000-0000-0000-0000000012ee/30000000-0000-4000-8000-0000000012e4.wav'),
  '옮긴 기기: 새 가구 E의 지금 음성 4를 받는다 (기기가 가진 앞 가구의 번호 5보다 작아도 준다)'
);
select is(
  public.ingest_response('i2-dev-move', 1, '{}'::bigint[], 4) -> 'voice',
  'null'::jsonb,
  '옮긴 기기: 받은 번호 4를 보내면 null'
);
select is(
  private.move_device('i2-dev-move', null),
  null::uuid,
  '기기를 가구에서 뗀다'
);
select is(
  public.ingest_response('i2-dev-move', 1, '{}'::bigint[], 4) -> 'voice',
  'null'::jsonb,
  '가구에서 뗀 기기는 null'
);
select is(
  public.ingest_response('i2-dev-a', 1, array[9, 10]::bigint[], 0) - 'voice',
  public.ingest_response('i2-dev-a', 1, array[9, 10]::bigint[]) - 'voice',
  'voice_version은 alerts·commands에 영향을 주지 않는다'
);

reset role;

select * from finish();
rollback;
