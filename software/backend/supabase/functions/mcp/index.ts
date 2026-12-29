// AI 조회 도구를 MCP로 여는 함수 (읽기 전용). 1.11 시연에서 개발자가 MCP Inspector로 부른다. 설명은 software/backend/docs/AI_브리핑_채팅.md 9절
// Supabase JWT 검사는 끄고(verify_jwt=false) 함수 안에서 로그인 토큰과 담당자인지를 확인한다. DB는 호출자의 권한으로만 읽는다.
// 설정값: AI_HOUSEHOLD_IDS (없으면 어떤 집의 자료도 주지 않는다). Gemini는 부르지 않는다.
import { staffDeps } from "../_shared/staff-db.ts";
import { handle } from "./handler.ts";

Deno.serve((req) => handle(req, staffDeps));
