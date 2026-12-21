-- 묶음의 dropped(이번 부팅에서 기기가 버린 기록의 누적 수)를 기록마다 저장한다 (2026.12.21).
-- 대기열이 넘쳐 버린 것과, 400·413 응답으로 버린 것을 함께 센다 (I2 8절 8번).
-- fw·test_mode처럼 묶음 단위 값이라 그 묶음에서 새로 저장한 기록마다 같은 값이 들어간다.
-- 값이 없거나 0 이상의 정수가 아니면 null이다. 기존 기록도 null이다.
-- 운영자는 SQL Editor에서 기기별·부팅별 최신 값을 본다. 누적 값이라 최댓값이 최신 값이다:
--   select device_id, boot_id, max(dropped) as dropped, max(received_at) as last_received_at
--   from public.records group by device_id, boot_id order by last_received_at desc;
-- 앱·대시보드(I3)에는 열지 않는다. records는 B2에서 anon·authenticated에 닫혀 있다.
alter table public.records add column dropped bigint;

comment on column public.records.dropped is
  '묶음의 dropped: 이번 부팅에서 기기가 버린 기록의 누적 수 (대기열 넘침 + 400·413). 없으면 null';
