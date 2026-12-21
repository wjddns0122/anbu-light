-- 묶음의 dropped 저장 시험 (records.dropped). 실행: supabase test db --workdir software/backend
-- 기록은 수신 함수(service_role)처럼 on conflict do nothing으로 넣는다. 시험 데이터는 끝나면 되돌린다.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

insert into public.devices (device_id, token_hash) values ('drop-dev', repeat('0', 64));

select has_column('public', 'records', 'dropped', 'records에 dropped 열이 있다');
select col_type_is('public', 'records', 'dropped', 'bigint', 'dropped는 bigint다 (기기의 uint32를 담는다)');

set local role service_role;
insert into public.records (device_id, boot_id, seq, type, test_mode, data, dropped) values
  ('drop-dev', 1, 1, 'motion', true, '{}', 0),
  ('drop-dev', 1, 2, 'motion', true, '{}', 4),
  ('drop-dev', 2, 1, 'motion', true, '{}', null)
on conflict (device_id, boot_id, seq) do nothing;

-- 운영자가 SQL Editor에서 보는 기기별·부팅별 최신 값 (누적 값이라 최댓값)
select results_eq(
  $$select boot_id, max(dropped) from public.records where device_id = 'drop-dev' group by boot_id order by boot_id$$,
  $$values (1::bigint, 4::bigint), (2::bigint, null::bigint)$$,
  '기기별·부팅별 최신 dropped를 최댓값으로 볼 수 있다'
);
reset role;

select ok(
  not has_column_privilege('anon', 'public.records', 'dropped', 'select'),
  'anon은 dropped를 읽지 못한다'
);
select ok(
  not has_column_privilege('authenticated', 'public.records', 'dropped', 'select'),
  '앱 사용자(authenticated)는 dropped를 읽지 못한다 (I3에 열지 않는다)'
);

select * from finish();
rollback;
