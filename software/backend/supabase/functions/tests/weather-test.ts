// B10 weather 함수 단위 시험. 기상청과 DB는 흉내 낸다 (네트워크, 키 없이 돈다).
// 응답 자료는 알려진 형식대로 이 파일에서 만든 것이고 실제 응답이 아니다.
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/weather-test.ts
import { assert, assertEquals, assertThrows } from "jsr:@std/assert@1";
import { parseWarnings, type Warning, WarningSourceError } from "../weather/kma.ts";
import { handle, type WeatherDeps } from "../weather/weather.ts";

const SECRET = "test-webhook-secret";
const API_KEY = "test-kma-key";
const HEADER = "# REG_UP, REG_UP_KO, REG_ID, REG_KO, TM_FC, TM_EF, WRN, LVL, CMD, ED_TM";

type Row = { id?: string; ef?: string; wrn?: string; lvl?: string; cmd?: string; ed?: string };
const row = ({ id = "L1100200", ef = "202612240900", wrn = "한파", lvl = "주의", cmd = "발표", ed = "" }: Row = {}) =>
  `L1100000, 서울특별시  , ${id}, 서울동북권  , 202612240600, ${ef}, ${wrn}  , ${lvl}  , ${cmd}  , ${ed}=`;
const page = (...rows: string[]) => ["#START7777", HEADER, ...rows, "#7777END", ""].join("\n");
const COLD: Warning = {
  region_code: "L1100200",
  kind: "cold",
  level: "advisory",
  effective_at: "2026-12-24T09:00:00+09:00",
};

// EUC-KR로 바꾸는 표준 함수가 없어, 두 바이트 글자를 모두 풀어 거꾸로 찾는 표를 만든다.
function eucKr(text: string): Uint8Array<ArrayBuffer> {
  const decoder = new TextDecoder("euc-kr");
  const table = new Map<string, number[]>();
  for (let a = 0xa1; a <= 0xfe; a++) {
    for (let b = 0xa1; b <= 0xfe; b++) table.set(decoder.decode(new Uint8Array([a, b])), [a, b]);
  }
  return new Uint8Array([...text].flatMap((c) => c.charCodeAt(0) < 0x80 ? [c.charCodeAt(0)] : table.get(c)!));
}

function fakeDeps(respond: () => Response | Promise<Response>, opts: { apiKey?: string; saveFails?: boolean } = {}) {
  const urls: URL[] = [];
  const saved: Warning[][] = [];
  const failures: string[] = [];
  const deps: WeatherDeps = {
    apiKey: "apiKey" in opts ? opts.apiKey : API_KEY,
    fetch: (input) => {
      urls.push(new URL(String(input)));
      return Promise.resolve().then(respond);
    },
    saveWarnings: (w) => {
      if (opts.saveFails) return Promise.reject(new Error("db"));
      saved.push(w);
      return Promise.resolve();
    },
    recordFailure: (reason) => {
      failures.push(reason);
      return Promise.resolve();
    },
  };
  return { deps, urls, saved, failures };
}

const call = (secret = SECRET, method = "POST") =>
  new Request("http://localhost/functions/v1/weather", { method, headers: { Authorization: `Bearer ${secret}` } });

// 로그까지 모아, 실패했을 때 키나 주소가 어디에도 없는지 본다.
async function run(deps: WeatherDeps) {
  const logs: string[] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => logs.push(args.map(String).join(" "));
  try {
    const res = await handle(call(), deps, SECRET);
    return { status: res.status, body: await res.text(), logs };
  } finally {
    console.error = original;
  }
}

Deno.test("주의보·경보·중대경보를 구역·종류·단계·발효시각으로 읽는다", () => {
  assertEquals(
    parseWarnings(page(
      row(),
      row({ id: "L1100000", wrn: "폭염", lvl: "경보", cmd: "변경" }),
      row({ wrn: "폭염", lvl: "중대경보" }),
      row({ wrn: "폭염", lvl: "중대" }),
    )),
    [
      COLD,
      { ...COLD, region_code: "L1100000", kind: "heat", level: "warning" },
      { ...COLD, kind: "heat", level: "critical" },
      { ...COLD, kind: "heat", level: "critical" },
    ],
  );
});

Deno.test("예비특보, 해제, 다른 종류의 특보는 넣지 않는다", () => {
  assertEquals(
    parseWarnings(page(
      row({ lvl: "예비" }),
      row({ cmd: "해제" }),
      row({ cmd: "변경해제" }),
      row({ wrn: "열대야" }),
      row({ id: "S1131200", wrn: "풍랑" }),
    )),
    [],
  );
});

Deno.test("같은 구역·종류가 두 행이면 특보인 행을 남긴다", () => {
  assertEquals(parseWarnings(page(row({ cmd: "해제" }), row())), [COLD]);
});

Deno.test("아직 발효되지 않은 특보는 발효시각 그대로 넘긴다 (DB가 시각으로 거른다)", () => {
  assertEquals(parseWarnings(page(row({ ef: "202612312100" })))[0].effective_at, "2026-12-31T21:00:00+09:00");
});

Deno.test("해제 예고 문구(ED_TM)에 쉼표가 있어도 읽고, 해제로 보지 않는다", () => {
  assertEquals(parseWarnings(page(row({ ed: "07일 오전(09시~12시)," }))), [COLD]);
});

Deno.test("끝 표시가 없거나 머리글이 공백으로 나뉘어도 읽는다", () => {
  assertEquals(parseWarnings(["#START7777", HEADER.replaceAll(",", " "), row()].join("\r\n")), [COLD]);
});

Deno.test("줄표가 붙은 머리글과 # 설명 줄이 있는 응답(help=1)을 읽는다", () => {
  const help = [
    "#START7777",
    "#--------------------------------------------------",
    "#  특보현황 조회",
    "#  1. REG_UP    : 상위 특보구역코드",
    "#  2. REG_UP_KO : 상위 특보구역명",
    "#--------------------------------------------------",
    "# REG_UP, REG_UP_KO-------, REG_ID--, REG_KO-------, TM_FC-------, TM_EF-------, WRN--, LVL--, CMD--, ED_TM",
  ];
  assertEquals(parseWarnings([...help, row(), "#7777END"].join("\n")), [COLD]);
  assertEquals(parseWarnings([...help, "#7777END"].join("\n")), []);
});

Deno.test("머리글이 있고 자료 행이 없으면 특보 없음이다", () => {
  assertEquals(parseWarnings(page()), []);
});

Deno.test("예상한 형식이 아니면 실패로 본다", () => {
  const bad: Record<string, string> = {
    "빈 응답": "",
    "HTML 오류 화면": "<html><body>오류</body></html>",
    "JSON": "[]",
    "시작 표시만 있음": "#START7777\n#7777END",
    "열 순서가 다른 머리글": ["#START7777", HEADER.replace("WRN, LVL", "LVL, WRN"), row()].join("\n"),
    "잘린 행": page(row().slice(0, -1)),
    "모자란 열": page("L1100000, 서울특별시, L1100200="),
    "코드로 온 종류": page(row({ wrn: "C" })),
    "모르는 폭염 표기": page(row({ wrn: "폭염중대경보" })),
    "모르는 한파 표기": page(row(), row({ wrn: "한파주의보" })),
    "모르는 단계": page(row({ lvl: "2" })),
    "빈 발표 구분": page(row({ cmd: "" })),
    "틀린 구역 코드": page(row({ id: "서울" })),
    "틀린 발효시각": page(row({ ef: "202602300900" })),
  };
  for (const [name, text] of Object.entries(bad)) {
    assertThrows(() => parseWarnings(text), WarningSourceError, "알 수 없는 응답 형식", name);
  }
});

Deno.test("EUC-KR과 UTF-8 응답을 읽어 통째로 저장한다. 발효시각 기준으로 부른다", async () => {
  for (const body of [eucKr(page(row())), page(row())]) {
    const { deps, urls, saved, failures } = fakeDeps(() => new Response(body));
    const res = await run(deps);
    assertEquals([res.status, res.body], [200, '{"saved":1}']);
    assertEquals(saved, [[COLD]]);
    assertEquals(failures, []);
    assertEquals(urls.length, 1);
    assertEquals(urls[0].protocol, "https:");
    assertEquals(urls[0].searchParams.get("fe"), "e");
    assertEquals(urls[0].searchParams.get("authKey"), API_KEY);
  }
});

Deno.test("특보가 없는 정상 응답은 빈 목록으로 저장한다", async () => {
  const { deps, saved } = fakeDeps(() => new Response(page()));
  assertEquals((await run(deps)).status, 200);
  assertEquals(saved, [[]]);
});

Deno.test("키가 없으면 기상청을 부르지 않고 '키 없음'을 남긴다", async () => {
  for (const apiKey of [undefined, "", "  "]) {
    const { deps, urls, saved, failures } = fakeDeps(() => new Response(page()), { apiKey });
    assertEquals((await run(deps)).status, 200);
    assertEquals([urls.length, saved.length, failures], [0, 0, ["키 없음"]]);
  }
});

Deno.test("실패하면 저장하지 않고, 이유·응답·로그에 키나 주소를 남기지 않는다", async () => {
  const address = `https://apihub.kma.go.kr/x?authKey=${API_KEY}`;
  const cases: [string, () => Response | Promise<Response>, string][] = [
    ["401", () => new Response(address, { status: 401 }), "기상청 인증 실패 (HTTP 401, 키 확인)"],
    ["403", () => new Response(address, { status: 403 }), "기상청 활용신청 없음 (HTTP 403)"],
    ["500", () => new Response(address, { status: 500 }), "기상청 오류 (HTTP 500)"],
    ["연결 오류", () => Promise.reject(new TypeError(`error sending request for url (${address})`)), "기상청 응답 없음 (연결 오류나 시간 초과)"],
    ["HTML", () => new Response(`<html>${address}</html>`), "알 수 없는 응답 형식 (시작 표시 없음)"],
    ["깨진 글자", () => new Response(new Uint8Array([0x23, 0xff, 0xff])), "알 수 없는 응답 형식 (글자 인코딩)"],
  ];
  for (const [name, respond, reason] of cases) {
    const { deps, saved, failures } = fakeDeps(respond);
    const res = await run(deps);
    assertEquals([res.status, saved.length, failures], [502, 0, [reason]], name);
    const seen = [res.body, ...res.logs, ...failures].join("\n");
    assert(res.logs.length > 0, name);
    assert(!seen.includes(API_KEY) && !seen.includes("apihub") && !seen.includes("authKey"), name);
  }
});

Deno.test("DB 저장이 실패하면 실패 이유를 남긴다", async () => {
  const { deps, failures } = fakeDeps(() => new Response(page(row())), { saveFails: true });
  assertEquals((await run(deps)).status, 500);
  assertEquals(failures, ["DB 저장 실패"]);
});

Deno.test("비밀값이 틀리거나 POST가 아니면 아무것도 하지 않는다", async () => {
  const { deps, urls, failures } = fakeDeps(() => new Response(page()));
  assertEquals((await handle(call("wrong"), deps, SECRET)).status, 401);
  assertEquals((await handle(call(""), deps, "")).status, 401);
  assertEquals((await handle(call(SECRET, "GET"), deps, SECRET)).status, 405);
  assertEquals([urls.length, failures.length], [0, 0]);
});
