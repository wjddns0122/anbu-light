// 음성 바로 보내기(F11) 기기 쪽. 설계는 software/backend/docs/F11_음성_바로_보내기.md, 규격은 hardware/share_ai/openapi.yaml.
// Supabase JWT 검사는 끄고(verify_jwt=false) 수신 함수(ingest)와 같은 기기별 토큰(X-Device-Token)으로 직접 인증한다.
// 처리는 voice-push.ts가 하고, 이 파일은 DB에 연결한다.
import { createClient } from "@supabase/supabase-js";
import { type AckEvent, type ClaimedPush, handle, PUSH_URL_TTL_S, type VoicePushDeps } from "./voice-push.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const deps: VoicePushDeps = {
  async loadTokenHash(deviceId) {
    const { data, error } = await db.from("devices").select("token_hash").eq("device_id", deviceId).maybeSingle();
    if (error) throw new Error(`devices: ${error.code}`);
    return data ? (data.token_hash as string) : null;
  },
  async claim(deviceId) {
    const { data, error } = await db.rpc("claim_voice_push", { p_device_id: deviceId });
    if (error) throw new Error(`claim_voice_push: ${error.code}`);
    return (data ?? null) as ClaimedPush | null;
  },
  async ack(deviceId: string, id: string, event: AckEvent) {
    const { data, error } = await db.rpc("ack_voice_push", { p_device_id: deviceId, p_id: id, p_event: event });
    if (error) throw new Error(`ack_voice_push: ${error.code}`);
    return data === true;
  },
  async signUrl(path) {
    const { data, error } = await db.storage.from("voice-push").createSignedUrl(path, PUSH_URL_TTL_S);
    if (error) throw new Error(`voice-push: ${error.message}`);
    return data.signedUrl;
  },
  sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  now: () => Date.now(),
};

Deno.serve((req) => handle(req, deps));
