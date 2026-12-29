// 브리핑: 서버가 센 문장 + (할 일이 남은 집의 사실 → AI 요약 → 검사 → 되돌리기). AI를 쓰지 못하면 사실 문장만 준다.
import { type Ai, AI_BUDGET_MS, AiError, type AiUsage, type Fallback, withinBudget } from "./ai.ts";
import { checkSummary, inFactOrder, type Problem, type SummarySentence, todoList } from "./check.ts";
import { briefingFacts, type BriefingKind, type Fact } from "./facts.ts";
import { createMask, type Mask } from "./mask.ts";
import type { BriefingData } from "./types.ts";

export type BriefingResult = {
  kind: BriefingKind;
  /** 요약. 앞은 모든 가구를 센 서버 문장이고, 뒤는 검사를 통과한 AI 문장이다. 없으면 사실 문장만 보인다. */
  summary: SummarySentence[] | null;
  /** 사실 문장. 요약이 있어도 늘 함께 준다. */
  facts: { id: number; household_id: string | null; text: string }[];
  /** 할 일이 남았는데 AI 요약에 넣지 않은 집이 있으면 그 안내. 요약과 함께 보인다. */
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

const schema = (homes: number) => ({
  type: "object",
  properties: {
    sentences: {
      type: "array",
      minItems: homes,
      maxItems: homes,
      items: {
        type: "object",
        properties: {
          text: { type: "string", description: "집 이름으로 시작하는 한국어 한 문장" },
          facts: { type: "array", items: { type: "integer" }, description: "이 문장의 근거로 쓴 사실 번호 모두" },
        },
        required: ["text", "facts"],
      },
    },
  },
  required: ["sentences"],
});

const SYSTEM = `너는 고령 1인가구 안부확인 기관의 담당자에게 할 일이 남은 집의 상황을 짧게 이어 쓴다.
번호가 붙은 사실만 쓴다. 사실에 없는 내용은 쓰지 않는다.

규칙
1. "꼭 넣을 집"마다 한 문장씩, 적힌 순서대로 쓴다. 한 칸에 한 집만 쓰고 "~습니다"로 끝낸다. 사실을 그대로 베끼지 말고 중요한 것만 골라 줄인다.
2. 집을 하나도 빼지 않고, 괄호 안의 말도 그 집의 문장에 쓴다. 누가 확인했다는 사실이 있으면 그것도 쓴다.
3. 문장은 집 이름으로 시작하고, 이름 바로 뒤에 "은"이나 "는"을 붙인다. 예: "가구 A는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다." 다음 칸: "가구 B는 방문을 요청했고 방문 결과는 아직 없습니다."
4. 집을 세거나 묶지 않는다. "모두", "나머지", "두 곳", "확인이 필요한 집은" 같은 말을 쓰지 않는다. 센 숫자는 다른 곳에 이미 적혀 있다.
5. 날짜, 시각, 숫자는 사실에 적힌 그대로 쓴다. "오늘", "어제", "오후"로 바꾸거나 계산하지 않는다.
6. 건강, 원인, 추측, 평가, 권유를 쓰지 않는다. "위험", "때문에", "보입니다", "안전" 같은 말을 쓰지 않는다.
7. "아직 아무도 확인하지 않았습니다"는 줄이지 않고 집마다 쓴다. 외출, 병원, 정상은 "외출로 종료되었고"처럼 알림이 끝난 까닭으로만 쓴다.
8. 문장마다 근거로 쓴 사실 번호를 빠짐없이 적는다.`;

const prompt = (facts: Fact[], label: (id: string) => string) =>
  [
    "할 일이 남은 집의 상황을 요약해 줘.",
    `꼭 넣을 집: ${todoList(facts, label).join(", ")}`,
    "사실:",
    ...facts.map((f) => `[${f.id}] ${f.text}`),
  ].join("\n");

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
  const headlines = facts.filter((f) => f.headline).map((f) => ({ text: f.text, facts: [f.id] }));
  const trace: BriefingTrace = { attempts: [], usage: { input: 0, output: 0, thought: 0 }, calls: 0 };

  const finish = (summary: SummarySentence[] | null, fallback: Fallback | null) => ({
    result: {
      kind,
      summary: summary?.map((s) => ({ ...s, text: mask.unmask(s.text) })) ?? null,
      facts: facts.map((f) => ({ id: f.id, household_id: f.householdId, text: mask.unmask(f.text) })),
      notice: summary ? leftOutNotice(facts, mask) : null,
      fallback,
    },
    trace,
  });

  if (!ai) return finish(null, "no_key");
  if (!data.households.some((r) => allowedHouseholds.has(r.household_id))) return finish(null, "no_allowed_households");

  if (sent.length === 0) return finish(headlines, null); // 이을 것이 없으면 AI를 부르지 않는다

  const homes = new Set(sent.map((f) => f.householdId)).size;
  const input = prompt(sent, mask.label);
  try {
    return await withinBudget(budgetMs, async (signal) => {
      let request = input;
      for (let attempt = 0; attempt < 2; attempt += 1) {
        trace.calls += 1;
        const reply = await ai({ system: SYSTEM, input: request, schema: schema(homes), maxOutputTokens: 1000, signal });
        trace.usage.input += reply.usage.input;
        trace.usage.output += reply.usage.output;
        trace.usage.thought += reply.usage.thought;
        const sentences = parseSummary(reply.text);
        const problems = checkSummary(sentences, sent, mask.label);
        trace.attempts.push({ sentences, problems });
        if (problems.length === 0) return finish([...headlines, ...inFactOrder(sentences, sent, mask.label)], null);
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

/** 할 일이 남았는데 AI 요약에 넣지 않은 집 (설정에 없거나 다섯 곳을 넘음). 요약만 읽어도 어느 집인지 알 수 있게 서버가 적는다. */
function leftOutNotice(facts: Fact[], mask: Mask): string | null {
  const list = todoList(facts.filter((f) => f.householdId !== null && !f.sendable), mask.label);
  return list.length > 0 ? mask.unmask(`위 요약에 상황을 적지 않은 집: ${list.join(", ")}. 아래 사실 문장에서 확인해 주세요.`) : null;
}
