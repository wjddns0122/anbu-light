// AI 브리핑. 기관 담당자가 대시보드에서 부른다. 설계와 호출 안내는 software/backend/docs/AI_브리핑_채팅.md
// Supabase JWT 검사는 끄고(verify_jwt=false) 함수 안에서 로그인 토큰과 담당자인지를 확인한다. DB는 호출자의 권한으로만 읽는다.
// 비밀값: GEMINI_API_KEY, AI_HOUSEHOLD_IDS (둘 다 없어도 된다. AI 없이 서버 문장만 준다), GEMINI_MODEL
import { staffDeps } from "../_shared/staff-db.ts";
import { handle } from "./handler.ts";

Deno.serve((req) => handle(req, staffDeps));
