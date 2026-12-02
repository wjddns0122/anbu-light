// 안부등 원본 기록 수신. 규격은 hardware/share_ai/README.md.
// Supabase JWT 검사는 끄고(verify_jwt=false) 기기별 토큰(X-Device-Token)으로 직접 인증한다.
import { createClient } from "npm:@supabase/supabase-js@2";

const MAX_BODY = 64 * 1024;
const DEVICE_ID = /^[A-Za-z0-9_-]{1,32}$/;

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const reply = (status: number, body: unknown) => Response.json(body, { status });

async function sha256(text: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function readLimited(req: Request): Promise<string | null> {
  const chunks: Uint8Array[] = [];
  let size = 0;
  for await (const chunk of req.body ?? []) {
    size += chunk.length;
    if (size > MAX_BODY) return null;
    chunks.push(chunk);
  }
  return size === 0 ? null : await new Blob(chunks).text();
}

const int = (v: unknown) => (Number.isSafeInteger(v) ? (v as number) : null);
const int32 = (v: unknown) => (int(v) !== null && Math.abs(v as number) <= 2147483647 ? (v as number) : null);
const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : null);
const str = (v: unknown) => (typeof v === "string" ? v : null);
const bool = (v: unknown) => (typeof v === "boolean" ? v : null);

Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(404, { error: "not found" });

  const token = req.headers.get("X-Device-Token") ?? "";
  if (!token) return reply(401, { error: "token" });
  const text = await readLimited(req);
  if (text === null) return reply(413, { error: "size" });

  let body;
  try {
    body = JSON.parse(text);
  } catch {
    return reply(400, { error: "json" });
  }
  const device = body?.device_id;
  const boot = int(body?.boot_id);
  if (typeof device !== "string" || !DEVICE_ID.test(device) || boot === null) {
    return reply(400, { error: "device_id or boot_id" });
  }
  if (!Array.isArray(body.records) || body.records.length > 60) return reply(400, { error: "records" });

  // 토큰은 해시끼리 비교한다. 없는 기기와 틀린 토큰은 같은 응답을 준다.
  const found = await db.from("devices").select("token_hash").eq("device_id", device).maybeSingle();
  if (found.error) return reply(500, { error: "database" });
  if (!found.data || found.data.token_hash !== (await sha256(token))) return reply(401, { error: "token" });

  const rows = [];
  const rejected = [];
  for (const r of body.records) {
    if (r && int(r.seq) !== null && typeof r.type === "string") {
      rows.push({
        device_id: device,
        boot_id: boot,
        seq: r.seq,
        type: r.type,
        name: str(r.name),
        value: int32(r.value),
        temp_c: num(r.temp_c),
        humidity: num(r.humidity),
        simulated: bool(r.simulated),
        uptime_ms: int(r.uptime_ms),
        t_ms: int(r.t_ms),
        test_mode: body.test_mode !== false, // 표시가 없으면 학습에서 빠지도록 시험으로 본다
        fw: str(body.fw),
        data: r,
      });
    } else {
      rejected.push({ device_id: device, data: r });
    }
  }

  let saved = 0;
  if (rows.length) {
    const result = await db.from("records")
      .upsert(rows, { onConflict: "device_id,boot_id,seq", ignoreDuplicates: true })
      .select("seq");
    if (result.error) {
      console.error(result.error.code, result.error.message);
      return reply(500, { error: "database" });
    }
    saved = result.data.length;
  }
  if (rejected.length) {
    const result = await db.from("rejected_records").insert(rejected);
    if (result.error) return reply(500, { error: "database" });
  }
  return reply(200, { saved, duplicated: rows.length - saved, rejected: rejected.length });
});
