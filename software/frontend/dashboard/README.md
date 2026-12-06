# 기관 대시보드 (React 웹)

안부등 기관 대시보드. 요구사항은 [PRD](../../../docs/PRD.md) 6.3, 화면 목록은 [프런트 README](../README.md).

지금은 빈 틀이다: 가구 목록 자리, 야간·휴일 안내(PRD D6), "위급하면 119" 안내만 있다. 서버 연결은 아직 없다.

Vite + React + TypeScript. Node 20.19 이상 또는 22.12 이상이 필요하다.

## 실행

명령은 이 폴더(`software/frontend/dashboard/`)에서 실행한다.

```bash
npm install      # 처음 한 번
npm run dev      # 개발 서버 (http://localhost:5173)
npm run build    # 타입 검사 + 빌드 (dist/)
npm run lint     # oxlint
```

## 폴더

```
index.html                         제목, 언어(ko)
src/
├── main.tsx                       시작점
├── App.tsx                        화면 틀 (가구 목록 F6 자리)
├── components/EmergencyNotice.tsx "위급하면 119" 안내 (F7, 모든 화면)
└── index.css                      색·글자 크기 (화면 설계 확정 전 임시 값)
```

## 올리지 않는 것

`.env`, `.env.local`은 커밋하지 않는다 (저장소 `.gitignore`에 있음). Supabase는 publishable 키만 쓰고 secret 키는 넣지 않는다.
