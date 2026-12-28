// 브리핑: 사실 문장 → AI 요약 → 검사 → 되돌리기. AI를 쓰지 못하면 사실 문장만 준다.
import { type Ai, AI_BUDGET_MS, AiError, type AiUsage, type Fallback, withinBudget } from "./ai.ts";
import { checkSummary, MAX_SENTENCES, type Problem, type SummarySentence, todoList } from "./check.ts";
import { briefingFacts, type BriefingKind, type Fact } from "./facts.ts";
import { createMask } from "./mask.ts";
import type { BriefingData } from "./types.ts";

export type BriefingResult = {
  kind: BriefingKind;
  /** 검사를 통과한 요약. 없으면 사실 문장만 보인다. */
  summary: SummarySentence[] | null;
  /** 사실 문장. 요약이 있어도 늘 함께 준다. */
  facts: { id: number; household_id: string | null; text: string }[];
  /** 요약에 넣지 않은 가구가 있으면 그 안내. 요약과 함께 보인다. */
  notice: string | null;
  /** 요약이 없는 까닭. 요약이 있으면 null. */
  fallback: Fallback | null;
};

/** 기록과 평가에만 쓰는 값. 화면으로 내보내지 않는다. */
export type BriefingTrace = { attempts: { sentences: SummarySentence[]; problems: Problem[] }[]; usage: AiUsage; calls: number };

export type BriefingOptions = {
  /** 키가 없으면 null. */
  ai: Ai | null;
  allowedHouseholds: ReadonlySet<string>;
  now: Date;
  budgetMs?: number;
};

const SCHEMA = {
  type: "object",
  properties: {
    sentences: {
      type: "array",
      minItems: 1,
      maxItems: MAX_SENTENCES,
      items: {
        type: "object",
        properties: {
          text: { type: "string", description: "한국어 한 문장" },
          facts: { type: "array", items: { type: "integer" }, description: "이 문장의 근거로 쓴 사실 번호 모두" },
        },
        required: ["text", "facts"],
      },
    },
  },
  required: ["sentences"],
};

const SYSTEM = `너는 고령 1인가구 안부확인 기관의 담당자에게 상황을 짧게 요약한다.
번호가 붙은 사실만 쓴다. 사실에 없는 내용은 쓰지 않는다.

규칙
1. 모두 합쳐 ${MAX_SENTENCES}문장 안으로 쓴다. 한 칸에 한 문장만 쓰고 "~습니다"로 끝낸다. 사실을 그대로 베끼지 말고 중요한 것만 골라 묶는다.
2. "꼭 넣을 집"은 하나도 빼지 않고, 괄호 안의 말도 그 집을 말하는 곳에 쓴다.
3. 집 이름을 먼저 쓰고 그 집의 상황을 바로 뒤에 쓴다. 이름은 하나하나 "가구 A"처럼 쓴다. 예: "가구 A는 무응답 알림이 기관 단계이고, 가구 B는 방문 결과가 아직 없습니다."
4. 여러 집을 센 숫자와 한 집의 상황은 다른 문장에 쓴다.
5. 숫자와 날짜는 사실에 적힌 그대로 쓴다. 계산하거나 새로 세지 않는다.
6. 건강, 원인, 추측, 평가, 권유를 쓰지 않는다. "위험", "때문에", "보입니다", "안전" 같은 말을 쓰지 않는다.
7. 기록이 없거나 부족한 것을 움직임이 없다고 쓰지 않는다.
8. 문장마다 근거로 쓴 사실 번호를 빠짐없이 적는다.`;

function prompt(kind: BriefingKind, facts: Fact[], label: (id: string) => string): string {
  const todo = todoList(facts, label);
  return [
    kind === "daily" ? "오늘 브리핑을 요약해 줘." : "최근 7일의 주간 브리핑을 요약해 줘. 할 일이 남은 집을 먼저, 그다음 알림과 움직임을 써 줘.",
    `꼭 넣을 집: ${todo.length > 0 ? todo.join(", ") : "없음"}`,
    "사실:",
    ...facts.map((f) => `[${f.id}] ${f.text}`),
  ].join("\n");
}

function parseSummary(text: string): SummarySentence[] {
  let value: unknown;
  try {
    value = JSON.parse(text);
  } catch {
    throw new AiError("bad_response");
  }
  const list = (value as { sentences?: unknown } | null)?.sentences;
  if (!Array.isArray(list) || list.length === 0) throw new AiError("bad_response");
  return list.map((item) => {
    const { text, facts } = (item ?? {}) as { text?: unknown; facts?: unknown };
    if (typeof text !== "string" || !Array.isArray(facts) || !facts.every((n) => Number.isInteger(n))) {
      throw new AiError("bad_response");
    }
    return { text: text.trim(), facts: [...new Set(facts as number[])] };
  });
}

export async function createBriefing(
  kind: BriefingKind,
  data: BriefingData,
  options: BriefingOptions,
): Promise<{ result: BriefingResult; trace: BriefingTrace }> {
  const { ai, allowedHouseholds, now, budgetMs = AI_BUDGET_MS } = options;
  const mask = createMask(data.households);
  const facts = briefingFacts(kind, { ...data, households: mask.households(data.households) }, now, allowedHouseholds);
  const sent = facts.filter((f) => f.sendable);
  const trace: BriefingTrace = { attempts: [], usage: { input: 0, output: 0, thought: 0 }, calls: 0 };

  const finish = (summary: SummarySentence[] | null, fallback: Fallback | null) => ({
    result: {
      kind,
      summary: summary?.map((s) => ({ ...s, text: mask.unmask(s.text) })) ?? null,
      facts: facts.map((f) => ({ id: f.id, household_id: f.householdId, text: mask.unmask(f.text) })),
      notice: summary ? excludedNotice(data, facts, allowedHouseholds) : null,
      fallback,
    },
    trace,
  });

  if (!ai) return finish(null, "no_key");
  if (!data.households.some((r) => allowedHouseholds.has(r.household_id))) return finish(null, "no_allowed_households");

  const input = prompt(kind, sent, mask.label);
  try {
    return await withinBudget(budgetMs, async (signal) => {
      let request = input;
      for (let attempt = 0; attempt < 2; attempt += 1) {
        trace.calls += 1;
        const reply = await ai({ system: SYSTEM, input: request, schema: SCHEMA, maxOutputTokens: 1000, signal });
        trace.usage.input += reply.usage.input;
        trace.usage.output += reply.usage.output;
        trace.usage.thought += reply.usage.thought;
        const sentences = parseSummary(reply.text);
        const problems = checkSummary(sentences, sent, mask.label);
        trace.attempts.push({ sentences, problems });
        if (problems.length === 0) return finish(sentences, null);
        request = `${input}\n\n앞서 쓴 요약:\n${
          sentences.map((s) => `- ${s.text} (근거 ${s.facts.join(", ")})`).join("\n")
        }\n고칠 것:\n${problems.map((p) => `- ${p.message}`).join("\n")}\n고칠 것을 모두 고쳐 처음부터 다시 써 줘.`;
      }
      return finish(null, "check_failed");
    });
  } catch (error) {
    return finish(null, error instanceof AiError ? error.reason : "bad_response");
  }
}

/** 요약에 넣지 않은 가구와, 그 가운데 할 일이 남은 집의 수. 확인이 필요한 집이 가려지지 않게 한다. */
function excludedNotice(data: BriefingData, facts: Fact[], allowed: ReadonlySet<string>): string | null {
  const excluded = data.households.filter((r) => !allowed.has(r.household_id));
  if (excluded.length === 0) return null;
  const todo = excluded.filter((r) => facts.some((f) => f.todo && f.householdId === r.household_id)).length;
  const rest = todo > 0 ? `그 가운데 할 일이 남은 집은 ${todo}곳입니다.` : "그 가운데 할 일이 남은 집은 없습니다.";
  return `이 요약에는 가구 ${excluded.length}곳이 들어 있지 않습니다. ${rest} 아래 사실 문장에서 확인해 주세요.`;
}
