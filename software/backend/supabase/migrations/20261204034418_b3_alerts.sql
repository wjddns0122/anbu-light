-- B3 알림 생성. 기기 기록 가운데 알림이 필요한 사건(event)으로 알림을 만든다.
-- 수신 함수가 records에 기록을 넣는 문장 안에서 트리거가 처리한다. 다시 보낸 기록은 records에서 중복으로
-- 빠지므로(on conflict do nothing) 다시 처리하지 않는다.
-- 기기는 한 부팅의 기록을 seq 순서로 보낸다(큐가 넘치면 오래된 것부터 버려 빈 번호가 생길 수 있다).
-- 비상 합치기와 check_ok_late 짝 찾기는 이 순서에 기댄다.
-- 보호자·기관에 실제로 알리는 일(푸시)은 B6, 기기에 결과를 돌려주는 응답은 I2에서 한다.

-- 알림을 만든 기록의 열쇠(device_id, boot_id, seq)와 발생 시각.
-- 기록이 없는 알림(B5의 offline)은 boot_id·seq를 비운다. 대상 기기(device_id)는 넣을 수 있다.
-- created_at은 서버가 받은 시각, occurred_at은 기기가 적은 발생 시각(t_ms)이다.
-- 기기가 시각을 못 맞췄거나 값이 범위를 벗어나면 occurred_at은 비어 있다.
alter table public.alerts
  add column device_id text references public.devices (device_id),
  add column boot_id bigint,
  add column seq bigint,
  add column occurred_at timestamptz,
  add constraint alerts_source_check check (
    (boot_id is null) = (seq is null)
    and (boot_id is null or device_id is not null)
  ),
  add constraint alerts_source_key unique (device_id, boot_id, seq);

-- 사건별 처리
--   emergency          → 비상 알림. 처음부터 기관 단계(agency)로 만든다. B4의 30분 단계 올림을 거치지 않는다.
--                        PRD S3의 동시 알림은 보호자 푸시(B6)와 기관 대시보드의 위험 표시(B7)로 한다
--                        기기가 아직 비상 상태이면 새로 만들지 않고 그 비상 알림에 emergency_repeated 처리 기록을 남긴다
--                        (비상 중 다시 3초 누르면 기기가 emergency를 또 남긴다). 아직 비상 상태라는 것은
--                        같은 부팅의 가장 나중 비상 알림이 지금 가구의 것이고 닫히지 않았으며, 그 뒤로 기기가
--                        알림 상태를 푼 기록(alert_closed)이 없다는 뜻이다. 보호자가 닫은 뒤 다시 누르면 새 알림을 만든다
--   check_no_response  → 무응답 알림. 보호자 단계(guardian)로 만든다. 30분 뒤 기관 단계로 올리는 일은 B4
--   temp_high·temp_low → 온도 알림. 보호자 단계로 만든다 (기상청 특보 때 기관에 알리는 일은 B10)
--   temp_normal        → 이 기기·가구의 열린 온도 알림마다 temp_normal 처리 기록을 남긴다.
--                        아무도 처리하지 않은(open) 알림은 종료(사유 normal)로 닫는다.
--                        확인함·방문 요청 상태의 알림은 사람이 닫는다. 이전 부팅의 알림도 대상이다.
--                        기기는 부팅하면 온도 상태를 정상에서 다시 시작하므로, 부팅 뒤 정상이면 temp_normal이 오지 않는다
--   check_ok_late      → 같은 부팅에서 바로 앞 check_no_response 기록으로 만든 무응답 알림에 check_ok_late
--                        처리 기록을 남긴다. 알림은 닫지 않는다 (이미 닫혔어도 기록은 남긴다). 종료 사유는 보호자가 정한다.
--                        둘 사이에 기기 상태를 바꾸는 사건(확인 시작·응답·버튼·비상·알림 해제)이 있으면 짝이 아니다.
--                        큐가 넘쳐 진짜 짝인 무응답 기록이 버려졌을 때 예전 무응답 알림에 붙지 않게 한다
-- 트리거가 남긴 처리 기록(alert_actions)은 member_id가 비어 있다.
-- 가구에 등록되지 않은 기기(B9 전)의 사건으로는 알림을 만들지 않는다. 받을 사람이 없다.
create function private.create_alert_from_record()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  record_household uuid;
  record_kind text;
  last_emergency public.alerts%rowtype;
begin
  select d.household_id
  into record_household
  from public.devices d
  where d.device_id = new.device_id;

  if record_household is null then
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
    limit 1;

    if last_emergency.id is not null
      and last_emergency.household_id = record_household
      and last_emergency.state <> 'closed'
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
      insert into public.alert_actions (alert_id, type) values (last_emergency.id, 'emergency_repeated');
      return null;
    end if;
  end if;

  if new.name in ('emergency', 'check_no_response', 'temp_high', 'temp_low') then
    record_kind := case new.name when 'check_no_response' then 'no_response' else new.name end;

    insert into public.alerts (household_id, kind, stage, test_mode, device_id, boot_id, seq, occurred_at)
    values (
      record_household,
      record_kind,
      case when record_kind = 'emergency' then 'agency' else 'guardian' end,
      new.test_mode,
      new.device_id,
      new.boot_id,
      new.seq,
      -- 0 ~ 9999-12-31T23:59:59.999Z 밖의 값은 시각으로 바꾸지 않는다. 기록 하나 때문에 묶음 전체가 실패하지 않게 한다.
      case when new.t_ms between 0 and 253402300799999 then pg_catalog.to_timestamp(new.t_ms / 1000.0) end
    )
    on conflict (device_id, boot_id, seq) do nothing;

  elsif new.name = 'temp_normal' then
    insert into public.alert_actions (alert_id, type)
    select a.id, 'temp_normal'
    from public.alerts a
    where a.device_id = new.device_id
      and a.household_id = record_household
      and a.kind in ('temp_high', 'temp_low')
      and a.state <> 'closed';

    -- closed_at은 created_at보다 이르면 안 된다. 동시에 들어온 요청에서는 now()(트랜잭션 시작 시각)가 더 이를 수 있다.
    update public.alerts a
    set state = 'closed', closed_at = greatest(pg_catalog.now(), a.created_at), close_reason = 'normal'
    where a.device_id = new.device_id
      and a.household_id = record_household
      and a.kind in ('temp_high', 'temp_low')
      and a.state = 'open';

  elsif new.name = 'check_ok_late' then
    insert into public.alert_actions (alert_id, type)
    select a.id, 'check_ok_late'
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

revoke all on function private.create_alert_from_record() from public;

create trigger records_create_alert
after insert on public.records
for each row
when (
  new.type = 'event'
  and new.name in ('emergency', 'check_no_response', 'check_ok_late', 'temp_high', 'temp_low', 'temp_normal')
)
execute function private.create_alert_from_record();
