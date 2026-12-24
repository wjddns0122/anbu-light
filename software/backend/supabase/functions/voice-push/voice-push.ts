// 음성 바로 보내기(F11)의 기기 쪽 처리. 설계는 software/backend/docs/F11_음성_바로_보내기.md, 규격은 hardware/share_ai/openapi.yaml.
// DB 연결은 VoicePushDeps로 받아 단위 시험에서 흉내 낸다. index.ts가 Supabase에 연결한다.
// 기기 인증은 수신 함수(ingest)와 같다: X-Device-Token을 SHA-256 해시로 바꿔 devices.token_hash와 비교하고,
// 없는 기기와 틀린 토큰은 같은 응답(401)을 준다.
//   GET  ?device_id=<id>&wait=<1..25>  롱 폴링. 틀 음성이 있으면 200 { id, url, duration_ms }, wait초 안에 없으면 204
//   POST { device_id, id, event }       재생 결과 (played·heard·failed). 200 { ok: true }, 없는 id 404
import { DEVICE_ID, readLimited, sha256 } from "../ingest/ingest.ts";

// 롱 폴링 시간(초). 1~25로 자르고, 없거나 정수로 읽을 수 없으면 가장 긴 25초로 본다.
// 요청 하나는 wait초 + DB 한 번 남짓에 끝난다 (Edge Function 실행 제한 150초보다 훨씬 짧다).
export const WAIT_MIN_S = 1;
export const WAIT_MAX_S = 25;
// 기다리는 동안 DB를 다시 보는 간격
export const POLL_INTERVAL_MS = 1000;
// 내려받기 주소의 유효 시간(초). 기기는 받자마자 받으면서 트므로 5분이면 넉넉하다.
// 그 안에 못 받으면 120초 뒤 DB가 같은 음성을 다시 주고, 이때 새 주소를 만든다.
export const PUSH_URL_TTL_S = 5 * 60;
export const ACK_EVENTS = ["played", "heard", "failed"] as const;
export type AckEvent = (typeof ACK_EVENTS)[number];
const UUID = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

// DB 함수 public.claim_voice_push가 돌려주는 행. 경로는 서명 주소로만 기기에 전한다.
export type ClaimedPush = { id: string; storage_path: string; duration_ms: number };

export type VoicePushDeps = {
  // 기기의 토큰 해시. 없는 기기면 null
  loadTokenHash(deviceId: string): Promise<string | null>;
  // 기기의 지금 가구에서 틀 음성 하나를 가져가고 delivered_at·attempts를 바꾼다 (DB 함수 public.claim_voice_push). 없으면 null
  claim(deviceId: string): Promise<ClaimedPush | null>;
  // 재생 결과를 남긴다 (DB 함수 public.ack_voice_push). 기기의 지금 가구에 그 행이 없으면 false
  ack(deviceId: string, id: string, event: AckEvent): Promise<boolean>;
  // voice-push 버킷 안 경로의 내려받기 주소 (서명 주소, PUSH_URL_TTL_S초 동안 유효)
  signUrl(path: string): Promise<string>;
  // 시험에서 시계를 흉내 내려고 받는다
  sleep(ms: number): Promise<void>;
  now(): number;
};

const reply = (status: number, body: unknown) => Response.json(body, { status });

export function parseWait(raw: string | null): number {
  const n = raw === null ? Number.NaN : Number.parseInt(raw, 10);
  if (!Number.isFinite(n)) return WAIT_MAX_S;
  return Math.min(WAIT_MAX_S, Math.max(WAIT_MIN_S, n));
}

// 토큰은 해시끼리 비교한다. 없는 기기와 틀린 토큰은 구별하지 않는다.
async function tokenMatches(deviceId: string, token: string, deps: VoicePushDeps) {
  const tokenHash = await deps.loadTokenHash(deviceId);
  return tokenHash !== null && tokenHash === (await sha256(token));
}

// 1초마다 DB를 보며 wait초까지 기다린다. 기기가 연결을 끊으면 더 보지 않는다
// (끊긴 뒤에 가져간 음성은 120초 뒤 다시 준다).
async function poll(req: Request, token: string, deps: VoicePushDeps): Promise<Response> {
  const params = new URL(req.url).searchParams;
  const device = params.get("device_id") ?? "";
  if (!DEVICE_ID.test(device)) return reply(400, { error: "device_id" });
  const wait = parseWait(params.get("wait"));

  try {
    if (!(await tokenMatches(device, token, deps))) return reply(401, { error: "token" });

    const deadline = deps.now() + wait * 1000;
    while (!req.signal.aborted) {
      const push = await deps.claim(device);
      if (push) {
        // 주소를 만들지 못하면 500을 준다. 가져간 음성은 120초 뒤 다시 준다 (3번까지).
        let url: string;
        try {
          url = await deps.signUrl(push.storage_path);
        } catch (e) {
          console.error("voice-push url failed", (e as Error).message);
          return reply(500, { error: "storage" });
        }
        return reply(200, { id: push.id, url, duration_ms: push.duration_ms });
      }
      const left = deadline - deps.now();
      if (left <= 0) break;
      await deps.sleep(Math.min(POLL_INTERVAL_MS, left));
    }
    return new Response(null, { status: 204 });
  } catch (e) {
    console.error("voice-push poll failed", (e as Error).message);
    return reply(500, { error: "database" });
  }
}

async function ack(req: Request, token: string, deps: VoicePushDeps): Promise<Response> {
  const text = await readLimited(req);
  if (text === null) return reply(413, { error: "size" });

  let body;
  try {
    body = JSON.parse(text);
  } catch {
    return reply(400, { error: "json" });
  }
  const device = body?.device_id;
  const id = body?.id;
  const event = body?.event;
  if (typeof device !== "string" || !DEVICE_ID.test(device)) return reply(400, { error: "device_id" });
  if (typeof id !== "string" || !UUID.test(id)) return reply(400, { error: "id" });
  if (!ACK_EVENTS.includes(event)) return reply(400, { error: "event" });

  try {
    if (!(await tokenMatches(device, token, deps))) return reply(401, { error: "token" });
    // 이미 남긴 값은 DB가 그대로 둔다. 같은 알림을 다시 보내도 200이다.
    if (!(await deps.ack(device, id, event))) return reply(404, { error: "not found" });
    return reply(200, { ok: true });
  } catch (e) {
    console.error("voice-push ack failed", (e as Error).message);
    return reply(500, { error: "database" });
  }
}

export async function handle(req: Request, deps: VoicePushDeps): Promise<Response> {
  if (req.method !== "GET" && req.method !== "POST") return reply(404, { error: "not found" });

  const token = req.headers.get("X-Device-Token") ?? "";
  if (!token) return reply(401, { error: "token" });
  return req.method === "GET" ? await poll(req, token, deps) : await ack(req, token, deps);
}
