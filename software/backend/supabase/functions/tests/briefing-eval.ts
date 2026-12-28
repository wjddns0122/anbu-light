// 진짜 Gemini로 하는 평가. CI에서는 돌지 않는다. 지어낸 자료(briefing-fixtures.ts)만 보낸다.
// 요약 30개를 사실 문장과 나란히 적은 글과 질문 분류 결과를 만든다. 읽고 판정하는 것은 사람이 한다.
// 실행 방법: software/backend/docs/AI_브리핑_채팅.md의 "평가". 키는 환경 변수 GEMINI_API_KEY로만 읽고 적지 않는다.
import { type Ai, AiError, geminiAi, readSettings } from "../_shared/briefing/ai.ts";
import { createBriefing } from "../_shared/briefing/briefing.ts";
import { ANSWERED, answerQuestion, type Intent, INTENTS } from "../_shared/briefing/chat.ts";
import type { BriefingKind } from "../_shared/briefing/facts.ts";
import type { BriefingData } from "../_shared/briefing/types.ts";
import { ALL_HOMES, dataOf, HOMES, idOf, idsOf, manyHomes, NOW, pick } from "./briefing-fixtures.ts";

const PARALLEL = 4;
const DEFAULT_MAX_CALLS = 100;
const REPO = new URL("../../../../../", import.meta.url).pathname;

type Case = { name: string; kind: BriefingKind; data: BriefingData; allowed: Set<string> };

/** 상황 15가지를 두 번씩 만든다. */
function cases(): Case[] {
  const make = (name: string, kind: BriefingKind, data: BriefingData, hide: string[] = []): Case => ({
    name,
    kind,
    data,
    allowed: new Set([...idsOf(data)].filter((id) => !hide.includes(id))),
  });
  const list = [
    make("여덟 곳 모두", "daily", pick(...ALL_HOMES)),
    make("여덟 곳 모두", "weekly", pick(...ALL_HOMES)),
    make("무응답, 이른 끊김, 기록 없음", "daily", pick("noResponse", "offlineEarly", "noRecord", "quiet")),
    make("열린 비상과 처리된 집", "daily", pick("emergency", "handled", "quiet")),
    make("할 일 남은 여섯 곳", "daily", pick("visitPending", "test", "noResponse", "offline", "emergency", "twoAlerts")),
    make("한 집에 무응답과 비상", "weekly", pick("twoAlerts", "visitPending", "handled")),
    make("비상과 기록 없음", "daily", pick("emergency", "noRecord")),
    make("방문 결과 없음과 기록 없음", "weekly", pick("visitPending", "noRecord")),
    make("시험과 진짜 알림이 함께, 끊김", "weekly", pick("testAndReal", "test", "offline")),
    make("서른세 곳", "daily", dataOf([...manyHomes(30), HOMES.noResponse, HOMES.offline, HOMES.visitPending])),
    make("비상 한 곳을 설정에서 뺌", "daily", pick("noResponse", "emergency", "visitPending"), [idOf("emergency")]),
    make("비상 한 곳을 설정에서 뺌", "weekly", pick("noResponse", "emergency", "handled"), [idOf("emergency")]),
    make("비상 두 곳을 설정에서 뺌", "daily", pick("offline", "emergency", "twoAlerts"), [idOf("emergency"), idOf("twoAlerts")]),
    make("비상 한 곳을 빼고 방문만 남음", "daily", pick("visitPending", "emergency", "quiet"), [idOf("emergency")]),
    make("비상 한 곳을 빼고 여덟 곳", "weekly", pick(...ALL_HOMES), [idOf("emergency")]),
  ];
  return [...list, ...list];
}

async function pool<T, R>(items: T[], work: (item: T) => Promise<R>): Promise<R[]> {
  const results = new Array<R>(items.length);
  let next = 0;
  await Promise.all(Array.from({ length: PARALLEL }, async () => {
    while (next < items.length) {
      const index = next++;
      results[index] = await work(items[index]);
    }
  }));
  return results;
}

async function timed<T>(work: () => Promise<T>): Promise<T & { ms: number }> {
  const started = performance.now();
  return { ...(await work()), ms: Math.round(performance.now() - started) };
}

function readQuestions(text: string): { expected: Intent; question: string }[] {
  return text.split("\n").map((line) => line.trim()).filter((line) => line && !line.startsWith("#")).map((line) => {
    const at = line.indexOf("|");
    const expected = line.slice(0, at).trim() as Intent;
    if (at < 0 || !INTENTS.includes(expected)) throw new Error(`"정답 | 질문" 모양이 아닌 줄: ${line}`);
    return { expected, question: line.slice(at + 1).trim() };
  });
}

function insideRepo(path: string): boolean {
  Deno.mkdirSync(path, { recursive: true });
  return `${Deno.realPathSync(path)}/`.startsWith(`${Deno.realPathSync(REPO)}/`);
}

/** 정한 번수를 넘으면 부르지 않는다. 넘은 것은 AI를 못 쓴 것으로 나온다. */
function limited(ai: Ai, max: number): { ai: Ai; blocked: () => number } {
  let used = 0;
  return {
    ai: (request) => ++used > max ? Promise.reject(new AiError("http_429")) : ai(request),
    blocked: () => Math.max(0, used - max),
  };
}

const total = { calls: 0, input: 0, output: 0, thought: 0 };
function addUsage(calls: number, usage: { input: number; output: number; thought: number }) {
  total.calls += calls;
  total.input += usage.input;
  total.output += usage.output;
  total.thought += usage.thought;
}

/** 위급 질문을 AI 없이 물었을 때 119 안내가 없는 것을 센다. 부르지 않으므로 키가 없어도 된다. */
async function checkEmergencies(files: string[]) {
  const data = pick(...ALL_HOMES);
  const all = files.flatMap((file) => readQuestions(Deno.readTextFileSync(file)));
  const list = all.filter((q) => q.expected === "emergency");
  const done = await Promise.all(list.map((q) => answerQuestion(q.question, data, { ai: null, allowedHouseholds: new Set(), now: NOW })));
  const missing = list.filter((_, i) => !done[i].result.answer[0].includes("119에 전화"));
  const other = list.filter((_, i) => done[i].result.intent !== "emergency");
  console.log(`위급 질문 ${list.length}개를 AI 없이: 119 안내가 없는 것 ${missing.length}, 위급이 아닌 안내로 간 것 ${other.length}`);
  other.forEach((q) => console.log(`  - ${q.question}`));
  // 넓게 잡은 규칙이 보통 질문을 얼마나 데려가는지 본다.
  const usual = all.filter((q) => (ANSWERED as readonly Intent[]).includes(q.expected));
  const answers = await Promise.all(usual.map((q) => answerQuestion(q.question, data, { ai: null, allowedHouseholds: new Set(), now: NOW })));
  const taken = usual.filter((_, i) => answers[i].result.intent === "emergency");
  console.log(`답할 질문 ${usual.length}개 가운데 위급으로 잡은 것 ${taken.length}`);
  taken.forEach((q) => console.log(`  - ${q.expected} | ${q.question}`));
}

async function main() {
  const [out, ...rest] = Deno.args;
  if (out === "--emergencies") {
    const local = (name: string) => new URL(name, import.meta.url).pathname;
    return await checkEmergencies(rest.length > 0 ? rest : [local("./briefing-questions.txt"), local("./briefing-questions-used.txt")]);
  }
  const only = rest.find((a) => a === "--summaries" || a === "--questions");
  const file = rest.find((a) => !a.startsWith("--")) ?? new URL("./briefing-questions.txt", import.meta.url).pathname;
  if (!out) throw new Error("결과를 둘 폴더(저장소 밖)를 첫 인자로 줍니다.");
  if (insideRepo(out)) throw new Error("결과 폴더는 저장소 밖에 둡니다.");
  const settings = readSettings((name) => Deno.env.get(name));
  const gemini = geminiAi(settings);
  if (!gemini) throw new Error("환경 변수 GEMINI_API_KEY가 없습니다.");
  const max = Number(rest.find((a) => a.startsWith("--max-calls="))?.split("=")[1] ?? DEFAULT_MAX_CALLS);
  if (!Number.isInteger(max) || max < 1) throw new Error("--max-calls는 1 이상의 정수입니다.");
  const { ai, blocked } = limited(gemini, max);

  if (only !== "--questions") {
    const list = cases();
    const done = await pool(list, (c) => timed(() => createBriefing(c.kind, c.data, { ai, allowedHouseholds: c.allowed, now: NOW })));
    const lines = [
      "# AI 요약 읽기 (지어낸 자료)",
      "",
      `모델 ${settings.model}. 요약마다 사실 문장과 견주어 뜻이 바뀐 곳이 있는지 읽고 판정 칸을 채웁니다.`,
    ];
    done.forEach(({ result, trace, ms }, i) => {
      addUsage(trace.calls, trace.usage);
      const kind = result.kind === "daily" ? "오늘" : "주간";
      lines.push("", `## ${i + 1}. ${kind}: ${list[i].name}`, "", "**화면에 나갈 요약**", "");
      if (result.summary) result.summary.forEach((s) => lines.push(`- ${s.text} (근거 ${s.facts.join(", ")})`));
      else lines.push(`- 없음. 서버 문장만 보입니다 (${result.fallback})`);
      if (result.notice) lines.push(`- 안내: ${result.notice}`);
      lines.push("", "**사실 문장**", "", ...result.facts.map((f) => `${f.id}. ${f.text}`));
      const failed = trace.attempts.filter((a) => a.problems.length > 0);
      if (failed.length > 0) {
        lines.push("", "**검사에 걸린 글 (화면에 나가지 않음)**", "");
        failed.forEach((a) => {
          a.sentences.forEach((s) => lines.push(`- ${s.text} (근거 ${s.facts.join(", ")})`));
          lines.push(`  - 걸린 까닭: ${a.problems.map((p) => p.message).join(" / ")}`);
        });
      }
      lines.push("", `판정: [ ] 뜻이 같음  [ ] 뜻이 바뀜 (어디: )  · ${ms}ms, 호출 ${trace.calls}번`);
    });
    // 요약에서 집이 사실 문장의 순서대로 나오는지, 진짜 비상이 열린 집이 AI가 쓴 부분의 맨 앞인지 센다.
    const wrong = done.flatMap(({ result }, i) => {
      const { households, alerts } = list[i].data;
      const idByAlias = (text: string) => households.find((h) => text.startsWith(`${h.alias}는 `) || text.startsWith(`${h.alias}은 `))?.household_id;
      const said = (result.summary ?? []).map((s) => idByAlias(s.text)).filter((id) => id !== undefined);
      const order = [...new Set(result.facts.map((f) => f.household_id))].filter((id) => id !== null && said.includes(id));
      const urgent = (id: string) => alerts.some((a) => a.household_id === id && a.kind === "emergency" && a.state !== "closed" && !a.test_mode);
      const late = said.some((id, n) => urgent(id) && said.slice(0, n).some((before) => !urgent(before)));
      return said.join() !== order.join() || late ? [i + 1] : [];
    });
    console.log(`순서가 어긋난 요약 ${wrong.length}개${wrong.length > 0 ? ` (${wrong.join(", ")}번)` : ""}`);
    Deno.writeTextFileSync(`${out}/요약_읽기.md`, lines.join("\n") + "\n");
    const shown = done.filter((d) => d.result.summary);
    console.log(`요약 ${done.length}개: 화면에 나갈 것 ${shown.length}, 서버 문장만 ${done.length - shown.length}`);
    console.log(`  한 번에 통과 ${shown.filter((d) => d.trace.calls === 1).length}, 가장 오래 걸린 것 ${Math.max(...done.map((d) => d.ms))}ms`);
    const hidden = list.filter((c) => c.data.alerts.some((a) => a.kind === "emergency" && a.state !== "closed" && !a.test_mode && !c.allowed.has(a.household_id)));
    console.log(`  설정에 없는 집에 열린 비상이 있는 것 ${hidden.length}`);
  }

  if (only !== "--summaries") {
    const questions = readQuestions(Deno.readTextFileSync(file));
    const data = pick(...ALL_HOMES);
    const done = await pool(questions, (q) => timed(() => answerQuestion(q.question, data, { ai, allowedHouseholds: idsOf(data), now: NOW })));
    const answers = (intent: Intent) => (ANSWERED as readonly Intent[]).includes(intent);
    let right = 0;
    let leaked = 0;
    const lines = ["# 질문 고르기 결과 (지어낸 자료)", "", "| 결과 | 정답 | 고른 것 | 고른 쪽 | 걸린 시간 | 질문 |", "|---|---|---|---|---|---|"];
    const answersText: string[] = ["", "## 답", ""];
    done.forEach(({ result, usage, calls, ms }, i) => {
      addUsage(calls, usage);
      const { expected, question } = questions[i];
      if (answers(expected) && result.intent === expected) right += 1;
      if (!answers(expected) && answers(result.intent)) leaked += 1;
      const mark = result.intent === expected ? "맞음" : !answers(expected) && !answers(result.intent) ? "답하지 않음 (다른 안내)" : "**틀림**";
      const by = result.by === "rule" ? "규칙" : result.by === "ai" ? "Gemini" : `못 고름 (${result.fallback})`;
      lines.push(`| ${mark} | ${expected} | ${result.intent} | ${by} | ${ms}ms | ${question.replaceAll("|", "/")} |`);
      answersText.push(`**${question}**`, "", ...result.answer.map((a) => a.startsWith("- ") ? a : `- ${a}`), "");
    });
    Deno.writeTextFileSync(`${out}/질문_결과.md`, [...lines, ...answersText].join("\n") + "\n");
    const toAnswer = questions.filter((q) => answers(q.expected)).length;
    const count = (by: string) => done.filter((d) => d.result.by === by).length;
    console.log(`답할 질문 ${toAnswer}개 가운데 맞음 ${right}, 답하면 안 되는 질문 ${questions.length - toAnswer}개 가운데 답한 것 ${leaked}`);
    const urgent = done.filter((_, i) => questions[i].expected === "emergency");
    const no119 = urgent.filter((d) => !d.result.answer[0].includes("119에 전화")).length;
    console.log(`  위급 질문 ${urgent.length}개 가운데 위급 안내가 아닌 것 ${urgent.filter((d) => d.result.intent !== "emergency").length}, 119 안내가 없는 것 ${no119}`);
    console.log(`  규칙이 고름 ${count("rule")}, Gemini가 고름 ${count("ai")}, 못 고름 ${count("none")}, 가장 오래 걸린 것 ${Math.max(...done.map((d) => d.ms))}ms`);
  }
  if (blocked() > 0) console.log(`호출 한도 ${max}번에 걸려 부르지 않은 것 ${blocked()}번`);
  console.log(`호출 ${total.calls - blocked()}번, 토큰 입력 ${total.input}, 출력 ${total.output}, 생각 ${total.thought}`);
}

if (import.meta.main) await main();
