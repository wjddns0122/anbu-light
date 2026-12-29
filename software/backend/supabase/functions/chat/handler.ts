// chat 함수의 처리: 질문 하나를 받아 1단계의 결과(ChatResult)를 그대로 준다. 앞 대화는 받지 않는다.
import { geminiAi } from "../_shared/briefing/ai.ts";
import { answerQuestion, MAX_QUESTION_LENGTH } from "../_shared/briefing/chat.ts";
import { CallError, handleStaffCall, type StaffDeps, type Work } from "../_shared/staff-function.ts";

const work: Work<string> = {
  fn: "chat",
  parse({ question }) {
    if (typeof question !== "string" || !question.trim()) throw new CallError("invalid_body");
    if (question.trim().length > MAX_QUESTION_LENGTH) throw new CallError("question_too_long");
    return question.trim();
  },
  async run(question, data, { settings, fetch, now, budgetMs }) {
    // 질문 글에는 이름을 대지 않은 실제 어르신의 이야기가 있을 수 있다. 그래서 호출자에게 보이는 집이
    // 모두 설정에 있을 때만 질문을 Gemini로 보낸다. 하나라도 없으면 AI를 아예 넘기지 않는다.
    const allAllowed = data.households.every((row) => settings.allowedHouseholds.has(row.household_id));
    const { result, usage, calls } = await answerQuestion(question, data, {
      ai: allAllowed ? geminiAi(settings, fetch) : null,
      allowedHouseholds: settings.allowedHouseholds,
      now,
      budgetMs,
    });
    // 키가 있는데도 넘기지 않은 것이면 까닭을 바로 적는다.
    if (result.fallback === "no_key" && settings.apiKey) {
      result.fallback = settings.allowedHouseholds.size === 0 ? "no_allowed_households" : "household_not_allowed";
    }
    return { result, log: { intent: result.intent, by: result.by, fallback: result.fallback, calls, tokens: usage } };
  },
};

export const handle = (req: Request, deps: StaffDeps, limits?: { readMs: number; totalMs: number }) =>
  handleStaffCall(req, work, deps, limits);
