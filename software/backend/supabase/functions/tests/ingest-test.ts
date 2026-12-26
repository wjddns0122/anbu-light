// 수신 함수(ingest) 단위 시험. DB와 Storage는 흉내 낸다 (네트워크, 비밀값 없이 돈다).
// 응답 내용(alert_id, notified, 명령, 음성 버전, 생활 시간 설정)을 정하는 규칙은 DB 함수 public.ingest_response가 맡고
// tests/database/i2_response.test.sql에서 시험한다. 여기서는 수신 함수가 그 결과를 I2 모양으로 전하는지 본다.
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/ingest-test.ts
import { assertEquals } from "jsr:@std/assert@1";
import {
  type DeviceResponse,
  type DeviceSettings,
  handle,
  type IngestDeps,
  type RecordRow,
  sha256,
  type VoiceRef,
} from "../ingest/ingest.ts";

const TOKEN = "local-test-token";
const ALERT_A = "20000000-0000-0000-0000-0000000012a1";
const ALERT_B = "20000000-0000-0000-0000-0000000012b1";
const VOICE_PATH = "10000000-0000-0000-0000-0000000012aa/30000000-0000-4000-8000-000000000001.wav";
const signed = (path: string) => `https://example.supabase.co/storage/v1/object/sign/voice/${path}?token=test`;
// 생활 시간 설정이 없는 가구의 기본값 (B14, I2 9절): 22:00~07:00, 480분, 부재 없음
const DEFAULT_SETTINGS: DeviceSettings = {
  night_from_min: 1320,
  night_to_min: 420,
  idle_limit_min: 480,
  away_until: null,
};

type Call =
  | ["loadTokenHash", string]
  | ["saveRecords", number[]]
  | ["saveRejected", number]
  | ["loadResponse", string, number, number[], number | null]
  | ["signVoiceUrl", string];

// DB 함수가 주는 응답. voice를 적지 않으면 null, settings를 적지 않으면 기본값이다.
// settings에 null을 주면 settings가 없는 응답(마이그레이션 전의 DB)을 흉내 낸다.
type FakeResponse = Omit<DeviceResponse, "voice" | "settings"> & {
  voice?: VoiceRef | null;
  settings?: DeviceSettings | null;
};

// 기록 열쇠를 기억해 다시 온 기록은 넣지 않는다 (records의 on conflict do nothing과 같다).
function fakeDeps(
  opts: { response?: FakeResponse; responseError?: boolean; signError?: boolean; tokenHash?: string | null } = {},
) {
  const calls: Call[] = [];
  const rows: RecordRow[] = [];
  const stored = new Set<string>();
  const deps: IngestDeps = {
    async loadTokenHash(deviceId) {
      calls.push(["loadTokenHash", deviceId]);
      return opts.tokenHash === undefined ? await sha256(TOKEN) : opts.tokenHash;
    },
    saveRecords(given: RecordRow[]) {
      calls.push(["saveRecords", given.map((r) => r.seq)]);
      rows.push(...given);
      let saved = 0;
      for (const r of given) {
        const key = `${r.device_id}/${r.boot_id}/${r.seq}`;
        if (!stored.has(key)) {
          stored.add(key);
          saved++;
        }
      }
      return Promise.resolve(saved);
    },
    saveRejected(rows) {
      calls.push(["saveRejected", rows.length]);
      return Promise.resolve();
    },
    loadResponse(deviceId, bootId, seqs, voiceVersion) {
      calls.push(["loadResponse", deviceId, bootId, seqs, voiceVersion]);
      if (opts.responseError) return Promise.reject(new Error("ingest_response: PGRST202"));
      const r = opts.response ?? { alerts: [], commands: [] };
      const settings = r.settings === undefined ? DEFAULT_SETTINGS : r.settings;
      if (settings === null) {
        const { alerts, commands } = r;
        return Promise.resolve({ alerts, commands, voice: r.voice ?? null } as unknown as DeviceResponse);
      }
      return Promise.resolve({ ...r, voice: r.voice ?? null, settings });
    },
    signVoiceUrl(path) {
      calls.push(["signVoiceUrl", path]);
      if (opts.signError) return Promise.reject(new Error("voice: Object not found"));
      return Promise.resolve(signed(path));
    },
  };
  return { deps, calls, rows };
}

const post = (body: unknown, token = TOKEN) =>
  new Request("http://localhost/functions/v1/ingest", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(token ? { "X-Device-Token": token } : {}) },
    body: JSON.stringify(body),
  });

const batch = (records: unknown[], boot = 7) => ({
  device_id: "i2-dev-a",
  boot_id: boot,
  fw: "0.3.0",
  test_mode: false,
  records,
});

const MOTION_9 = { seq: 9, type: "motion", value: 1, uptime_ms: 1000 };
const EMERGENCY_10 = { seq: 10, type: "event", name: "emergency", value: 0, uptime_ms: 2000 };
const EMERGENCY_12 = { seq: 12, type: "event", name: "emergency", value: 0, uptime_ms: 3000 };

Deno.test("기록을 넣은 뒤 응답을 계산하고 alerts·commands·voice·settings를 기존 필드와 함께 200으로 준다", async () => {
  const response: FakeResponse = { alerts: [{ seq: 10, alert_id: ALERT_A, notified: true }], commands: [] };
  const { deps, calls } = fakeDeps({ response });
  const res = await handle(post(batch([MOTION_9, EMERGENCY_10, { seq: "x" }])), deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), {
    saved: 2,
    duplicated: 0,
    rejected: 1,
    alerts: [{ seq: 10, alert_id: ALERT_A, notified: true }],
    commands: [],
    voice: null,
    settings: DEFAULT_SETTINGS,
  });
  // 응답은 기록을 넣은 뒤에 계산하고, 형식이 맞는 기록의 seq만 넘긴다.
  assertEquals(calls, [
    ["loadTokenHash", "i2-dev-a"],
    ["saveRecords", [9, 10]],
    ["saveRejected", 1],
    ["loadResponse", "i2-dev-a", 7, [9, 10], null],
  ]);
});

Deno.test("같은 묶음을 다시 보내면 duplicated로 세고 같은 응답을 다시 준다", async () => {
  const response: FakeResponse = { alerts: [{ seq: 10, alert_id: ALERT_A, notified: true }], commands: [] };
  const { deps } = fakeDeps({ response });
  const first = await (await handle(post(batch([MOTION_9, EMERGENCY_10])), deps)).json();
  const again = await handle(post(batch([MOTION_9, EMERGENCY_10])), deps);
  assertEquals(again.status, 200);
  const body = await again.json();
  assertEquals([body.saved, body.duplicated, body.rejected], [0, 2, 0]);
  assertEquals(body.alerts, first.alerts);
});

Deno.test("비상 합치기: 합쳐진 비상 기록은 DB가 준 기존 알림 ID를 그대로 전한다", async () => {
  const response: FakeResponse = {
    alerts: [{ seq: 10, alert_id: ALERT_A, notified: true }, { seq: 12, alert_id: ALERT_A, notified: true }],
    commands: [],
  };
  const { deps } = fakeDeps({ response });
  const body = await (await handle(post(batch([EMERGENCY_10, EMERGENCY_12])), deps)).json();
  assertEquals(body.alerts, response.alerts);
});

Deno.test("닫힌 알림의 alert_closed 명령은 빈 묶음에도 전한다", async () => {
  const response: FakeResponse = { alerts: [], commands: [{ type: "alert_closed", boot_id: 7, seq: 12 }] };
  const { deps, calls } = fakeDeps({ response });
  const res = await handle(post(batch([])), deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), {
    saved: 0,
    duplicated: 0,
    rejected: 0,
    alerts: [],
    commands: [{ type: "alert_closed", boot_id: 7, seq: 12 }],
    voice: null,
    settings: DEFAULT_SETTINGS,
  });
  // 기록이 없으면 넣지 않고 응답만 계산한다.
  assertEquals(calls.map((c) => c[0]), ["loadTokenHash", "loadResponse"]);
});

Deno.test("닫힌 알림 뒤에 다시 누르면 새 알림 ID가 오고 명령은 없다", async () => {
  const response: FakeResponse = { alerts: [{ seq: 15, alert_id: ALERT_B, notified: true }], commands: [] };
  const { deps } = fakeDeps({ response });
  const body = await (await handle(post(batch([{ ...EMERGENCY_12, seq: 15 }])), deps)).json();
  assertEquals([body.alerts, body.commands], [response.alerts, []]);
});

Deno.test("부팅이 다르면 그 부팅 번호로 응답을 묻는다", async () => {
  const { deps, calls } = fakeDeps();
  const body = await (await handle(post(batch([MOTION_9], 8)), deps)).json();
  assertEquals(calls.at(-1), ["loadResponse", "i2-dev-a", 8, [9], null]);
  assertEquals(body.commands, []);
});

Deno.test("등록되지 않은 기기와 보호자가 없는 가구: notified false를 그대로 전한다", async () => {
  for (const alert_id of [null, ALERT_A]) {
    const response: FakeResponse = { alerts: [{ seq: 10, alert_id, notified: false }], commands: [] };
    const { deps } = fakeDeps({ response });
    const res = await handle(post(batch([EMERGENCY_10])), deps);
    assertEquals(res.status, 200);
    assertEquals((await res.json()).alerts, [{ seq: 10, alert_id, notified: false }]);
  }
});

Deno.test("온도 알림도 alerts에 전한다 (명령은 DB가 만들지 않는다)", async () => {
  const response: FakeResponse = { alerts: [{ seq: 3, alert_id: ALERT_A, notified: true }], commands: [] };
  const { deps } = fakeDeps({ response });
  const temp = { seq: 3, type: "event", name: "temp_high", value: 0, temp_c: 33.5 };
  const body = await (await handle(post(batch([temp])), deps)).json();
  assertEquals([body.alerts, body.commands], [response.alerts, []]);
});

Deno.test("응답 계산이 실패하면 500을 준다 (기기가 다시 보내고 기록은 중복으로 빠진다)", async () => {
  const { deps, calls } = fakeDeps({ responseError: true });
  const res = await handle(post(batch([EMERGENCY_10])), deps);
  assertEquals(res.status, 500);
  assertEquals(await res.json(), { error: "database" });
  assertEquals(calls.map((c) => c[0]), ["loadTokenHash", "saveRecords", "loadResponse"]);
});

Deno.test("인증·형식 오류는 기존 응답 그대로이고 기록을 넣지 않는다", async () => {
  const cases: [Request, number, IngestDeps | null][] = [
    [new Request("http://localhost/", { method: "GET" }), 404, null],
    [post(batch([EMERGENCY_10]), ""), 401, null],
    [post(batch([EMERGENCY_10]), "wrong-token"), 401, null],
    [post({ device_id: "bad id!", boot_id: 1, records: [] }), 400, null],
    [post({ device_id: "i2-dev-a", boot_id: 1, records: Array(61).fill(MOTION_9) }), 400, null],
    [post(batch([EMERGENCY_10])), 401, fakeDeps({ tokenHash: null }).deps],
  ];
  for (const [req, status, given] of cases) {
    const { deps, calls } = fakeDeps();
    const res = await handle(req, given ?? deps);
    assertEquals(res.status, status);
    assertEquals(calls.filter((c) => c[0] !== "loadTokenHash"), []);
  }
});

// 가족 음성 (B8, I2 5절). 기기 번호가 가구의 지금 음성 번호와 다른지는 DB 함수가 정하고, 수신 함수는 경로를 서명 주소로 바꾼다.
Deno.test("voice_version을 보내지 않으면 null로 묻고 voice는 null이다 (지금 펌웨어)", async () => {
  const { deps, calls } = fakeDeps();
  const body = await (await handle(post(batch([MOTION_9])), deps)).json();
  assertEquals(calls.at(-1), ["loadResponse", "i2-dev-a", 7, [9], null]);
  assertEquals(body.voice, null);
});

Deno.test("번호가 다르고 가구에 음성이 있으면 { version, url }을 주고 경로는 서명 주소로만 전한다", async () => {
  const response: FakeResponse = { alerts: [], commands: [], voice: { version: 4, path: VOICE_PATH } };
  const { deps, calls } = fakeDeps({ response });
  const res = await handle(post({ ...batch([MOTION_9]), voice_version: 3 }), deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.voice, { version: 4, url: signed(VOICE_PATH) });
  assertEquals(calls.slice(-2), [["loadResponse", "i2-dev-a", 7, [9], 3], ["signVoiceUrl", VOICE_PATH]]);
});

Deno.test("번호가 같으면 voice는 null이고 주소를 만들지 않는다", async () => {
  const { deps, calls } = fakeDeps();
  const body = await (await handle(post({ ...batch([]), voice_version: 4 }), deps)).json();
  assertEquals(calls.at(-1), ["loadResponse", "i2-dev-a", 7, [], 4]);
  assertEquals(body.voice, null);
});

Deno.test("번호가 다르고 가구에 음성이 없으면 { version: 0, url: null }을 주고 주소를 만들지 않는다", async () => {
  const response: FakeResponse = { alerts: [], commands: [], voice: { version: 0, path: null } };
  const { deps, calls } = fakeDeps({ response });
  const res = await handle(post({ ...batch([MOTION_9]), voice_version: 7 }), deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.voice, { version: 0, url: null });
  assertEquals(calls.at(-1), ["loadResponse", "i2-dev-a", 7, [9], 7]);
});

Deno.test("voice_version이 0 이상의 정수가 아니면 보내지 않은 것으로 본다", async () => {
  for (const given of ["3", -1, 1.5, 2 ** 31, null]) {
    const { deps, calls } = fakeDeps();
    const res = await handle(post({ ...batch([MOTION_9]), voice_version: given }), deps);
    assertEquals(res.status, 200);
    assertEquals(calls.at(-1), ["loadResponse", "i2-dev-a", 7, [9], null]);
  }
  const { deps, calls } = fakeDeps();
  await handle(post({ ...batch([MOTION_9]), voice_version: 0 }), deps);
  assertEquals(calls.at(-1), ["loadResponse", "i2-dev-a", 7, [9], 0]);
});

Deno.test("서명 주소를 만들지 못하면 voice만 null이고 기록·알림 응답은 그대로 준다", async () => {
  const response: FakeResponse = {
    alerts: [{ seq: 10, alert_id: ALERT_A, notified: true }],
    commands: [],
    voice: { version: 2, path: VOICE_PATH },
  };
  const { deps } = fakeDeps({ response, signError: true });
  const res = await handle(post({ ...batch([EMERGENCY_10]), voice_version: 1 }), deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), {
    saved: 1,
    duplicated: 0,
    rejected: 0,
    alerts: [{ seq: 10, alert_id: ALERT_A, notified: true }],
    commands: [],
    voice: null,
    settings: DEFAULT_SETTINGS,
  });
});

Deno.test("묶음의 dropped를 새로 넣는 기록마다 저장하고, 0 이상의 정수가 아니면 null로 둔다", async () => {
  const cases: [unknown, number | null][] = [[3, 3], [0, 0], [undefined, null], [-1, null], [1.5, null], ["3", null]];
  for (const [dropped, stored] of cases) {
    const { deps, rows } = fakeDeps();
    const res = await handle(post({ ...batch([MOTION_9, EMERGENCY_10]), dropped }), deps);
    assertEquals(res.status, 200);
    assertEquals(rows.map((r) => r.dropped), [stored, stored]);
  }
});

// 생활 시간 설정 (B14, I2 9절). 값(기본값, 자정 넘김, 부재)은 DB 함수가 정하고, 수신 함수는 그대로 전한다.
Deno.test("settings는 DB가 준 값을 그대로 전한다 (자정을 넘는 밤, 부재 끝 유닉스 초)", async () => {
  const settings: DeviceSettings = {
    night_from_min: 1410,
    night_to_min: 370,
    idle_limit_min: 720,
    away_until: 1767225600,
  };
  const { deps } = fakeDeps({ response: { alerts: [], commands: [], settings } });
  const res = await handle(post(batch([MOTION_9])), deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.settings, settings);
  // 키 순서도 약속과 같다 (night_from_min, night_to_min, idle_limit_min, away_until)
  assertEquals(Object.keys(body.settings), ["night_from_min", "night_to_min", "idle_limit_min", "away_until"]);
  assertEquals(Object.keys(body), ["saved", "duplicated", "rejected", "alerts", "commands", "voice", "settings"]);
});

Deno.test("settings는 빈 묶음, 음성 주소 실패, voice_version과 상관없이 늘 온다", async () => {
  const cases: [FakeResponse, unknown, boolean][] = [
    [{ alerts: [], commands: [] }, undefined, false],
    [{ alerts: [], commands: [], voice: { version: 2, path: VOICE_PATH } }, 1, true],
    [{ alerts: [], commands: [], voice: { version: 0, path: null } }, 3, false],
  ];
  for (const [response, voice_version, signError] of cases) {
    const { deps } = fakeDeps({ response, signError });
    const res = await handle(post({ ...batch([]), voice_version }), deps);
    assertEquals(res.status, 200);
    assertEquals((await res.json()).settings, DEFAULT_SETTINGS);
  }
});

Deno.test("DB 함수가 settings를 주지 않으면 (마이그레이션 전) settings는 null이고 200이다", async () => {
  const { deps } = fakeDeps({ response: { alerts: [], commands: [], settings: null } });
  const res = await handle(post(batch([MOTION_9])), deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals([body.saved, body.settings], [1, null]);
});
