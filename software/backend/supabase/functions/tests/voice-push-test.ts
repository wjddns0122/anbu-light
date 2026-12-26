// 음성 바로 보내기(B13) 함수(voice-push) 단위 시험. DB, Storage, 시계는 흉내 낸다 (네트워크, 비밀값 없이 돈다).
// 어느 행을 줄지(가구, 틀 시각, 24시간, 3번, 120초)와 재생 결과를 남기는 규칙은 DB 함수 public.claim_voice_push·ack_voice_push가 맡고
// tests/database/voice_push.test.sql에서 시험한다. 여기서는 인증, 롱 폴링(1초 간격, wait 자르기), 응답 모양을 본다.
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/voice-push-test.ts
import { assertEquals } from "jsr:@std/assert@1";
import { sha256 } from "../ingest/ingest.ts";
import {
  type AckEvent,
  type ClaimedPush,
  handle,
  parseWait,
  POLL_INTERVAL_MS,
  type VoicePushDeps,
  WAIT_MAX_S,
} from "../voice-push/voice-push.ts";

const TOKEN = "local-test-token";
const DEVICE = "f11-dev-a";
const PUSH_ID = "40000000-0000-4000-8000-0000000011a1";
const PUSH_PATH = "10000000-0000-0000-0000-0000000011aa/30000000-0000-4000-8000-0000000011a1.wav";
const PUSH: ClaimedPush = { id: PUSH_ID, storage_path: PUSH_PATH, duration_ms: 12000 };
const signed = (path: string) => `https://example.supabase.co/storage/v1/object/sign/voice-push/${path}?token=test`;

type Call =
  | ["loadTokenHash", string]
  | ["claim", string, number]
  | ["ack", string, string, AckEvent]
  | ["signUrl", string]
  | ["sleep", number];

// pushes: claim이 n번째(0부터)에 돌려줄 값. 다 쓰면 null (틀 음성 없음).
// acked: ack_voice_push처럼 처음 남긴 값만 지킨다 (같은 알림을 다시 보내도 바뀌지 않는다).
function fakeDeps(
  opts: {
    pushes?: (ClaimedPush | null)[];
    tokenHash?: string | null;
    known?: string[];
    claimError?: boolean;
    signError?: boolean;
  } = {},
) {
  const calls: Call[] = [];
  const acked = new Map<string, number>();
  let clock = 0;
  let claims = 0;
  const deps: VoicePushDeps = {
    async loadTokenHash(deviceId) {
      calls.push(["loadTokenHash", deviceId]);
      return opts.tokenHash === undefined ? await sha256(TOKEN) : opts.tokenHash;
    },
    claim(deviceId) {
      calls.push(["claim", deviceId, clock]);
      if (opts.claimError) return Promise.reject(new Error("claim_voice_push: PGRST202"));
      return Promise.resolve(opts.pushes?.[claims++] ?? null);
    },
    ack(deviceId, id, event) {
      calls.push(["ack", deviceId, id, event]);
      if (!(opts.known ?? [PUSH_ID]).includes(id)) return Promise.resolve(false);
      const key = `${id}/${event}`;
      if (!acked.has(key)) acked.set(key, clock);
      return Promise.resolve(true);
    },
    signUrl(path) {
      calls.push(["signUrl", path]);
      if (opts.signError) return Promise.reject(new Error("voice-push: Object not found"));
      return Promise.resolve(signed(path));
    },
    sleep(ms) {
      calls.push(["sleep", ms]);
      clock += ms;
      return Promise.resolve();
    },
    now: () => clock,
  };
  return { deps, calls, acked, elapsed: () => clock };
}

const get = (query: string, token = TOKEN, signal?: AbortSignal) =>
  new Request(`http://localhost/functions/v1/voice-push?${query}`, {
    method: "GET",
    headers: token ? { "X-Device-Token": token } : {},
    signal,
  });

const post = (body: unknown, token = TOKEN) =>
  new Request("http://localhost/functions/v1/voice-push", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(token ? { "X-Device-Token": token } : {}) },
    body: JSON.stringify(body),
  });

const ackBody = (event: string, id = PUSH_ID) => ({ device_id: DEVICE, id, event });

// 1. 인증과 형식 (ingest와 같은 코드·같은 본문)
Deno.test("인증·형식 오류는 ingest와 같은 응답이고 DB 함수를 부르지 않는다", async () => {
  const cases: [Request, number, unknown, ReturnType<typeof fakeDeps> | null][] = [
    [new Request("http://localhost/functions/v1/voice-push", { method: "PUT" }), 404, { error: "not found" }, null],
    [get(`device_id=${DEVICE}&wait=1`, ""), 401, { error: "token" }, null],
    [get(`device_id=${DEVICE}&wait=1`, "wrong-token"), 401, { error: "token" }, null],
    [get(`device_id=${DEVICE}&wait=1`), 401, { error: "token" }, fakeDeps({ tokenHash: null })],
    [get("device_id=bad%20id!&wait=1"), 400, { error: "device_id" }, null],
    [get("wait=1"), 400, { error: "device_id" }, null],
    [post(ackBody("played"), ""), 401, { error: "token" }, null],
    [post(ackBody("played"), "wrong-token"), 401, { error: "token" }, null],
    [post(ackBody("played")), 401, { error: "token" }, fakeDeps({ tokenHash: null })],
    [post({ ...ackBody("played"), device_id: "bad id!" }), 400, { error: "device_id" }, null],
    [post(ackBody("played", "not-a-uuid")), 400, { error: "id" }, null],
    [post(ackBody("finished")), 400, { error: "event" }, null],
  ];
  for (const [req, status, body, given] of cases) {
    const fake = given ?? fakeDeps({ pushes: [PUSH] });
    const res = await handle(req, fake.deps);
    assertEquals(res.status, status, `${req.method} ${req.url}`);
    assertEquals(await res.json(), body);
    assertEquals(fake.calls.filter((c) => c[0] !== "loadTokenHash"), []);
  }
});

Deno.test("POST 본문이 없거나 JSON이 아니면 413·400이다", async () => {
  const { deps, calls } = fakeDeps();
  const empty = new Request("http://localhost/", { method: "POST", headers: { "X-Device-Token": TOKEN } });
  assertEquals((await handle(empty, deps)).status, 413);
  const broken = new Request("http://localhost/", { method: "POST", headers: { "X-Device-Token": TOKEN }, body: "{" });
  const res = await handle(broken, deps);
  assertEquals([res.status, await res.json()], [400, { error: "json" }]);
  assertEquals(calls, []);
});

// 2. 롱 폴링
Deno.test("틀 음성이 있으면 바로 200 { id, url, duration_ms }를 주고 경로는 서명 주소로만 전한다", async () => {
  const { deps, calls, elapsed } = fakeDeps({ pushes: [PUSH] });
  const res = await handle(get(`device_id=${DEVICE}&wait=25`), deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { id: PUSH_ID, url: signed(PUSH_PATH), duration_ms: 12000 });
  assertEquals(calls, [["loadTokenHash", DEVICE], ["claim", DEVICE, 0], ["signUrl", PUSH_PATH]]);
  assertEquals(elapsed(), 0);
});

Deno.test("기다리는 도중 음성이 오면 1초 간격으로 다시 보다가 그때 200을 준다", async () => {
  const { deps, calls, elapsed } = fakeDeps({ pushes: [null, null, PUSH] });
  const res = await handle(get(`device_id=${DEVICE}&wait=25`), deps);
  assertEquals(res.status, 200);
  assertEquals((await res.json()).id, PUSH_ID);
  assertEquals(calls.filter((c) => c[0] === "claim").map((c) => c[2]), [0, 1000, 2000]);
  assertEquals(elapsed(), 2 * POLL_INTERVAL_MS);
});

Deno.test("wait초 동안 없으면 204이고 본문이 없다 (0초부터 wait초까지 1초마다 본다)", async () => {
  const { deps, calls, elapsed } = fakeDeps();
  const res = await handle(get(`device_id=${DEVICE}&wait=3`), deps);
  assertEquals(res.status, 204);
  assertEquals(await res.text(), "");
  assertEquals(calls.filter((c) => c[0] === "claim").map((c) => c[2]), [0, 1000, 2000, 3000]);
  assertEquals(calls.filter((c) => c[0] === "sleep").map((c) => c[1]), [1000, 1000, 1000]);
  assertEquals(elapsed(), 3000);
  assertEquals(calls.some((c) => c[0] === "signUrl"), false);
});

Deno.test("wait는 1~25초로 자르고, 없거나 정수로 읽을 수 없으면 25초다", async () => {
  const cases: [string, number][] = [
    ["&wait=1", 1],
    ["&wait=25", 25],
    ["&wait=0", 1],
    ["&wait=-5", 1],
    ["&wait=100", 25],
    ["&wait=7.9", 7],
    ["&wait=abc", 25],
    ["&wait=", 25],
    ["", 25],
  ];
  for (const [query, seconds] of cases) {
    const { deps, calls, elapsed } = fakeDeps();
    const res = await handle(get(`device_id=${DEVICE}${query}`), deps);
    assertEquals(res.status, 204, query);
    assertEquals(elapsed(), seconds * 1000, query);
    assertEquals(calls.filter((c) => c[0] === "claim").length, seconds + 1, query);
  }
  assertEquals([parseWait(null), parseWait("12"), parseWait("26")], [WAIT_MAX_S, 12, WAIT_MAX_S]);
});

Deno.test("기기가 연결을 끊으면 더 보지 않는다", async () => {
  const controller = new AbortController();
  const { deps, calls } = fakeDeps();
  const sleep = deps.sleep;
  deps.sleep = async (ms) => {
    await sleep(ms);
    if (calls.filter((c) => c[0] === "sleep").length === 2) controller.abort();
  };
  const res = await handle(get(`device_id=${DEVICE}&wait=25`, TOKEN, controller.signal), deps);
  assertEquals(res.status, 204);
  assertEquals(calls.filter((c) => c[0] === "claim").length, 2);
});

Deno.test("DB 오류는 500 database, 서명 주소를 만들지 못하면 500 storage다", async () => {
  const db = fakeDeps({ claimError: true });
  const res = await handle(get(`device_id=${DEVICE}&wait=5`), db.deps);
  assertEquals([res.status, await res.json()], [500, { error: "database" }]);
  assertEquals(db.elapsed(), 0);

  const storage = fakeDeps({ pushes: [PUSH], signError: true });
  const res2 = await handle(get(`device_id=${DEVICE}&wait=5`), storage.deps);
  assertEquals([res2.status, await res2.json()], [500, { error: "storage" }]);
});

// 3. 재생 결과
Deno.test("played·heard·failed는 200 { ok: true }이고 기기 ID·음성 ID·결과를 그대로 넘긴다", async () => {
  for (const event of ["played", "heard", "failed"] as const) {
    const { deps, calls } = fakeDeps();
    const res = await handle(post(ackBody(event)), deps);
    assertEquals([res.status, await res.json()], [200, { ok: true }]);
    assertEquals(calls, [["loadTokenHash", DEVICE], ["ack", DEVICE, PUSH_ID, event]]);
  }
});

Deno.test("같은 결과를 여러 번 보내도 매번 200이고 처음 남긴 값이 그대로다", async () => {
  const { deps, acked } = fakeDeps();
  for (let i = 0; i < 3; i++) {
    const res = await handle(post(ackBody("played")), deps);
    assertEquals([res.status, await res.json()], [200, { ok: true }]);
    await deps.sleep(5000);
  }
  assertEquals([...acked.entries()], [[`${PUSH_ID}/played`, 0]]);
});

Deno.test("기기의 지금 가구에 없는 음성 ID는 404다", async () => {
  const { deps, calls } = fakeDeps({ known: [] });
  const res = await handle(post(ackBody("played", "40000000-0000-4000-8000-0000000011ff")), deps);
  assertEquals([res.status, await res.json()], [404, { error: "not found" }]);
  assertEquals(calls.at(-1), ["ack", DEVICE, "40000000-0000-4000-8000-0000000011ff", "played"]);
});
