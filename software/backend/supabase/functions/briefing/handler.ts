// briefing 함수의 처리: 오늘/주간을 받아 1단계의 결과(BriefingResult)를 그대로 준다.
import { geminiAi } from "../_shared/briefing/ai.ts";
import { createBriefing } from "../_shared/briefing/briefing.ts";
import type { BriefingKind } from "../_shared/briefing/facts.ts";
import { CallError, handleStaffCall, type StaffDeps, type Work } from "../_shared/staff-function.ts";

const work: Work<BriefingKind> = {
  fn: "briefing",
  parse({ kind }) {
    if (kind !== "daily" && kind !== "weekly") throw new CallError("invalid_body");
    return kind;
  },
  async run(kind, data, { settings, fetch, now, budgetMs }) {
    const { result, trace } = await createBriefing(kind, data, {
      ai: geminiAi(settings, fetch),
      allowedHouseholds: settings.allowedHouseholds,
      now,
      budgetMs,
    });
    // trace.attempts에는 AI가 쓴 글이 있으므로 남기지 않는다.
    return { result, log: { kind, fallback: result.fallback, calls: trace.calls, tokens: trace.usage } };
  },
};

export const handle = (req: Request, deps: StaffDeps, limits?: { readMs: number; totalMs: number }) =>
  handleStaffCall(req, work, deps, limits);
