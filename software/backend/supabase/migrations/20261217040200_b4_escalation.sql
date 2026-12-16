-- B4 알림 단계 올림 (PRD S2-1, I3 5절 단계 규칙).
-- 무응답 알림을 보호자가 30분 동안 확인하지 않으면 기관 단계(agency)로 올리고 시스템 notified_agency 기록을 남긴다.
-- 기관 단계가 되면 대시보드에 위험으로 보인다 (household_status.agency_alert_count).
-- - 대상: 보호자 단계(guardian)이고 아무도 처리하지 않은(open) 무응답 알림. 30분은 서버가 받은 시각(created_at)부터 센다.
-- - 멈춤: 누가(보호자·담당자) 확인하든 멈춘다 (2026.12.17 결정, I3 10절 17번의 지금 안). ack_alert가 남기는
--   acknowledged 기록이나, 상태가 open이 아닌 알림(확인함·방문 요청·닫힘)은 올리지 않는다.
-- - 비상은 처음부터 기관 단계다 (B3). 온도는 특보 연동(B10) 전에는 올리지 않는다 (I3 10절 13번).
--   끊김(offline)은 B5가 6시간에 올린다.
-- - 시험 모드 알림도 같은 경로로 올린다 (2026.12.17 결정).
create function private.escalate_no_response_alerts()
returns void
language sql
set search_path = ''
as $$
  with escalated as (
    update public.alerts a
    set stage = 'agency'
    where a.kind = 'no_response'
      and a.stage = 'guardian'
      and a.state = 'open'
      and a.created_at <= pg_catalog.now() - interval '30 minutes'
      and not exists (
        select 1 from public.alert_actions x where x.alert_id = a.id and x.type = 'acknowledged'
      )
    returning a.id
  )
  insert into public.alert_actions (alert_id, actor, type, created_at)
  select e.id, 'system', 'notified_agency', pg_catalog.clock_timestamp()
  from escalated e
$$;

revoke all on function private.escalate_no_response_alerts() from public;

-- 열린 알림만 훑는다.
create index alerts_open_stage_idx on public.alerts (kind, stage) where state <> 'closed';

-- 예약 작업. 같은 알림을 두 번 올리지 않는다 (stage = 'guardian' 조건과 행 잠금).
select cron.schedule('b4-escalate-no-response', '* * * * *', 'select private.escalate_no_response_alerts()');
