-- I2 서버 → 기기 응답. 수신 함수가 기록을 넣은 뒤 같은 요청에서 부른다 (service_role 전용).
-- 규칙은 software/backend/docs/I2_응답_제안.md 2~4절이다. 응답은 기록을 넣은 뒤의 DB 상태로 만든다.
-- 같은 묶음을 다시 보내면 같은 결과가 나온다 (알림은 B3 트리거가 한 번만 만든다).
--
-- 돌려주는 값: { "alerts": [...], "commands": [...] }  (voice는 B8 전까지 수신 함수가 null로 넣는다)
--   alerts   : 이 묶음(p_seqs)에 있는 emergency·check_no_response·temp_high·temp_low 기록마다
--              { seq, alert_id, notified }. 다시 보낸 기록도 넣는다. seq 순서
--   commands : 지금 부팅(p_boot_id)의 가장 나중 알림 상태 기록(emergency·check_no_response·check_ok_late·alert_closed)이
--              emergency·check_no_response이고 그 알림이 닫혔으면 { type: "alert_closed", boot_id, seq }
--
-- 기록의 알림: 그 기록으로 만든 알림(device_id, boot_id, seq가 같은 알림).
--   없으면 emergency 기록은 합쳐진 알림이다. 같은 부팅에서 그 기록보다 앞에 만든, 기기의 지금 가구의
--   가장 나중 비상 알림이다 (B3 트리거의 비상 합치기). 기기가 가구에 등록되지 않았으면 없다 (alert_id null).
-- notified: 알림이 있고, 그 알림 가구에 보호자(members.role = 'guardian')가 1명 이상 있다.
--   푸시(B6) 성공은 넣지 않는다. 기기의 응답 제한 시간(연결 8초, 응답 10초) 안에 끝난다고 장담할 수 없다.
-- 알림의 상태는 state만 읽는다. 트리거(records_create_alert)와 알림 처리 함수는 바꾸지 않는다.
create function public.ingest_response(p_device_id text, p_boot_id bigint, p_seqs bigint[])
returns jsonb
language sql
stable
set search_path = ''
as $$
  with latest_state as (
    -- 기기의 알림 상태(빨강)를 여닫는 기록 가운데 지금 부팅의 가장 나중 기록
    select r.seq
    from public.records r
    where r.device_id = p_device_id
      and r.boot_id = p_boot_id
      and r.type = 'event'
      and r.name in ('emergency', 'check_no_response', 'check_ok_late', 'alert_closed')
    order by r.seq desc
    limit 1
  ),
  targets as (
    select
      r.seq,
      r.name,
      r.seq = any(coalesce(p_seqs, '{}')) and r.name in ('emergency', 'check_no_response', 'temp_high', 'temp_low') as reported,
      r.seq = (select l.seq from latest_state l) as latest
    from public.records r
    where r.device_id = p_device_id
      and r.boot_id = p_boot_id
      and r.type = 'event'
      and (
        (r.seq = any(coalesce(p_seqs, '{}')) and r.name in ('emergency', 'check_no_response', 'temp_high', 'temp_low'))
        or r.seq = (select l.seq from latest_state l)
      )
  ),
  resolved as (
    select t.seq, t.name, t.reported, t.latest, a.id as alert_id, a.state, a.household_id
    from targets t
    left join lateral (
      select a.id, a.state, a.household_id
      from public.alerts a
      where a.device_id = p_device_id
        and a.boot_id = p_boot_id
        and (
          a.seq = t.seq
          or (
            t.name = 'emergency'
            and a.kind = 'emergency'
            and a.seq < t.seq
            and a.household_id = (select d.household_id from public.devices d where d.device_id = p_device_id)
          )
        )
      order by a.seq desc
      limit 1
    ) a on true
  )
  select jsonb_build_object(
    'alerts', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'seq', x.seq,
            'alert_id', x.alert_id,
            'notified', x.alert_id is not null and exists (
              select 1
              from public.household_members hm
              join public.members m on m.id = hm.member_id
              where hm.household_id = x.household_id
                and m.role = 'guardian'
            )
          )
          order by x.seq
        )
        from resolved x
        where x.reported
      ),
      '[]'::jsonb
    ),
    'commands', coalesce(
      (
        select jsonb_agg(jsonb_build_object('type', 'alert_closed', 'boot_id', p_boot_id, 'seq', x.seq))
        from resolved x
        where x.latest
          and x.name in ('emergency', 'check_no_response')
          and x.state = 'closed'
      ),
      '[]'::jsonb
    )
  )
$$;

-- 수신 함수(service_role)만 부른다. 앱(anon·authenticated)에는 열지 않는다.
revoke all on function public.ingest_response(text, bigint, bigint[]) from public, anon, authenticated;
grant execute on function public.ingest_response(text, bigint, bigint[]) to service_role;
