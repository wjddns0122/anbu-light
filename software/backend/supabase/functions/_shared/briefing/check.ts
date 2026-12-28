// 요약 검사. AI는 할 일이 남은 집의 사실만 받아 잇고 줄인다. 여러 집을 센 말은 서버가 쓰므로 AI가 쓰면 모두 틀린 것이다.
// 규칙과 한계는 software/backend/docs/AI_브리핑_채팅.md
import type { Fact, Tag } from "./facts.ts";

export type SummarySentence = { text: string; facts: number[] };

export type ProblemCode =
  | "shape"
  | "evidence"
  | "household"
  | "whole_group"
  | "number"
  | "missing_household"
  | "missing_word"
  | "banned_word"
  | "meaning";

export type Problem = { code: ProblemCode; message: string };

export const MAX_SENTENCES = 3;
const MAX_LENGTH = 400;

// ---------- 낱말 ----------

// 건강, 원인, 추측, 평가를 말하는 낱말. 사실 문장에는 하나도 나오지 않는다 (시험이 확인한다).
const BANNED =
  /건강|질병|질환|치매|우울|낙상|쓰러|넘어|사망|돌아가|위독|위급|응급|위험|아프|통증|증상|악화|의심|추정|추측|예상|예정|가능성|우려|걱정|염려|안심|안전|양호|괜찮|이상\s?징후|이상이|심각|보입니다|보인다|보이며|보이는|보여|것\s?같|듯|아마|모릅니다|때문|탓|원인|인해|덕분|따라서|그래서|수면|식사|거동|생활|불편|고독|외로|절반|대부분|\d\s?배|두\s?배/;

// 여러 집을 묶거나 세는 말.
const WHOLE_GROUP = /모두|모든|전부|전체|나머지|그\s?외|그\s?밖|다른\s?(?:집|가구|곳)|각각|둘\s?다|일부|이\s?가운데|\d+\s?(?:곳|집|가구|군데)|(?:한|두|세|네|다섯|여섯|일곱|여덟|아홉|열)\s?(?:곳|집|가구|군데)/;

type Rule = { pattern: RegExp; needs: Tag[] };
const rule = (pattern: RegExp, needs: Tag[]): Rule => ({ pattern, needs });

// 위에서부터 본다. 걸린 글은 지우고 다음 규칙을 보므로, 부정하는 말을 먼저 둔다.
// needs 가운데 하나가 근거에 있어야 한다. 비어 있으면 보낸 사실이 말하지 않는 내용이라 늘 틀린 것이다.
const RULES: Rule[] = [
  // 방문
  rule(/(?:방문\s?)?결과[가는은를도의]?\s*(?:아직\s*|입력[이을]?\s*|등록[이을]?\s*|확인[이을]?\s*)*(?:없|미입력|미등록|(?:되지|하지|나오지)\s?않)/g, ["visit_pending"]),
  rule(/방문\s?결과/g, ["visit_done"]),
  rule(/방문[을이은도]?\s*(?:아직\s*)?(?:요청[을이은도]?\s*)?(?:하지|되지|안|못|없)/g, []),
  rule(/방문[을이은도]?\s*(?:완료|마쳤|마친|마무리|했|하였|끝|다녀|이뤄|진행|실시)/g, ["visit_done"]),
  rule(/방문/g, ["visit_requested"]),
  // 확인
  rule(/본인\s?확인/g, ["checking"]),
  rule(/확인[이을]?\s*(?:꼭\s*)?필요|확인해야|확인할/g, ["agency", "visit_pending"]),
  rule(/확인(?:하지|되지|이\s?되지|한\s?사람[이은]?)\s*(?:아직\s*)?(?:않|못|없)|미확인|확인\s?전/g, ["unacked"]),
  rule(/담당자[가는의]?\s*확인/g, ["staff_ack"]),
  rule(/보호자[가는의도]?[^,.]{0,20}확인/g, ["guardian_ack"]),
  rule(/알\s?수\s?없는\s?사람[이은]?\s*확인/g, ["unknown_ack"]),
  rule(/확인/g, ["guardian_ack", "staff_ack", "unknown_ack"]),
  // 종료 사유. 알림이 그렇게 끝났다는 말로만 쓸 수 있다. "지금 외출 중", "병원에 있고"는 지금 상태로 읽힌다.
  ...([
    ["외출", "closed_outing"], ["병원", "closed_hospital"], ["119\\s?이송", "closed_ems"], ["오작동", "closed_false_alarm"], ["기기\\s?문제", "closed_device_issue"], ["정상", "closed_normal"],
  ] as const).map(([word, tag]) => rule(new RegExp(`${word}\\s?(?:사유)?(?:으로|로)\\s*(?:알림[이은]?\\s*)?(?:자동\\s*)?(?:종료|닫[혔히힌])`, "g"), [tag])),
  rule(/외출|병원|119|이송|오작동|오탐|잘못\s?눌|기기\s?(?:문제|고장)|고장/g, []),
  // 종료
  rule(/종료[는가도]?\s*되지\s*(?:않|못)|미종료|종료\s?전|열려\s?있|열린|진행\s?중/g, ["unclosed"]),
  rule(/온도[가는]?\s*(?:다시\s*)?정상/g, ["temp_back"]),
  rule(/정상/g, ["normal"]),
  rule(/종료|닫[혔히힌]/g, ["closed"]),
  rule(/해결|처리|조치|완료/g, []),
  // 연결과 기록
  rule(/다시\s?연결되었[다으]가?나?\s*(?:또\s*|다시\s*|현재\s*)*끊/g, ["lost_again"]),
  rule(/다시\s?연결|재연결|연결[이은]?\s*(?:복구|회복|되어|돼|된|됨)/g, ["reconnected"]),
  rule(/끊겨\s?있|끊긴\s?상태|끊어져\s?있/g, ["disconnected"]),
  rule(/끊[겨긴김겼어]|두절|오프라인/g, ["offline", "disconnected"]),
  rule(/기록[을은이도]?\s*(?:전혀\s*|아직\s*|한\s?번도\s*)*(?:없|보내지\s?않)/g, ["no_record"]),
  rule(/기기[가는]?\s*없|(?:놓인|등록된)\s?기기[가는]?\s*없/g, ["no_device"]),
  rule(/센서/g, ["sensor"]),
  rule(/갱신/g, ["delayed"]),
  rule(/움직|활동/g, []),
  // 알림
  rule(/알림[이은도]?\s*(?:전혀\s*)?(?:없|발생하지|생기지)/g, []),
  rule(/기관\s?단계/g, ["agency"]),
  rule(/보호자\s?단계/g, ["guardian_stage"]),
  rule(/시험/g, ["test"]),
  rule(/늦게[^,.]{0,10}(?:눌러|대답|응답)[^,.]{0,4}대?답?/g, ["late_answer"]),
  rule(/무응답|응답[이은]?\s*없/g, ["no_response"]),
  rule(/대답|응답/g, ["late_answer"]),
  rule(/(?:다시|또|재차)\s*눌/g, ["repeated"]),
  rule(/비상/g, ["emergency"]),
  rule(/온도[가는]?\s*높|고온/g, ["temp_high"]),
  rule(/온도[가는]?\s*낮|저온/g, ["temp_low"]),
  rule(/온도/g, ["temp_high", "temp_low"]),
];
// 규칙이 걷어 간 뒤에도 남은 부정과 되돌림. 맞는 낱말 뒤에 붙어 뜻을 뒤집는다 ("비상은 없었습니다", "기관 단계에서 해제").
const REVERSAL = /않|없|아[니닌닙님]|못|해제|취소|철회|해소|벗어|풀렸|풀린|내려|제외|(?<![가-힣])안\s/;

// ---------- 숫자 ----------

const NATIVE: Record<string, number> = { 한: 1, 두: 2, 세: 3, 네: 4, 다섯: 5, 여섯: 6, 일곱: 7, 여덟: 8, 아홉: 9, 열: 10 };
const UNIT: Record<string, string> = { 퍼센트: "%", 차례: "번", "℃": "도", 개: "건" };
const NUMBER = /(\d+(?:\.\d+)?)\s*(시간|퍼센트|차례|[월일시분초건회번명개도주%℃])?/g;
const NATIVE_NUMBER = /(?<![가-힣])(한|두|세|네|다섯|여섯|일곱|여덟|아홉|열)\s?(건|번(?!도)|차례|명|개|시간)/g;
// 서버가 값을 읽지 못하는 숫자와 때. 맞는지 견줄 수 없으므로 쓰지 못하게 한다.
const UNREAD =
  /(?<![가-힣])(?:열(?:한|두|세|네|다섯|여섯|일곱|여덟|아홉)|스무|스물|서른|마흔|쉰|수십|여러|몇)|(?<![가-힣])(?:[일이삼사오육칠팔구]?십[일이삼사오육칠팔구]?|[삼사오육칠팔구])\s?(?:건|번|명|회|도|시간|일|시|분|퍼센트)|하루|이틀|사흘|나흘|닷새|엿새|이레|열흘|보름|(?:첫|둘|셋|넷)째|그저께|그제|어제|오늘|내일|오전|오후|새벽|아침|저녁|(?<![가-힣])밤|정오|자정|\d\s?시\s?반|시간\s?반/;

type Num = { value: number; unit: string };
function numbers(text: string): Num[] {
  const plain = text.replace(/119/g, " ");
  const unit = (u: string | undefined) => UNIT[u ?? ""] ?? u ?? "";
  return [
    ...[...plain.matchAll(NUMBER)].map((m) => ({ value: Number(m[1]), unit: unit(m[2]) })),
    ...[...plain.matchAll(NATIVE_NUMBER)].map((m) => ({ value: NATIVE[m[1]], unit: unit(m[2]) })),
  ];
}

// ---------- 문장을 가구별 토막으로 ----------

const LABEL = /가구\s?([A-Z]+)(?![A-Za-z])/g;
// "가구 A와 가구 B는", "가구 A, 가구 B는"처럼 이름만 이어진 것은 한 묶음이다.
const JOINER = /^(?:와|과|,|·|및|그리고|또|\s)*$/;
// 이름 뒤에는 그 집을 풀이하는 말이 온다. "확인이 필요한 집은 가구 A입니다", "가구 A만"은 다른 집까지 말하는 것이라 막는다.
const AFTER_LABEL = /^(?:은|는|이|가|도|의|에서|에서는|에는|에)?[\s,:]/;
const LEAD = /^(?:그리고|또|또한|한편|현재|지금|\s|,)*$/;

type Group = { labels: string[]; text: string };

function splitGroups(text: string): { lead: string; groups: Group[] } {
  const groups: { labels: string[]; from: number; to: number }[] = [];
  for (const m of text.matchAll(LABEL)) {
    const last = groups.at(-1);
    const to = m.index + m[0].length;
    if (last && JOINER.test(text.slice(last.to, m.index))) {
      last.labels.push(`가구 ${m[1]}`);
      last.to = to;
    } else groups.push({ labels: [`가구 ${m[1]}`], from: m.index, to });
  }
  return {
    lead: text.slice(0, groups[0]?.from ?? text.length),
    groups: groups.map((g, i) => ({ labels: g.labels, text: text.slice(g.to, groups[i + 1]?.from ?? text.length) })),
  };
}

const splitSentences = (text: string) => text.split(/(?<=[.!?])\s+/).map((s) => s.trim()).filter(Boolean);

// ---------- 검사 ----------

// 뜻이 다르다고만 하면 AI가 맞는 말을 거꾸로 고친다 (12.28 평가에서 한 번). 그래서 사실대로 쓰거나 빼라고 적는다.
const explain = (what: string) => `${what}: 그 집의 사실로는 말할 수 없습니다. 거꾸로 고치지 말고, 사실대로 쓰거나 뺍니다.`;

/**
 * 틀린 곳을 모두 찾는다. 빈 배열이면 통과다.
 * facts는 AI로 보낸 문장(모두 한 집의 문장)이고, labelOf는 가구 ID를 가린 이름("가구 A")으로 바꾼다.
 */
export function checkSummary(sentences: SummarySentence[], facts: Fact[], labelOf: (id: string) => string): Problem[] {
  const problems: Problem[] = [];
  const add = (code: ProblemCode, message: string) => {
    if (!problems.some((p) => p.message === message)) problems.push({ code, message });
  };
  // 너무 긴 글에는 다른 규칙을 돌리지 않는다. 정규식은 중간에 멈출 수 없어 시간 한도를 넘길 수 있다.
  if (sentences.length > MAX_SENTENCES) add("shape", `모두 합쳐 ${MAX_SENTENCES}문장을 넘었습니다.`);
  if (sentences.some((s) => s.text.length > MAX_LENGTH)) add("shape", `한 문장은 ${MAX_LENGTH}자 안으로 씁니다.`);
  if (problems.length > 0) return problems;
  const count = sentences.reduce((n, s) => n + splitSentences(s.text).length, 0);
  if (count === 0) add("shape", "요약이 비어 있습니다.");
  if (count > MAX_SENTENCES) add("shape", `모두 합쳐 ${MAX_SENTENCES}문장을 넘었습니다.`);

  const byId = new Map(facts.map((f) => [f.id, f]));
  const nameOf = (fact: Fact) => labelOf(fact.householdId ?? "");
  /** 가구마다 그 가구를 말한 글을 모은다. */
  const said = new Map<string, string>();

  for (const sentence of sentences) {
    const cited = sentence.facts.map((id) => byId.get(id));
    if (cited.length === 0 || cited.includes(undefined)) {
      add("evidence", "문장마다 근거로 쓴 사실 번호를 적고, 있는 번호만 씁니다.");
    }
    const evidence = cited.filter((f): f is Fact => f !== undefined);

    const banned = BANNED.exec(sentence.text);
    if (banned) add("banned_word", `"${banned[0]}"라는 말을 쓰지 않습니다. 건강, 원인, 추측, 평가는 쓰지 않습니다.`);
    const whole = WHOLE_GROUP.exec(sentence.text);
    if (whole) add("whole_group", `"${whole[0]}"라는 말을 쓰지 않습니다. 여러 집을 묶거나 세지 않고 집마다 씁니다.`);
    const unread = UNREAD.exec(sentence.text);
    if (unread) add("number", `"${unread[0]}"라는 말을 쓰지 않습니다. 날짜, 시각, 숫자는 사실에 적힌 그대로 씁니다.`);
    if (/(?<![A-Za-z])[A-Za-z]+/.test(sentence.text.replace(LABEL, " "))) {
      add("household", '집 이름은 하나하나 "가구 A"처럼 씁니다.');
    }

    for (const text of splitSentences(sentence.text)) {
      const { lead, groups } = splitGroups(text);
      if (groups.length === 0 || !LEAD.test(lead)) add("whole_group", "문장은 집 이름으로 시작하고, 그 집의 상황만 씁니다.");
      for (const group of groups) {
        if (!AFTER_LABEL.test(group.text)) add("whole_group", `${group.labels.at(-1)} 뒤에는 "은"이나 "는"을 붙이고 그 집의 상황을 씁니다.`);
        for (const label of group.labels) {
          const list = evidence.filter((f) => nameOf(f) === label);
          if (list.length === 0) add("household", `${label}: 근거로 적은 사실에 없는 집입니다.`);
          else checkText(group.text, list);
          said.set(label, `${said.get(label) ?? ""} ${group.text}`);
        }
      }
    }
  }

  /** 한 집을 말한 글을 그 집의 사실과 견준다. */
  function checkText(text: string, list: Fact[]) {
    const tags = new Set(list.flatMap((f) => f.tags));
    let rest = text;
    for (const r of RULES) {
      rest = rest.replace(r.pattern, (match) => {
        if (!r.needs.some((t) => tags.has(t))) add("meaning", explain(match.trim()));
        return " ";
      });
    }
    // 비상이 시험뿐인 집에서 "비상"을 시험이라는 말 없이 쓰면 진짜 비상으로 읽힌다.
    const emergencies = list.filter((f) => f.tags.includes("emergency"));
    if (emergencies.length > 0 && emergencies.every((f) => f.tags.includes("test")) && /(?<!시험\s?)비상(?!\s?시험)/.test(text)) {
      add("meaning", '이 비상은 시험입니다. "시험 비상 알림"이라고 씁니다.');
    }
    const reversal = REVERSAL.exec(rest);
    if (reversal) add("meaning", explain(`"${reversal[0].trim()}"이 들어간 말`));
    const known = list.flatMap((f) => numbers(f.text));
    for (const n of numbers(text)) {
      if (!known.some((k) => n.value === k.value && (n.unit === "" || n.unit === k.unit))) add("number", explain(`숫자 ${n.value}${n.unit}`));
    }
  }

  // 할 일이 남은 집은 모두 들어가고, 꼭 넣을 말이 그 집을 말하는 곳에 있어야 한다.
  for (const [label, list] of groupTodo(facts, nameOf)) {
    const text = said.get(label);
    if (text === undefined) add("missing_household", `${label}: 할 일이 남은 집인데 빠졌습니다.`);
    else {
      for (const word of requiredWords(list)) {
        if (!word.pattern.test(text)) add("missing_word", `${label}: "${word.text}"라고 적습니다.`);
      }
    }
  }
  return problems;
}

/** 할 일이 남은 집을 말할 때 꼭 넣을 말. */
export function requiredWords(facts: Fact[]): { text: string; pattern: RegExp }[] {
  const todo = facts.filter((f) => f.todo);
  const tests = todo.filter((f) => f.tags.includes("test"));
  const real = todo.filter((f) => !f.tags.includes("test"));
  const some = (list: Fact[], ...tags: Tag[]) => list.some((f) => tags.every((t) => f.tags.includes(t)));
  // 무슨 알림인지 빠지면 급한 정도를 알 수 없고, 시험 알림이 함께 있는 집은 시험뿐인 집으로 읽힌다.
  const kinds = ([
    ["no_response", "무응답", /무응답|응답[이은]?\s*없/],
    ["offline", "연결 끊김", /끊/],
    ["temp_high", "온도 높음", /온도|고온/],
    ["temp_low", "온도 낮음", /온도|저온/],
  ] as const).filter(([tag]) => some(real, tag, "agency")).map(([, text, pattern]) => ({ text, pattern }));
  return [
    ...(some(real, "emergency", "unclosed") ? [{ text: "비상", pattern: /(?<!시험\s?)비상/ }] : []),
    ...kinds,
    ...(tests.length > 0 ? [{ text: "시험 알림", pattern: /시험/ }] : []),
    ...(some(todo, "agency") ? [{ text: "기관 단계", pattern: /기관\s?단계/ }] : []),
    ...(some(todo, "unclosed", "unacked") ? [{ text: "아직 아무도 확인하지 않음", pattern: /아무도|확인한\s?사람/ }] : []),
    ...(some(todo, "visit_pending") ? [{ text: "방문 결과는 아직 없음", pattern: /결과/ }] : []),
  ];
}

function groupTodo(facts: Fact[], nameOf: (f: Fact) => string): Map<string, Fact[]> {
  const result = new Map<string, Fact[]>();
  for (const fact of facts) {
    if (fact.todo) result.set(nameOf(fact), [...(result.get(nameOf(fact)) ?? []), fact]);
  }
  return result;
}

/** 할 일이 남은 집과 꼭 넣을 말. 요약을 시킬 때와, 요약에 넣지 않은 집을 알릴 때 쓴다. */
export const todoList = (facts: Fact[], labelOf: (id: string) => string): string[] =>
  [...groupTodo(facts, (f) => labelOf(f.householdId ?? ""))]
    .map(([label, list]) => `${label} (${requiredWords(list).map((w) => w.text).join(", ")})`);

export const bannedWord = (text: string) => BANNED.exec(text)?.[0] ?? null;
