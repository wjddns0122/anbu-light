// B6 보호자 앱 푸시. 새 알림이 생기면 DB 트리거(private.request_alert_push)가 pg_net으로 부른다.
// Supabase JWT 검사는 끄고(verify_jwt=false) Vault와 같은 비밀값 PUSH_WEBHOOK_SECRET으로 호출자를 확인한다.
// 비밀값: FCM_SERVICE_ACCOUNT(서비스 계정 JSON 전체), PUSH_WEBHOOK_SECRET. 설계는 software/backend/docs/B6_푸시.md
import { createClient } from "@supabase/supabase-js";
import { JWT } from "google-auth-library";
import { type Alert, FCM_SCOPE, handle, parseServiceAccount, type PushDeps } from "./push.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const account = parseServiceAccount(Deno.env.get("FCM_SERVICE_ACCOUNT"));
// 액세스 토큰(1시간)은 라이브러리가 보관하고 만료 전에 새로 받는다.
const jwt = account && new JWT({ email: account.client_email, key: account.private_key, scopes: [FCM_SCOPE] });

const deps: PushDeps = {
  async loadAlert(id) {
    const { data, error } = await db
      .from("alerts")
      .select("id, household_id, kind, stage, state, test_mode, created_at, occurred_at, households(alias)")
      .eq("id", id)
      .maybeSingle();
    if (error) throw new Error(`alerts: ${error.code}`);
    if (!data) return null;
    const { households, ...alert } = data as unknown as Omit<Alert, "alias"> & { households: { alias: string } };
    return { ...alert, alias: households.alias };
  },
  async loadGuardianTokens(householdId) {
    const members = await db
      .from("household_members")
      .select("member_id, members!inner(role)")
      .eq("household_id", householdId)
      .eq("members.role", "guardian");
    if (members.error) throw new Error(`household_members: ${members.error.code}`);
    const ids = members.data.map((m) => m.member_id as string);
    if (ids.length === 0) return [];
    const tokens = await db.from("push_tokens").select("token").in("member_id", ids);
    if (tokens.error) throw new Error(`push_tokens: ${tokens.error.code}`);
    return tokens.data.map((t) => t.token as string);
  },
  async deleteTokens(tokens) {
    const { error } = await db.from("push_tokens").delete().in("token", tokens);
    if (error) console.error("push_tokens delete", error.code);
  },
  async recordAction(alertId, type) {
    // 시스템 기록이다 (I3 5절의 actor). member_id는 비운다.
    const { error } = await db.from("alert_actions").insert({ alert_id: alertId, actor: "system", type });
    if (error) console.error("alert_actions insert", error.code);
  },
  fcm: account && jwt
    ? {
      projectId: account.project_id,
      async accessToken() {
        const { token } = await jwt!.getAccessToken();
        if (!token) throw new Error("fcm_auth");
        return token;
      },
    }
    : null,
  fetch: (input, init) => fetch(input, init),
  sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
};

const webhookSecret = Deno.env.get("PUSH_WEBHOOK_SECRET") ?? "";

Deno.serve((req) => handle(req, deps, webhookSecret));
