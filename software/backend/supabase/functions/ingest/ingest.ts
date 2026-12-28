// 안부등 원본 기록 수신의 처리 부분. 규격은 hardware/share_ai/README.md, 응답(I2)은 software/backend/docs/I2_응답_제안.md.
// DB 연결은 IngestDeps로 받아 단위 시험에서 흉내 낸다. index.ts가 Supabase에 연결한다.

export const MAX_BODY = 64 * 1024;
export const MAX_RECORDS = 60;
// 가족 음성 내려받기 주소의 유효 시간(초). 1시간은 S3 서명 주소의 흔한 기본값이다.
// 기기가 바쁘거나(확인 중 등) 내려받기를 한 번 실패해도 넉넉하다. 기기가 받은 번호를 voice_version으로 보내기 전까지는 묶음마다 새 주소를 받는다.
export const VOICE_URL_TTL_S = 60 * 60;
export const DEVICE_ID = /^[A-Za-z0-9_-]{1,32}$/;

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
// voice: 기기가 보낸 voice_version이 가구의 지금 음성 번호와 다를 때의 지금 음성 번호와 voice 버킷 안 경로 (I2 5절).
// 가구에 음성이 없으면 { version: 0, path: null }이다 (내장 음성으로 돌아가라는 뜻). 같으면 null
export type VoiceRef = { version: number; path: string | null };
// settings: 기기의 지금 가구의 생활 시간 설정 (B14, I2 9절). 늘 온다. 가구나 설정이 없으면 DB가 기본값을 채운다.
// night_*_min은 한국 시간 0시부터의 분, away_until은 부재 끝의 유닉스 초(정수)이고 부재가 아니면 null이다.
export type DeviceSettings = {
  night_from_min: number;
  night_to_min: number;
  idle_limit_min: number;
  away_until: number | null;
};
export type DeviceResponse = {
  alerts: AlertItem[];
  commands: Command[];
  voice: VoiceRef | null;
  settings: DeviceSettings;
};

export type IngestDeps = {
  // 기기의 토큰 해시. 없는 기기면 null
  loadTokenHash(deviceId: string): Promise<string | null>;
  // (device_id, boot_id, seq)가 같은 기록은 넣지 않는다. 새로 넣은 개수를 돌려준다
  saveRecords(rows: RecordRow[]): Promise<number>;
  saveRejected(rows: RejectedRow[]): Promise<void>;
  // 기록을 넣은 뒤의 DB 상태로 응답을 만든다 (DB 함수 public.ingest_response)
  // voiceVersion은 기기가 보낸 voice_version이다. 보내지 않았으면 null이고 응답의 voice도 null이다
  loadResponse(deviceId: string, bootId: number, seqs: number[], voiceVersion: number | null): Promise<DeviceResponse>;
  // voice 버킷 안 경로의 내려받기 주소(서명 주소, VOICE_URL_TTL_S초 동안 유효)
  signVoiceUrl(path: string): Promise<string>;
};

const reply = (status: number, body: unknown) => Response.json(body, { status });

export async function sha256(text: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export async function readLimited(req: Request): Promise<string | null> {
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

// 경로가 없으면(가구에 음성이 없다) 주소를 만들지 않고 url을 null로 준다.
// 주소를 만들지 못하면 voice만 null로 주고 기록·알림 응답은 그대로 준다. 기기는 다음 묶음에서 다시 받는다.
async function voiceLink(voice: VoiceRef, deps: IngestDeps) {
  if (voice.path === null) return { version: voice.version, url: null };
  try {
    return { version: voice.version, url: await deps.signVoiceUrl(voice.path) };
  } catch (e) {
    console.error("voice url failed", (e as Error).message);
    return null;
  }
}

// 기기에 주는 settings. DB가 준 값을 약속(I2 9절)의 순서로 다시 담는다. 값은 바꾸지 않는다.
// DB 함수가 settings를 주지 않으면(마이그레이션 전의 DB) null로 준다. 500을 주면 기기가 같은 묶음을 계속 다시 보내기 때문이다.
const settingsBody = (s: DeviceSettings | null | undefined) =>
  s
    ? {
      night_from_min: s.night_from_min,
      night_to_min: s.night_to_min,
      idle_limit_min: s.idle_limit_min,
      away_until: s.away_until,
    }
    : null;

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
    // voice_version이 없거나 0 이상의 정수가 아니면 보내지 않은 것으로 본다 (voice는 null).
    const v = int32(body.voice_version);
    const voiceVersion = v !== null && v >= 0 ? v : null;
    const res = await deps.loadResponse(device, boot, rows.map((r) => r.seq), voiceVersion);
    return reply(200, {
      saved,
      duplicated: rows.length - saved,
      rejected: rejected.length,
      alerts: res.alerts,
      commands: res.commands,
      voice: res.voice ? await voiceLink(res.voice, deps) : null,
      settings: settingsBody(res.settings),
    });
  } catch (e) {
    console.error("ingest failed", (e as Error).message);
    return reply(500, { error: "database" });
  }
}
