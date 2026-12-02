-- 로컬 개발 전용 시험 기기. `supabase start`·`supabase db reset` 때 들어간다.
-- 토큰은 hardware/share_ai/README.md의 로컬 시험용 값(local-test-token)이며, 표에는 해시만 넣는다.
-- device_id는 send_sample.py가 보내는 sample-000.
insert into public.devices (device_id, token_hash)
values ('sample-000', encode(sha256('local-test-token'::bytea), 'hex'))
on conflict (device_id) do nothing;
