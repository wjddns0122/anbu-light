// 기관 담당자가 브라우저에서 부르는 함수(briefing, chat)의 공통 입구: CORS, 메서드, 로그인과 역할 확인, 조회, 오류 코드, 기록.
// DB 연결은 staff-db.ts가 맡고, 시험은 가짜 연결을 넣는다.
import { corsHeaders } from "npm:@supabase/supabase-js@2/cors";
import { AI_BUDGET_MS, type AiSettings, type AiUsage, readSettings } from "./briefing/ai.ts";
import { LoadError } from "./briefing/load.ts";
import type { BriefingData } from "./briefing/types.ts";

/** 호출자의 토큰으로만 읽는 연결. signal이 멈추면 조회도 멈춘다. */
export type StaffDb = {
  /** 토큰의 주인. 토큰이 틀리거나 만료되었으면 null. */
  userId(): Promise<string | null>;
  role(userId: string): Promise<string | null>;
  load(now: Date): Promise<BriefingData>;
};

export type StaffDeps = {
  env(name: string): string | undefined;
  connect(token: string, signal: AbortSignal): StaffDb;
  /** Gemini를 부르는 fetch. */
  fetch: typeof fetch;
  now(): Date;
  log(line: LogLine): void;
};

/** 남기는 것은 이것뿐이다. 질문 글, 답, 별칭, 사용자 ID, 토큰은 칸이 없다. */
export type LogLine = {
  fn: string;
  status: number;
  ms: number;
  /** 로그인 확인과 조회에 걸린 시간. */
  read_ms?: number;
  error?: string;
  kind?: string;
  intent?: string;
  /** mcp가 부른 도구 이름. */
  tool?: string;
  by?: string;
  fallback?: string | null;
  calls?: number;
  tokens?: AiUsage;
};

export type ErrorCode = "method_not_allowed" | "unauthorized" | "not_staff" | "invalid_body" | "question_too_long" | "unavailable" | "internal";
export const STATUS: Record<ErrorCode, number> = {
  method_not_allowed: 405,
  unauthorized: 401,
  not_staff: 403,
  invalid_body: 400,
  question_too_long: 400,
  unavailable: 503,
  internal: 500,
};
export class CallError extends Error {
  constructor(readonly code: ErrorCode, readonly detail?: string) {
    super(code);
    this.name = "CallError";
  }
}

/** 로그인 확인과 조회의 한도(ms). 넘으면 unavailable이다. */
export const READ_LIMIT_MS = 4000;
/** 답까지의 한도(ms). 5초에서 오가는 시간을 남긴다. AI는 조회하고 남은 시간만 쓴다. */
const TOTAL_LIMIT_MS = 4600;

export type Work<Input> = {
  fn: string;
  /** 본문을 검사한다. 모양이 다르면 CallError. */
  parse(body: Record<string, unknown>): Input;
  run(input: Input, data: BriefingData, options: { settings: AiSettings; fetch: typeof fetch; now: Date; budgetMs: number }): Promise<{
    result: unknown;
    log: Partial<LogLine>;
  }>;
};

const json = (body: unknown, status: number) =>
  Response.json(body, { status, headers: { ...corsHeaders, "Cache-Control": "no-store" } });

export const bearer = (req: Request) => /^Bearer +([^\s]+)$/i.exec(req.headers.get("Authorization") ?? "")?.[1] ?? null;

async function readBody(req: Request): Promise<Record<string, unknown>> {
  let body: unknown;
  try {
    body = await req.json();
  } catch {
    throw new CallError("invalid_body");
  }
  if (typeof body !== "object" || body === null || Array.isArray(body)) throw new CallError("invalid_body");
  return body as Record<string, unknown>;
}

/** 한도 안에 읽는다. 조회가 중단 신호를 무시해도 한도가 되면 끝난다. */
export async function withinReadLimit<T>(limitMs: number, work: (signal: AbortSignal) => Promise<T>): Promise<T> {
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => {
      reject(new CallError("unavailable", "timeout"));
      controller.abort();
    }, limitMs);
  });
  try {
    return await Promise.race([work(controller.signal), timeout]);
  } catch (error) {
    throw error instanceof LoadError ? new CallError("unavailable", error.message) : error;
  } finally {
    clearTimeout(timer);
  }
}

export async function handleStaffCall<Input>(
  req: Request,
  work: Work<Input>,
  deps: StaffDeps,
  limits = { readMs: READ_LIMIT_MS, totalMs: TOTAL_LIMIT_MS },
): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  const started = performance.now();
  const elapsed = () => Math.round(performance.now() - started);
  let readMs: number | undefined;
  const finish = (body: unknown, status: number, line: Partial<LogLine>) => {
    deps.log({ fn: work.fn, status, ms: elapsed(), ...(readMs === undefined ? {} : { read_ms: readMs }), ...line });
    return json(body, status);
  };
  try {
    if (req.method !== "POST") throw new CallError("method_not_allowed");
    const token = bearer(req);
    if (!token) throw new CallError("unauthorized");
    const now = deps.now();
    const { input, data } = await withinReadLimit(limits.readMs, async (signal) => {
      const db = deps.connect(token, signal);
      const userId = await db.userId();
      if (!userId) throw new CallError("unauthorized");
      // 보호자도 같은 접근 정책으로 자기 집을 읽을 수 있으므로, 담당자인지 먼저 본다.
      if (await db.role(userId) !== "staff") throw new CallError("not_staff");
      const input = work.parse(await readBody(req));
      return { input, data: await db.load(now) };
    });
    readMs = elapsed();
    const { result, log } = await work.run(input, data, {
      settings: readSettings(deps.env),
      fetch: deps.fetch,
      now,
      budgetMs: Math.max(0, Math.min(AI_BUDGET_MS, limits.totalMs - readMs)),
    });
    return finish(result, 200, log);
  } catch (error) {
    // 모르는 오류의 글에는 자료가 섞일 수 있어 종류만 남긴다.
    const known = error instanceof CallError ? error : new CallError("internal", error instanceof Error ? error.name : "unknown");
    return finish({ error: known.code }, STATUS[known.code], { error: known.detail ? `${known.code}:${known.detail}` : known.code });
  }
}
