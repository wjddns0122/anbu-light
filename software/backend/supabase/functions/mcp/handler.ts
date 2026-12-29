// mcp 함수의 처리: 로그인과 역할을 확인한 뒤, 채팅의 다섯 질문과 같은 사실 문장을 MCP 도구로 준다.
// 도구의 답은 부른 쪽의 AI(바깥 회사)로 간다고 보고, 설정(AI_HOUSEHOLD_IDS)에 있는 집만 가린 이름으로 준다.
// 연결은 공식 SDK의 상태 없는 Streamable HTTP다. 요청마다 서버를 새로 만들고 세션을 두지 않는다.
// 클라우드 배포가 병합 때마다 새로 받으므로 SDK와 zod의 버전을 고정한다.
import { createMcpHandler, McpServer } from "npm:@modelcontextprotocol/server@2.6.0";
import { z } from "npm:zod@4.6.7";
import { readSettings } from "../_shared/briefing/ai.ts";
import { activityFacts, attentionFacts, type FactDraft, householdStatusFacts, visitPendingFacts, weeklyAlertFacts } from "../_shared/briefing/facts.ts";
import { timeText } from "../_shared/briefing/format.ts";
import { letters } from "../_shared/briefing/mask.ts";
import type { BriefingData, HouseholdRow } from "../_shared/briefing/types.ts";
import { bearer, CallError, READ_LIMIT_MS, type StaffDeps, STATUS, withinReadLimit } from "../_shared/staff-function.ts";

const SAFETY = "위급하면 지금 바로 119에 전화해 주세요. 이 서비스는 위급을 판단하지 않습니다.";
const LEFT_OUT = "설정에 없는 집은 넣지 않았습니다. 이 답은 맡은 집 전부가 아니니 나머지는 대시보드에서 확인해 주세요.";
const NO_HOMES = "이 도구로 볼 수 있는 집이 없습니다. 설정에 없는 집은 넣지 않습니다. 확인이 필요한 집이 없다는 뜻이 아니니 대시보드에서 확인해 주세요.";
const NOT_FOUND = "그 이름의 집을 찾지 못했습니다. 위의 이름 가운데 하나를 그대로 넣어 주세요.";
const UNAVAILABLE = "자료를 모두 읽지 못했습니다. 알림이 없거나 정상이라는 뜻이 아닙니다. 잠시 뒤에 다시 불러 주세요.";

const INSTRUCTIONS = `고령 1인가구 안부확인 기관의 담당자가 맡은 집의 기록을 읽는 도구다. 읽기만 하고 아무것도 바꾸지 않는다.
- ${SAFETY} 사람이 쓰러졌거나 다쳤는지 묻는 말에는 119 안내를 먼저 전한다.
- 건강, 병, 까닭, 앞일은 이 자료로 알 수 없다. 짐작해서 덧붙이지 않는다.
- 집은 "가구 A"처럼 가린 이름으로만 나온다. 한 집을 묻는 도구에는 이 이름을 넣는다.
- 설정에 적힌 집만 나온다. 넣지 않은 집이 있다는 말이 답에 있으면 그대로 전한다.
- "기록 없음"은 "움직임 없음"이 아니다.`;
const CANNOT = "건강 상태나 위급한지는 알 수 없다.";

/** 설정에 있고 호출자에게 보이는 집만 남긴 자료. 별칭 칸은 가린 이름이다. */
type Visible = { data: BriefingData; homes: HouseholdRow[]; leftOut: boolean };

/**
 * 이름은 설정에 적힌 순서로 붙인다. 상태나 배정이 바뀌어도 같은 집은 같은 이름이다.
 * 보이는 집끼리 차례로 붙이면 배정이 바뀔 때 "가구 A"가 다른 집이 된다.
 */
function visibleOnly(data: BriefingData, allowed: ReadonlySet<string>): Visible {
  const names = new Map([...allowed].map((id, i) => [id, `가구 ${letters(i)}`]));
  const households = data.households.filter((r) => names.has(r.household_id)).map((r) => ({ ...r, alias: names.get(r.household_id)! }));
  const ids = new Set(households.map((r) => r.household_id));
  const mine = <T extends { household_id: string }>(rows: T[]) => rows.filter((r) => ids.has(r.household_id));
  const alerts = mine(data.alerts);
  const alertIds = new Set(alerts.map((a) => a.id));
  return {
    data: {
      households,
      alerts,
      visitResults: data.visitResults.filter((r) => alertIds.has(r.alert_id)),
      activity: mine(data.activity),
      assignments: mine(data.assignments),
    },
    homes: [...names.keys()].flatMap((id) => households.filter((r) => r.household_id === id)),
    leftOut: households.length < data.households.length,
  };
}

/** 띄어쓰기와 대소문자만 다르면 같은 이름으로 본다. */
const nameKey = (name: string) => name.normalize("NFKC").replace(/\s+/g, "").toUpperCase();

type Tool = { title: string; description: string } & (
  | { all: (data: BriefingData, now: Date) => FactDraft[] }
  | { one: (row: HouseholdRow, data: BriefingData, now: Date) => FactDraft[] }
);
/** 채팅의 다섯 질문과 이름도 문장도 같다 (_shared/briefing/chat.ts의 answerFor). */
const TOOLS: Record<string, Tool> = {
  attention: {
    title: "지금 확인이 필요한 집",
    description: `"지금 확인이 필요한 집은?"에 쓴다. 기관 단계 알림이 열린 집과 그 알림을 준다. 보호자 단계 알림이 열린 집과 기록이 오지 않는 집도 함께 준다. ${CANNOT}`,
    all: attentionFacts,
  },
  household_status: {
    title: "한 집의 지금 상태",
    description: `"가구 A는 지금 어때?"에 쓴다. 한 집의 열린 알림, 기기 연결, 마지막 움직임, 실내 온도와 습도를 준다. ${CANNOT}`,
    one: householdStatusFacts,
  },
  weekly_alerts: {
    title: "최근 7일의 알림",
    description: `"이번 주 알림을 정리해 줘"에 쓴다. 볼 수 있는 집 모두의 최근 7일 알림 수, 종료 사유, 보호자가 확인하기까지 걸린 시간을 준다. 다른 기간이나 한 집만 따로 세지 않는다. ${CANNOT}`,
    all: (data, now) => weeklyAlertFacts(data, now, null),
  },
  activity: {
    title: "한 집의 최근 활동",
    description: `"가구 A의 최근 활동은?"에 쓴다. 한 집의 최근 7일 움직임을 그 전 7일과 견준다. 열린 알림이 있거나 지금 기록이 오지 않으면 그것을 먼저 준다. 움직임이 달라진 까닭은 알 수 없다. ${CANNOT}`,
    one: activityFacts,
  },
  visit_pending: {
    title: "방문 결과가 없는 집",
    description: `"방문 결과가 아직 없는 집은?"에 쓴다. 방문을 요청했는데 방문 결과가 입력되지 않은 집과 알림을 준다. 방문했는지는 알 수 없다. ${CANNOT}`,
    all: (data) => visitPendingFacts(data, null),
  },
};

const HOUSEHOLD = z.string().describe('가린 집 이름. 예: "가구 A". 쓸 수 있는 이름은 모든 도구의 답 첫머리에 있다. 별칭이나 사람 이름은 넣지 않는다.');

type Answer = { lines: string[]; error?: string };

function answer(tool: Tool, household: string | undefined, { data, homes, leftOut }: Visible, now: Date): Answer {
  if (homes.length === 0) return { lines: [NO_HOMES] };
  const head = [`${timeText(now)} 기준. 볼 수 있는 집: ${homes.map((r) => r.alias).join(", ")}.`, ...(leftOut ? [LEFT_OUT] : [])];
  if ("all" in tool) return { lines: [...head, ...tool.all(data, now).map((f) => f.text)] };
  const row = homes.find((r) => nameKey(r.alias) === nameKey(household ?? ""));
  // 넣은 글은 되돌려 주지 않는다. 없는 이름이든 설정에 없는 집이든 답이 같다.
  if (!row) return { lines: [...head, NOT_FOUND], error: "unknown_household" };
  return { lines: [...head, ...tool.one(row, data, now).map((f) => f.text)] };
}

function buildServer(call: (name: string, household?: string) => Promise<Answer>): McpServer {
  const server = new McpServer(
    { name: "anbu-light", title: "제로 조작 안부등", version: "1.0.0" },
    { instructions: INSTRUCTIONS, capabilities: { tools: { listChanged: false } } },
  );
  for (const [name, tool] of Object.entries(TOOLS)) {
    const reply = async (household?: string) => {
      const { lines, error } = await call(name, household);
      return { content: [{ type: "text" as const, text: [...lines, SAFETY].join("\n") }], ...(error ? { isError: true } : {}) };
    };
    const config = {
      title: tool.title,
      description: tool.description,
      annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
    };
    // 모르는 인자는 오류로 돌려준다. 말없이 버리면 전체를 센 답이 한 집의 답으로 읽힌다.
    if ("one" in tool) server.registerTool(name, { ...config, inputSchema: z.strictObject({ household: HOUSEHOLD }) }, ({ household }) => reply(household));
    else server.registerTool(name, { ...config, inputSchema: z.strictObject({}) }, () => reply());
  }
  return server;
}

/** 요청 하나를 여는 시간의 한도(ms). 넘으면 본문 읽기든 답이든 끊는다. */
const TOTAL_LIMIT_MS = READ_LIMIT_MS + 1000;

export async function handle(req: Request, deps: StaffDeps, limits = { readMs: READ_LIMIT_MS, totalMs: TOTAL_LIMIT_MS }): Promise<Response> {
  const started = performance.now();
  const elapsed = () => Math.round(performance.now() - started);
  const refuse = (error: string, status: number, detail?: string, headers: Record<string, string> = {}) => {
    deps.log({ fn: "mcp", status, ms: elapsed(), error: detail ? `${error}:${detail}` : error });
    return Response.json({ error }, { status, headers: { "Cache-Control": "no-store", ...headers } });
  };
  // 규격은 Origin을 검사하라고 한다. 웹 화면에서 부르는 일은 없으므로 브라우저의 요청은 모두 막는다.
  if (req.headers.has("Origin")) return refuse("origin_not_allowed", 403);
  if (req.method !== "POST") return refuse("method_not_allowed", 405, undefined, { Allow: "POST" });
  try {
    const token = bearer(req);
    if (!token) throw new CallError("unauthorized");
    // 초기화와 도구 목록도 담당자에게만 준다.
    await withinReadLimit(limits.readMs, async (signal) => {
      const db = deps.connect(token, signal);
      const userId = await db.userId();
      if (!userId) throw new CallError("unauthorized");
      if (await db.role(userId) !== "staff") throw new CallError("not_staff");
    });
    const { allowedHouseholds } = readSettings(deps.env);
    const now = deps.now();
    const read = async (): Promise<Visible> => {
      // 설정이 비어 있으면 읽지도 않는다.
      if (allowedHouseholds.size === 0) return { data: { households: [], alerts: [], visitResults: [], activity: [], assignments: [] }, homes: [], leftOut: false };
      const data = await withinReadLimit(Math.max(0, limits.readMs - elapsed()), (signal) => deps.connect(token, signal).load(now));
      return visibleOnly(data, allowedHouseholds);
    };
    let loaded: Promise<Visible> | undefined;
    const call = async (name: string, household?: string): Promise<Answer> => {
      const log = (error?: string) => deps.log({ fn: "mcp", status: 200, ms: elapsed(), tool: name, ...(error ? { error } : {}) });
      try {
        const result = answer(TOOLS[name], household, await (loaded ??= read()), now);
        log(result.error);
        return result;
      } catch (error) {
        // SDK는 오류의 글을 그대로 답에 넣는다. 자료가 섞일 수 있어 여기서 정해 둔 말로 바꾼다.
        const known = error instanceof CallError ? error : new CallError("internal", error instanceof Error ? error.name : "unknown");
        const code = known.detail ? `${known.code}:${known.detail}` : known.code;
        log(code);
        return { lines: [UNAVAILABLE], error: code };
      }
    };
    const mcp = createMcpHandler(() => buildServer(call), {
      logger: {}, // SDK의 기록에는 요청 글이 섞일 수 있다
      maxSubscriptions: 0, // 바뀐 것을 알리는 긴 연결은 두지 않는다
      maxRequestBodySize: 64 * 1024,
    });
    // 끝나지 않는 본문이나 취소된 요청이 연결을 붙잡지 않게 한다. SDK는 본문을 읽을 때 신호를 보지 않아 본문에도 건다.
    const signal = AbortSignal.any([req.signal, AbortSignal.timeout(Math.max(0, limits.totalMs - elapsed()))]);
    const response = await mcp.fetch(new Request(req, { signal, body: req.body?.pipeThrough(new TransformStream(), { signal }) }));
    response.headers.set("Cache-Control", "no-store");
    return response;
  } catch (error) {
    const known = error instanceof CallError ? error : new CallError("internal", error instanceof Error ? error.name : "unknown");
    return refuse(known.code, STATUS[known.code], known.detail, known.code === "unauthorized" ? { "WWW-Authenticate": "Bearer" } : {});
  }
}
