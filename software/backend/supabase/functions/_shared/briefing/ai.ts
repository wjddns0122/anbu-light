// Gemini 연결. 부르는 쪽은 Ai 모양만 알고, 시험은 가짜 Ai를 넣는다.
// 요청 모양: Interactions API (https://ai.google.dev/api/interactions-api, 2026-12-28 확인)

export type AiRequest = {
  system: string;
  input: string;
  /** 응답의 JSON Schema. */
  schema: Record<string, unknown>;
  maxOutputTokens: number;
  signal: AbortSignal;
};
export type AiUsage = { input: number; output: number; thought: number };
export type AiReply = { text: string; usage: AiUsage };
export type Ai = (request: AiRequest) => Promise<AiReply>;

/** AI를 쓰지 못한 까닭. 화면이 아니라 기록과 시험에 쓴다. */
export type Fallback =
  | "no_key"
  | "no_allowed_households"
  | "household_not_allowed"
  | "unclear_name"
  | "timeout"
  | "network"
  | `http_${number}`
  | "bad_response"
  | "check_failed";

/** 까닭만 담는다. 서버가 준 오류 글과 주소는 키가 섞일 수 있어 담지 않는다. */
export class AiError extends Error {
  constructor(readonly reason: Fallback) {
    super(reason);
    this.name = "AiError";
  }
}

export const DEFAULT_MODEL = "gemini-3.5-flash-lite";
const ENDPOINT = "https://generativelanguage.googleapis.com/v1beta/interactions";

export type AiSettings = {
  apiKey: string | undefined;
  model: string;
  /** AI로 문장을 보내도 되는 가구. 비어 있으면 아무것도 보내지 않는다. */
  allowedHouseholds: ReadonlySet<string>;
};

/** 설정값을 읽는다. 함수에서는 `readSettings((name) => Deno.env.get(name))`으로 부른다. */
export function readSettings(env: (name: string) => string | undefined): AiSettings {
  return {
    apiKey: env("GEMINI_API_KEY")?.trim() || undefined,
    model: env("GEMINI_MODEL")?.trim() || DEFAULT_MODEL,
    allowedHouseholds: new Set((env("AI_HOUSEHOLD_IDS") ?? "").split(",").map((id) => id.trim()).filter(Boolean)),
  };
}

/** 키가 없으면 null. */
export function geminiAi(settings: AiSettings, fetcher: typeof fetch = fetch): Ai | null {
  const { apiKey, model } = settings;
  if (!apiKey) return null;
  return async ({ system, input, schema, maxOutputTokens, signal }) => {
    let response: Response;
    try {
      response = await fetcher(ENDPOINT, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
        body: JSON.stringify({
          model,
          store: false,
          system_instruction: system,
          input,
          response_format: { type: "text", mime_type: "application/json", schema },
          generation_config: { thinking_level: "minimal", max_output_tokens: maxOutputTokens },
        }),
        signal,
      });
    } catch {
      throw new AiError(signal.aborted ? "timeout" : "network");
    }
    if (!response.ok) {
      await response.body?.cancel();
      throw new AiError(`http_${response.status}`);
    }
    let body: unknown;
    try {
      body = await response.json();
    } catch {
      throw new AiError(signal.aborted ? "timeout" : "bad_response");
    }
    return readReply(body);
  };
}

type Interaction = {
  status?: string;
  steps?: { type?: string; content?: { type?: string; text?: string }[] }[];
  usage?: { total_input_tokens?: number; total_output_tokens?: number; total_thought_tokens?: number };
};

function readReply(body: unknown): AiReply {
  const reply = body as Interaction | null;
  if (reply?.status !== "completed" || !Array.isArray(reply.steps)) throw new AiError("bad_response");
  const text = reply.steps
    .filter((step) => step?.type === "model_output" && Array.isArray(step.content))
    .flatMap((step) => step.content!)
    .map((part) => (part?.type === "text" && typeof part.text === "string" ? part.text : ""))
    .join("");
  if (!text) throw new AiError("bad_response");
  return {
    text,
    usage: {
      input: reply.usage?.total_input_tokens ?? 0,
      output: reply.usage?.total_output_tokens ?? 0,
      thought: reply.usage?.total_thought_tokens ?? 0,
    },
  };
}

/** AI를 부르는 데 쓰는 시간의 한도(ms). 5초 안에서 DB 조회에 쓸 시간을 남긴다. */
export const AI_BUDGET_MS = 4000;

/**
 * 한도 안에서만 일을 시킨다. 다시 쓰게 하는 것까지 한 번에 감싸므로 한도가 늘어나지 않는다.
 * 상대가 중단 신호를 무시해도 한도가 되면 끝난다.
 */
export async function withinBudget<T>(budgetMs: number, work: (signal: AbortSignal) => Promise<T>): Promise<T> {
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => {
      reject(new AiError("timeout"));
      controller.abort();
    }, budgetMs);
  });
  try {
    return await Promise.race([work(controller.signal), timeout]);
  } catch (error) {
    // 정해 둔 까닭만 내보낸다. 모르는 오류의 글은 버린다.
    throw error instanceof AiError ? error : new AiError("bad_response");
  } finally {
    clearTimeout(timer);
  }
}
