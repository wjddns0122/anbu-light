-- B6 방문 결과 푸시 (2026-12-22, I3 9절). 담당자가 "보호자에게 알림"을 켜고 방문 결과를 저장하면
-- 그 알림 가구의 보호자에게 푸시를 보낸다. 알림 푸시(20261216120000_b6_push.sql)와 같은 길을 쓴다.
-- 1. visit_result_pushes: 방문 결과마다 푸시를 보낸 시각. 한 결과에 한 번만 보내려고 둔다. 앱에 열지 않는다.
-- 2. visit_results에 넣거나 notify_guardian 열을 적을 때 그 값이 참이고 아직 보내지 않았으면
--    트리거가 pg_net으로 Edge Function `push`를 부른다.
-- submit_visit_result는 다시 정의하지 않는다 (visit_results의 트리거로 붙인다).

-- 1. 보낸 기록. 행이 있으면 그 결과의 푸시를 보냈다는 뜻이다.
-- 발송 함수가 보내기 직전에 넣고(같은 결과를 두 번 보내지 않게 자리를 잡는다), 한 명에게도 못 보냈으면 지운다.
-- 그래서 보내지 못한 결과는 submit_visit_result로 다시 저장하면 다시 시도한다.
create table public.visit_result_pushes (
  alert_id uuid primary key references public.visit_results (alert_id) on delete cascade,
  sent_at timestamptz not null default now()
);

-- 앱은 읽지 않는다. 앱·대시보드는 처리 기록(alert_actions)에서 visit_result 뒤에 온 notified_guardian으로 본다.
alter table public.visit_result_pushes enable row level security;
revoke all on table public.visit_result_pushes from public, anon, authenticated, service_role;
grant select, insert, delete on table public.visit_result_pushes to service_role;


-- 2. 방문 결과 저장 → Edge Function `push` 호출.
-- 본문은 알림 푸시와 같은 웹훅 모양이고 table이 visit_results다. record에는 alert_id만 넣고,
-- 함수가 그 값으로 결과와 알림을 다시 읽는다. pg_net은 커밋된 뒤에 보낸다.
-- - notify_guardian이 거짓이면 부르지 않는다. 끄고 저장했다가 나중에 켜고 저장하면 그때 부른다.
-- - 이미 보낸 결과(visit_result_pushes에 행이 있다)는 다시 저장해도 부르지 않는다.
-- - Vault에 주소·비밀값이 없으면 부르지 않는다. 요청을 못 넣어도 방문 결과 저장은 실패하지 않는다.
-- Vault를 읽으려고 security definer로 실행한다. 트리거 함수라 호출자 가구 확인(B2 규칙)은 해당하지 않는다.
-- 호출자는 submit_visit_result가 이미 확인했다. 앱은 이 함수를 부를 수 없다.
create function private.request_visit_result_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  base_url text;
  webhook_secret text;
begin
  if not new.notify_guardian
    or exists (select 1 from public.visit_result_pushes p where p.alert_id = new.alert_id) then
    return null;
  end if;

  select s.decrypted_secret into base_url
  from vault.decrypted_secrets s
  where s.name = 'project_url';

  select s.decrypted_secret into webhook_secret
  from vault.decrypted_secrets s
  where s.name = 'push_webhook_secret';

  if base_url is null or webhook_secret is null then
    return null;
  end if;

  perform net.http_post(
    url := pg_catalog.rtrim(base_url, '/') || '/functions/v1/push',
    headers := pg_catalog.jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || webhook_secret
    ),
    body := pg_catalog.jsonb_build_object(
      'type', tg_op,
      'table', 'visit_results',
      'schema', 'public',
      'record', pg_catalog.jsonb_build_object('alert_id', new.alert_id)
    ),
    timeout_milliseconds := 10000
  );
  return null;
exception when others then
  -- 푸시 요청을 못 넣어도 방문 결과는 남긴다. 보호자는 앱에서 결과를 읽는다.
  raise warning 'B6 push request failed for visit result %: %', new.alert_id, sqlerrm;
  return null;
end;
$$;

revoke all on function private.request_visit_result_push() from public;

create trigger visit_results_request_push
-- update는 notify_guardian을 적을 때만 돈다 (submit_visit_result는 다시 저장할 때 늘 적는다).
-- 담당자 계정을 지워 member_id가 null이 되는 수정(on delete set null)으로는 옛 결과를 보내지 않는다.
after insert or update of notify_guardian on public.visit_results
for each row
execute function private.request_visit_result_push();
