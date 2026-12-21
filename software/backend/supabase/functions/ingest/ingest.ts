// 안부등 원본 기록 수신의 처리 부분. 규격은 hardware/share_ai/README.md, 응답(I2)은 software/backend/docs/I2_응답_제안.md.
// DB 연결은 IngestDeps로 받아 단위 시험에서 흉내 낸다. index.ts가 Supabase에 연결한다.

export const MAX_BODY = 64 * 1024;
export const MAX_RECORDS = 60;
const DEVICE_ID = /^[A-Za-z0-9_-]{1,32}$/;

export type RecordRow = {
  device_id: string;
  boot_id: number;
  seq: number;
  type: string;
  name: string | null;
  value: number | null;
  temp_c: number | null;
  humidity: number | null;
  simulated: boolean | null;
  uptime_ms: number | null;
  t_ms: number | null;
  test_mode: boolean;
  fw: string | null;
  dropped: number | null;
  data: unknown;
};

export type RejectedRow = { device_id: string; data: unknown };

// I2 응답의 alerts 한 항목과 명령 (I2 2·4절)
export type AlertItem = { seq: number; alert_id: string | null; notified: boolean };
export type Command = { type: "alert_closed"; boot_id: number; seq: number };
export type DeviceResponse = { alerts: AlertItem[]; commands: Command[] };

export type IngestDeps = {
  // 기기의 토큰 해시. 없는 기기면 null
  loadTokenHash(deviceId: string): Promise<string | null>;
  // (device_id, boot_id, seq)가 같은 기록은 넣지 않는다. 새로 넣은 개수를 돌려준다
  saveRecords(rows: RecordRow[]): Promise<number>;
  saveRejected(rows: RejectedRow[]): Promise<void>;
  // 기록을 넣은 뒤의 DB 상태로 응답을 만든다 (DB 함수 public.ingest_response)
  loadResponse(deviceId: string, bootId: number, seqs: number[]): Promise<DeviceResponse>;
};

const reply = (status: number, body: unknown) => Response.json(body, { status });

export async function sha256(text: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function readLimited(req: Request): Promise<string | null> {
  const chunks: BlobPart[] = [];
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
const count = (v: unknown) => (int(v) !== null && (v as number) >= 0 ? (v as number) : null);

export async function handle(req: Request, deps: IngestDeps): Promise<Response> {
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
  if (!Array.isArray(body.records) || body.records.length > MAX_RECORDS) return reply(400, { error: "records" });

  try {
    // 토큰은 해시끼리 비교한다. 없는 기기와 틀린 토큰은 같은 응답을 준다.
    const tokenHash = await deps.loadTokenHash(device);
    if (tokenHash === null || tokenHash !== (await sha256(token))) return reply(401, { error: "token" });

    const rows: RecordRow[] = [];
    const rejected: RejectedRow[] = [];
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
          dropped: count(body.dropped), // 이번 부팅에서 기기가 버린 기록의 누적 수 (묶음 단위 값)
          data: r,
        });
      } else {
        rejected.push({ device_id: device, data: r });
      }
    }

    const saved = rows.length ? await deps.saveRecords(rows) : 0;
    if (rejected.length) await deps.saveRejected(rejected);

    // 응답 계산이 실패하면 500을 준다. 기기는 같은 묶음을 다시 보내고, 기록은 중복으로 빠진다.
    const { alerts, commands } = await deps.loadResponse(device, boot, rows.map((r) => r.seq));
    return reply(200, {
      saved,
      duplicated: rows.length - saved,
      rejected: rejected.length,
      alerts,
      commands,
      voice: null, // 가족 음성(B8) 전까지 null
    });
  } catch (e) {
    console.error("ingest failed", (e as Error).message);
    return reply(500, { error: "database" });
  }
}
