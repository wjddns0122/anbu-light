// 안부등 원본 기록 수신. 규격은 hardware/share_ai/README.md, 응답(I2)은 software/backend/docs/I2_응답_제안.md.
// Supabase JWT 검사는 끄고(verify_jwt=false) 기기별 토큰(X-Device-Token)으로 직접 인증한다.
// 처리는 ingest.ts가 하고, 이 파일은 DB에 연결한다.
import { createClient } from "npm:@supabase/supabase-js@2";
import { type DeviceResponse, handle, type IngestDeps, VOICE_URL_TTL_S } from "./ingest.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const deps: IngestDeps = {
  async loadTokenHash(deviceId) {
    const { data, error } = await db.from("devices").select("token_hash").eq("device_id", deviceId).maybeSingle();
    if (error) throw new Error(`devices: ${error.code}`);
    return data ? (data.token_hash as string) : null;
  },
  async saveRecords(rows) {
    const { data, error } = await db.from("records")
      .upsert(rows, { onConflict: "device_id,boot_id,seq", ignoreDuplicates: true })
      .select("seq");
    if (error) throw new Error(`records: ${error.code} ${error.message}`);
    return data.length;
  },
  async saveRejected(rows) {
    const { error } = await db.from("rejected_records").insert(rows);
    if (error) throw new Error(`rejected_records: ${error.code}`);
  },
  async loadResponse(deviceId, bootId, seqs, voiceVersion) {
    const { data, error } = await db.rpc("ingest_response", {
      p_device_id: deviceId,
      p_boot_id: bootId,
      p_seqs: seqs,
      p_voice_version: voiceVersion,
    });
    if (error) throw new Error(`ingest_response: ${error.code}`);
    return data as DeviceResponse;
  },
  async signVoiceUrl(path) {
    const { data, error } = await db.storage.from("voice").createSignedUrl(path, VOICE_URL_TTL_S);
    if (error) throw new Error(`voice: ${error.message}`);
    return data.signedUrl;
  },
};

Deno.serve((req) => handle(req, deps));
