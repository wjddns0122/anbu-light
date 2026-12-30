-- B3 확인만 하고 닫지 않은 비상이 뒤의 비상을 삼키지 않게 함 (2026-12-29). 설계는 software/backend/docs/B6_푸시.md 2.4절
-- 알림 트리거 함수(20261217050000_b3_alert_followup.sql)에서 같은 부팅의 앞 비상에 합치는 조건만 바꾼다. 나머지는 그대로다.
-- 1. 앞 비상이 확인됐거나(acknowledged) 방문을 요청했고(visit_requested) 마지막 사람 처리에서 10분이 지났으면 합치지 않고
--    새 비상 알림을 만든다. 첫 푸시(alerts_request_push)로 간다. 10분 안이면 전처럼 emergency_repeated만 남긴다.
--    open인 비상에는 시간과 상관없이 합치고, 20261229123000_b6_push_repeat.sql이 다시 알린다.
--    시각은 서버가 받은 때(now())로 잰다. 확인 기록이 없는데 상태만 확인됨이면 움직이는 사람을 알 수 없으므로 새로 만든다.
-- 2. 앞 비상을 잠그고 읽는다. 누가 닫는 중이면 끝나기를 기다려, 닫힌 알림에 합쳐 사라지지 않고 새 알림이 된다.
create or replace function private.create_alert_from_record()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  record_at timestamptz := coalesce(private.record_event_at(new.t_ms, new.received_at), new.received_at);
  assignment public.device_assignments%rowtype;
  record_kind text;
  last_emergency public.alerts%rowtype;
  last_handled_at timestamptz;
  new_alert_id uuid;
  check_started timestamptz;
begin
  select a.*
  into assignment
  from public.device_assignments a
  where a.device_id = new.device_id
    and a.valid_from <= record_at
    and (a.valid_to is null or record_at < a.valid_to);

  if assignment.household_id is null then
    return null;
  end if;

  if new.name = 'emergency' then
    select a.*
    into last_emergency
    from public.alerts a
    where a.device_id = new.device_id
      and a.boot_id = new.boot_id
      and a.kind = 'emergency'
      and a.seq < new.seq
    order by a.seq desc
    limit 1
    for no key update;

    -- 잠근 뒤에 읽는다. 앞 요청이 방금 남긴 확인도 본다. 사람의 처리 기록이 없으면 비어 있다.
    select max(x.created_at)
    into last_handled_at
    from public.alert_actions x
    where x.alert_id = last_emergency.id
      and x.actor = 'member';

    if last_emergency.id is not null
      and last_emergency.household_id = assignment.household_id
      and (
        last_emergency.state = 'open'
        or (
          last_emergency.state in ('acknowledged', 'visit_requested')
          and last_handled_at > pg_catalog.now() - interval '10 minutes'
        )
      )
      and not exists (
        select 1
        from public.records r
        where r.device_id = new.device_id
          and r.boot_id = new.boot_id
          and r.seq > last_emergency.seq
          and r.seq < new.seq
          and r.type = 'event'
          and r.name = 'alert_closed'
      )
    then
      insert into public.alert_actions (alert_id, actor, type, created_at)
      values (last_emergency.id, 'system', 'emergency_repeated', pg_catalog.clock_timestamp());
      return null;
    end if;
  end if;

  if new.name in ('emergency', 'check_no_response', 'temp_high', 'temp_low') then
    record_kind := case new.name when 'check_no_response' then 'no_response' else new.name end;

    if record_kind = 'no_response' then
      select case when r.name = 'check_started' then
          coalesce(private.record_event_at(r.t_ms, r.received_at), r.received_at)
        end
      into check_started
      from public.records r
      where r.device_id = new.device_id
        and r.boot_id = new.boot_id
        and r.seq < new.seq
        and r.type = 'event'
        and r.name in ('check_started', 'check_ok', 'check_ok_late', 'check_no_response', 'button', 'emergency', 'alert_closed')
      order by r.seq desc
      limit 1;
    end if;

    insert into public.alerts (
      household_id, kind, stage, test_mode, device_id, boot_id, seq, occurred_at, last_motion_at, check_started_at
    )
    values (
      assignment.household_id,
      record_kind,
      case when record_kind = 'emergency' then 'agency' else 'guardian' end,
      new.test_mode,
      new.device_id,
      new.boot_id,
      new.seq,
      -- 0 ~ 9999-12-31T23:59:59.999Z 밖의 값은 시각으로 바꾸지 않는다. 기록 하나 때문에 묶음 전체가 실패하지 않게 한다.
      case when new.t_ms between 0 and 253402300799999 then pg_catalog.to_timestamp(new.t_ms / 1000.0) end,
      (select l.at from private.latest_device_record(new.device_id, 'motion', assignment.valid_from, assignment.valid_to) l),
      check_started
    )
    on conflict (device_id, boot_id, seq) do nothing
    returning id into new_alert_id;

    if new_alert_id is not null and record_kind = 'emergency' then
      insert into public.alert_actions (alert_id, actor, type, created_at)
      values (new_alert_id, 'system', 'notified_agency', pg_catalog.clock_timestamp());
    end if;

  elsif new.name = 'temp_normal' then
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select a.id, 'system', 'temp_normal', pg_catalog.clock_timestamp()
    from public.alerts a
    where a.device_id = new.device_id
      and a.household_id = assignment.household_id
      and a.kind in ('temp_high', 'temp_low')
      and a.state <> 'closed';

    -- closed_at은 created_at보다 이르면 안 된다. 동시에 들어온 요청에서는 now()(트랜잭션 시작 시각)가 더 이를 수 있다.
    with closed as (
      update public.alerts a
      set state = 'closed', closed_at = greatest(pg_catalog.now(), a.created_at), close_reason = 'normal'
      where a.device_id = new.device_id
        and a.household_id = assignment.household_id
        and a.kind in ('temp_high', 'temp_low')
        and a.state = 'open'
      returning a.id
    )
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select c.id, 'system', 'closed', pg_catalog.clock_timestamp()
    from closed c;

  elsif new.name = 'check_ok_late' then
    insert into public.alert_actions (alert_id, actor, type, created_at)
    select a.id, 'system', 'check_ok_late', pg_catalog.clock_timestamp()
    from public.alerts a
    where a.device_id = new.device_id
      and a.boot_id = new.boot_id
      and a.kind = 'no_response'
      and a.seq = (
        select r.seq
        from public.records r
        where r.device_id = new.device_id
          and r.boot_id = new.boot_id
          and r.seq < new.seq
          and r.type = 'event'
          and r.name in ('check_no_response', 'check_started', 'check_ok', 'check_ok_late', 'button', 'emergency', 'alert_closed')
        order by r.seq desc
        limit 1
      );
  end if;

  return null;
end;
$$;
