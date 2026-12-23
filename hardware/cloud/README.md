# 클라우드 시험 수신 (Supabase)

2026.12.01 팀장 승인으로 만들었다. **시험용**이며 알림 기능은 없다.

| 항목 | 값 |
|---|---|
| 프로젝트 | `anbu-light` (ref `qkhalzavocecwtvshxgq`), 서울 `ap-northeast-2`, 무료 요금제 |
| 수신 주소 | `https://qkhalzavocecwtvshxgq.supabase.co/functions/v1/ingest` |
| 함수 | [ingest/index.ts](ingest/index.ts), JWT 검사 끔 + 기기별 토큰으로 직접 인증 |
| 표 | [schema.sql](schema.sql): `devices`, `records`, `rejected_records`. 행 단위 접근 제어를 켰고 정책이 없어 공개 키로는 접근 불가 (점검 도구의 "RLS Enabled No Policy" 안내는 의도한 것) |

## 확인한 것

- `share_ai/send_sample.py` 4항목 통과, 토큰 없음·없는 기기 401, GET 404.
- 서버 인증서가 `cloud.h`의 루트 인증서로 검증됨 (Mac의 openssl로 확인).
- 시험 기록은 `device_id = 'sample-000'`, `test_mode = true`. 시험 뒤 이 기기의 토큰은 막았다.
- 실제 ESP32(`anbu-001`, fw 0.3.0)의 전송·저장 확인 (2026.12.01, 시험 모드). 움직임·버튼·온습도 기록은 아직 저장된 적 없음.

## 데이터 보기

Supabase 대시보드 → anbu-light → Table Editor → `records`.

```sql
select * from records where device_id = 'anbu-001' order by received_at desc limit 100;
```

## 기기 추가

토큰은 길고 무작위인 문자열로 만들고, 표에는 SHA-256 해시만 넣는다.

```sql
insert into devices (device_id, token_hash) values ('anbu-002', '<토큰의 sha256 16진수>');
```

## Mac 수신기로 되돌리기

`firmware/anbu_light/cloud.h`의 `CLOUD_URL`을 `""`로 바꾸고 다시 업로드한다.

## 한계

- 무료 요금제: 1주일 동안 요청이 없으면 일시 정지, 자동 백업 없음. 함수 호출 한도(월 50만 회로 알려짐, 요금 페이지에서 확인할 것)는 기기 1대가 월 4만 회 이상 쓴다.
- 보관 기간·삭제 절차가 아직 없다. 실제 어르신 데이터를 올리기 전에 동의와 함께 정한다.
- 초대: Supabase 조직에 사람을 초대하면 같은 조직의 **다른 프로젝트도 보일 수 있다.** 초대 전에 권한 범위를 확인한다.
