// 요약 검사. AI가 쓴 문장을 근거로 든 사실 문장과 견준다. 규칙과 한계는 software/backend/docs/AI_브리핑_채팅.md
import type { Fact, Tag } from "./facts.ts";

export type SummarySentence = { text: string; facts: number[] };

export type ProblemCode =
  | "shape"
  | "evidence"
  | "household"
  | "number"
  | "missing_household"
  | "missing_stage"
  | "missing_visit"
  | "missing_test"
  | "banned_word"
  | "meaning";

export type Problem = { code: ProblemCode; message: string };

export const MAX_SENTENCES = 3;
const MAX_LENGTH = 600;

// ---------- 낱말 ----------

// 건강, 원인, 추측, 평가를 말하는 낱말. 사실 문장에는 하나도 나오지 않는다 (시험이 확인한다).
const BANNED =
  /건강|질병|질환|치매|우울|낙상|쓰러|넘어|사망|돌아가|위독|위급|응급|위험|아프|통증|증상|악화|의심|추정|추측|예상|예정|가능성|우려|걱정|염려|안심|안전|양호|괜찮|이상\s?징후|이상이|심각|보입니다|보인다|보이며|보이는|보여|것\s?같|듯|아마|모릅니다|때문|탓|원인|인해|덕분|따라서|그래서|수면|식사|거동|생활|불편|고독|외로|절반|대부분|\d\s?배|두\s?배/;

type Rule = { pattern: RegExp; needs: Tag[]; without?: Tag[] };
const rule = (pattern: RegExp, needs: Tag[], without?: Tag[]): Rule => ({ pattern, needs, without });

// 위에서부터 본다. 걸린 글은 지우고 다음 규칙을 보므로, 부정하는 말을 먼저 둔다.
// needs 가운데 하나가 근거에 있어야 한다. 비어 있으면 사실 문장이 말하지 않는 내용이라 늘 틀린 것이다.
const RULES: Rule[] = [
  // 방문
  rule(/방문\s?결과[가는은를도의]?\s*(?:아직\s*|입력[이을]?\s*|등록[이을]?\s*|확인[이을]?\s*)*(?:없|미입력|미등록|되지\s?않|하지\s?않|나오지\s?않|기다|대기|필요|남)/g, ["visit_pending"]),
  rule(/방문\s?결과/g, ["visit_done"]),
  rule(/방문[을이은도]?\s*(?:요청)[을이은도]?\s*(?:하지\s?않|되지\s?않|없)/g, []),
  rule(/방문[을이은도]?\s*(?:아직\s*)?(?:하지|되지|안|못)/g, []),
  rule(/방문[을이은도]?\s*(?:완료|마쳤|마친|마무리|했|하였|끝|다녀|이뤄|진행|실시)/g, ["visit_done"]),
  rule(/방문/g, ["visit_requested"]),
  // 확인
  rule(/본인\s?확인/g, ["checking"]),
  rule(/확인[이을]?\s*필요한\s?(?:집|가구|곳)[은이도]?\s*없/g, ["no_attention"]),
  rule(/확인[이을]?\s*(?:꼭\s*)?필요|확인해야|확인할/g, ["attention", "agency", "visit_pending"]),
  rule(/확인(?:하지|되지|이\s?되지|한\s?사람[이은]?|한\s?것[은이]?|한\s?알림[은이]?)\s*(?:아직\s*)?(?:않|못|없)|미확인|확인\s?전/g, ["unacked"]),
  rule(/담당자[가는의]?\s*확인/g, ["staff_ack"]),
  rule(/보호자[가는의도]?\s*(?:[0-9가-힣]+\s*){0,3}확인/g, ["guardian_ack"]),
  rule(/확인/g, ["guardian_ack", "staff_ack"]),
  // 종료
  rule(/종료되지\s*(?:않|못)|미종료|종료\s?전|열려\s?있|열린|종료된\s?알림[은이]?\s*(?:아직\s*)?없|진행\s?중/g, ["unclosed"]),
  rule(/(?:모두|전부|모든\s?알림)[^.]{0,15}(?:종료|처리)/g, ["closed"], ["unclosed"]),
  rule(/종료|닫[혔히힌]/g, ["closed"]),
  rule(/해결|처리|조치|완료/g, []),
  // 연결과 기록
  rule(/다시\s?연결|재연결|연결[이은]?\s*(?:복구|회복)/g, ["reconnected"]),
  rule(/끊겨\s?있|끊긴\s?상태|끊어져\s?있/g, ["disconnected"]),
  rule(/끊[겨긴김겼어]|두절|오프라인/g, ["offline", "disconnected"]),
  rule(/연결[이은]?\s*(?:되어|돼|된|됨|정상)/g, ["connected", "reconnected"]),
  rule(/기록[이은도]?\s*있/g, ["motion", "no_motion"]),
  rule(/기록[이은도]?\s*(?:전혀\s*|아직\s*)?없|알\s?수\s?없|기록을\s?보내지/g, ["no_record"]),
  rule(/부족|견주지|견줄\s?수|비교하지|비교할\s?수/g, ["record_short"]),
  rule(/기기[가는]?\s*없|놓인\s?기기|등록된\s?기기/g, ["no_device"]),
  rule(/센서/g, ["sensor"]),
  rule(/갱신/g, ["delayed"]),
  // 움직임
  rule(/움직임[이은도]?\s*(?:감지[가는된도]?\s*)?(?:전혀\s*)?(?:없|되지\s?않)|움직이지/g, ["no_motion"]),
  rule(/늘[어었고]|증가|많/g, ["motion_up"]),
  rule(/줄[어었고]|감소|적(?=습|었|은|어|고|다)/g, ["motion_down"]),
  rule(/같습|같았|비슷|유지|변화[가는]?\s?없|동일/g, ["motion_same"]),
  rule(/움직임[이은도]?\s*(?:감지[가는된도]?\s*)?있/g, ["motion"]),
  rule(/움직임|활동/g, ["motion", "no_motion", "no_record", "record_short"]),
  // 알림
  rule(/(?<!시험\s?)알림[이은도]?\s*(?:전혀\s*)?(?:없|발생하지|생기지)/g, ["no_alert", "normal"]),
  // "알림이 있었다"처럼 있다고만 말한 것도 근거에 알림이 있어야 한다.
  rule(/알림/g, [
    "emergency", "no_response", "temp_high", "temp_low", "offline", "agency", "guardian_stage", "unclosed", "closed", "unacked", "guardian_ack", "test",
  ]),
  rule(/기관\s?단계[가는은]?\s*아니/g, ["guardian_stage"]),
  rule(/기관\s?단계/g, ["agency"]),
  rule(/보호자\s?단계/g, ["guardian_stage"]),
  rule(/시험/g, ["test"]),
  rule(/무응답|응답[이은]?\s*없|대답/g, ["no_response"]),
  rule(/비상/g, ["emergency"]),
  rule(/온도[가는]?\s*높|고온/g, ["temp_high"]),
  rule(/온도[가는]?\s*낮|저온/g, ["temp_low"]),
  rule(/온도/g, ["temperature", "temp_high", "temp_low"]),
  // 종료 사유
  rule(/외출/g, ["closed_outing"]),
  rule(/병원/g, ["closed_hospital"]),
  rule(/119|이송/g, ["closed_ems"]),
  rule(/오작동|오탐|잘못\s?눌/g, ["closed_false_alarm"]),
  rule(/기기\s?(?:문제|고장)|고장/g, ["closed_device_issue"]),
  rule(/정상/g, ["closed_normal", "normal"]),
];

// ---------- 숫자 ----------

const NATIVE: Record<string, number> = { 한: 1, 두: 2, 세: 3, 네: 4, 다섯: 5, 여섯: 6, 일곱: 7, 여덟: 8, 아홉: 9, 열: 10 };
const UNIT: Record<string, string> = { 집: "곳", 가구: "곳", 군데: "곳", 퍼센트: "%", 차례: "번", "℃": "도", 개: "건" };
const NUMBER = /(\d+(?:\.\d+)?)\s*(시간|퍼센트|가구|군데|차례|[월일시분초건회곳집번명개도주%℃])?/g;
const NATIVE_NUMBER = /(?<![가-힣])(한|두|세|네|다섯|여섯|일곱|여덟|아홉|열)\s?(곳|집|가구|군데|건|번|차례|명|개|시간)/g;

type Num = { value: number; unit: string };
function numbers(text: string): Num[] {
  const plain = text.replace(/119/g, " ");
  const unit = (u: string | undefined) => UNIT[u ?? ""] ?? u ?? "";
  return [
    ...[...plain.matchAll(NUMBER)].map((m) => ({ value: Number(m[1]), unit: unit(m[2]) })),
    ...[...plain.matchAll(NATIVE_NUMBER)].map((m) => ({ value: NATIVE[m[1]], unit: unit(m[2]) })),
  ];
}
const sameNumber = (said: Num, known: Num) => said.value === known.value && (said.unit === "" || said.unit === known.unit);

// 같은 사실 안의 다른 숫자를 가져다 붙인 것을 잡는다. "무엇이 몇"인지가 정해진 말은 그 말의 숫자끼리 견준다.
// 예: 맡은 가구 8곳, 확인이 필요한 집 3곳 → "확인이 필요한 집은 8곳"
const COUNT = String.raw`[은는이가도]?\s*(?:모두\s*|총\s*)?(\d+)\s*`;
const HOME = String.raw`(?:집|가구|곳)`;
const KEYED: { name: string; pattern: RegExp }[] = [
  { name: "확인이 필요한 집", pattern: new RegExp(String.raw`확인[이을]?\s*필요한\s?${HOME}${COUNT}${HOME}`, "g") },
  { name: "방문 결과가 없는 집", pattern: new RegExp(String.raw`방문\s?결과[가는]?\s*(?:아직\s*)?없는\s?${HOME}${COUNT}${HOME}`, "g") },
  { name: "종료된 알림", pattern: new RegExp(String.raw`종료된\s?(?:알림|것)${COUNT}건`, "g") },
  { name: "종료되지 않은 알림", pattern: new RegExp(String.raw`종료되지\s?않은\s?(?:알림|것)${COUNT}건`, "g") },
  { name: "보호자가 확인한 알림", pattern: new RegExp(String.raw`보호자가\s?확인한\s?(?:알림|것)${COUNT}건`, "g") },
  { name: "그 전 7일의 움직임", pattern: /그\s?전\s?7일(?:의|은|에는)?\s*(?:하루\s?평균\s*)?(?:인\s*)?(\d+(?:\.\d+)?)\s*회/g },
  { name: "최근 7일의 움직임", pattern: /최근\s?7일\s?움직임은?\s*(?:하루\s?평균\s*)?(\d+(?:\.\d+)?)\s*회/g },
  ...["무응답", "연결 끊김", "온도", "비상", "정상", "외출", "병원", "119 이송", "기기 문제", "오작동"].map((name) => ({
    name,
    pattern: new RegExp(String.raw`${name.replace(" ", "\\s?")}(?:으?로)?\s*(?:종료된\s*)?(?:알림)?${COUNT}건`, "g"),
  })),
];
const digits = (text: string) => text.replace(NATIVE_NUMBER, (_, word: string, unit: string) => `${NATIVE[word]}${unit}`);
const keyed = (text: string) =>
  KEYED.flatMap(({ name, pattern }) => [...digits(text).matchAll(pattern)].map((m) => ({ name, value: Number(m[1]) })));

// ---------- 문장을 가구별 토막으로 ----------

const LABEL = /가구\s?([A-Z]+)(?![A-Za-z])/g;
// "가구 A와 가구 B는", "가구 A, 가구 B는"처럼 이름만 이어진 것은 한 묶음이다.
const JOINER = /^(?:와|과|,|·|및|그리고|또|\s)*$/;

type Group = { labels: string[]; text: string };
/** lead는 첫 가구 이름 앞의 글이다. "기관 단계인 집은 가구 A입니다"처럼 첫 묶음을 꾸밀 수 있다. */
type Clause = { lead: string; groups: Group[] };

function splitClause(text: string): Clause {
  const marks = [...text.matchAll(LABEL)].map((m) => ({ label: `가구 ${m[1]}`, from: m.index, to: m.index + m[0].length }));
  const groups: { labels: string[]; from: number; to: number }[] = [];
  for (const mark of marks) {
    const last = groups.at(-1);
    if (last && JOINER.test(text.slice(last.to, mark.from))) {
      last.labels.push(mark.label);
      last.to = mark.to;
    } else groups.push({ labels: [mark.label], from: mark.from, to: mark.to });
  }
  return {
    lead: text.slice(0, groups[0]?.from ?? text.length),
    groups: groups.map((g, i) => ({ labels: g.labels, text: text.slice(g.to, groups[i + 1]?.from ?? text.length) })),
  };
}

const splitSentences = (text: string) => text.split(/(?<=[.!?])\s+/).map((s) => s.trim()).filter(Boolean);

// ---------- 검사 ----------

/**
 * 틀린 곳을 모두 찾는다. 빈 배열이면 통과다.
 * facts는 AI로 보낸 문장이고, labelOf는 가구 ID를 가린 이름("가구 A")으로 바꾼다.
 */
export function checkSummary(sentences: SummarySentence[], facts: Fact[], labelOf: (id: string) => string): Problem[] {
  const problems: Problem[] = [];
  const add = (code: ProblemCode, message: string) => {
    if (!problems.some((p) => p.message === message)) problems.push({ code, message });
  };
  const byId = new Map(facts.map((f) => [f.id, f]));
  const nameOf = (fact: Fact) => (fact.householdId === null ? null : labelOf(fact.householdId));
  /** 가구마다 그 가구를 말한 글을 모은다. */
  const said = new Map<string, string>();

  const count = sentences.reduce((n, s) => n + splitSentences(s.text).length, 0);
  if (count === 0) add("shape", "요약이 비어 있습니다.");
  if (count > MAX_SENTENCES) add("shape", `모두 합쳐 ${MAX_SENTENCES}문장을 넘었습니다.`);
  if (sentences.some((s) => s.text.length > MAX_LENGTH)) add("shape", "문장이 너무 깁니다.");

  for (const sentence of sentences) {
    const cited = sentence.facts.map((id) => byId.get(id));
    if (cited.length === 0 || cited.includes(undefined)) {
      add("evidence", "문장마다 근거로 쓴 사실 번호를 적고, 있는 번호만 씁니다.");
    }
    const evidence = cited.filter((f): f is Fact => f !== undefined);
    const shared = evidence.filter((f) => f.householdId === null);
    const about = (labels: string[]) => labels.map((label) => evidence.filter((f) => nameOf(f) === label));

    const banned = BANNED.exec(sentence.text);
    if (banned) add("banned_word", `"${banned[0]}"라는 말을 쓰지 않습니다. 건강, 원인, 추측, 평가는 쓰지 않습니다.`);
    if (/(?<![A-Za-z])[A-Za-z]+/.test(sentence.text.replace(LABEL, " "))) {
      add("household", '집 이름은 하나하나 "가구 A"처럼 씁니다.');
    }

    let previous: string[] = [];
    for (const text of splitSentences(sentence.text)) {
      const { lead, groups } = splitClause(text);
      for (const label of groups.flatMap((g) => g.labels)) {
        if (!evidence.some((f) => nameOf(f) === label)) add("household", `${label}: 근거로 적은 사실에 없는 집입니다.`);
      }
      // 앞 글은 여러 가구를 센 문장이나 첫 묶음의 문장이 뒷받침한다. 이름이 없는 문장은 앞 문장의 집을 이어 말한 것으로 본다.
      const first = groups[0]?.labels ?? previous;
      checkText(lead, about(first), shared, [], first.length);
      for (const group of groups) checkText(group.text, about(group.labels), [], shared, group.labels.length);

      if (groups.length === 0) previous.forEach((label) => said.set(label, `${said.get(label) ?? ""} ${lead}`));
      groups.forEach((group, i) => {
        const context = i === 0 ? `${lead} ${group.text}` : group.text;
        group.labels.forEach((label) => said.set(label, `${said.get(label) ?? ""} ${context}`));
      });
      previous = groups.at(-1)?.labels ?? previous;
    }
  }

  // 뜻이 다르다고만 하면 AI가 맞는 말을 거꾸로 고친다 (12.28 평가에서 한 번). 그래서 빼거나 옮기라고 적는다.
  function explain(what: string, isShared: boolean): string {
    return isShared
      ? `${what}: 여러 집을 센 내용입니다. 뜻을 바꾸지 말고, 집 이름이 없는 다른 문장으로 옮기거나 뺍니다.`
      : `${what}: 근거로 적은 사실로는 말할 수 없습니다. 거꾸로 고치지 말고, 사실대로 쓰거나 뺍니다.`;
  }

  /**
   * 가구마다의 근거(perHousehold)가 모두 뒷받침하거나, alternative가 혼자 뒷받침해야 한다.
   * elsewhere는 이 글에는 쓸 수 없지만 같은 문장이 근거로 든 사실이다. 고칠 방법을 알릴 때만 쓴다.
   */
  function checkText(text: string, perHousehold: Fact[][], alternative: Fact[], elsewhere: Fact[], groupSize: number) {
    const holds = (list: Fact[], r: Rule) => {
      const tags = new Set(list.flatMap((f) => f.tags));
      return r.needs.some((t) => tags.has(t)) && !r.without?.some((t) => tags.has(t));
    };
    let rest = text;
    for (const r of RULES) {
      rest = rest.replace(r.pattern, (match) => {
        const ok = holds(alternative, r) || (perHousehold.length > 0 && perHousehold.every((list) => holds(list, r)));
        if (!ok) add("meaning", explain(match.trim(), holds(elsewhere, r)));
        return " ";
      });
    }
    const known = [...alternative, ...perHousehold.flat()].flatMap((f) => numbers(f.text));
    for (const n of numbers(text)) {
      if (n.unit === "곳" && n.value === groupSize) continue; // "가구 A와 가구 B 두 곳은"
      if (!known.some((k) => sameNumber(n, k))) {
        const shown = `숫자 ${n.value}${n.unit}`;
        add("number", explain(shown, elsewhere.some((f) => numbers(f.text).some((k) => sameNumber(n, k)))));
      }
    }
    const knownPairs = [...alternative, ...perHousehold.flat()].flatMap((f) => keyed(f.text));
    for (const pair of keyed(text)) {
      if (!knownPairs.some((k) => k.name === pair.name && k.value === pair.value)) {
        add("number", explain(`${pair.name} ${pair.value}`, elsewhere.some((f) => keyed(f.text).some((k) => k.name === pair.name && k.value === pair.value))));
      }
    }
  }

  // 할 일이 남은 집은 모두 들어가고, 기관 단계와 방문과 시험이라는 말이 그 집을 말하는 곳에 있어야 한다.
  for (const [label, list] of groupTodo(facts, nameOf)) {
    const text = said.get(label);
    if (text === undefined) {
      add("missing_household", `${label}: 할 일이 남은 집인데 빠졌습니다.`);
      continue;
    }
    const agency = list.filter((f) => f.tags.includes("agency"));
    if (agency.length > 0 && !/기관\s?단계/.test(text)) add("missing_stage", `${label}: "기관 단계"라고 적습니다.`);
    if (list.some((f) => f.tags.includes("visit_pending")) && !/방문\s?결과/.test(text)) {
      add("missing_visit", `${label}: 방문 결과가 아직 없다고 적습니다.`);
    }
    if (list.every((f) => f.tags.includes("test")) && !/시험/.test(text)) add("missing_test", `${label}: 시험 알림이라고 적습니다.`);
  }
  return problems;
}

function groupTodo(facts: Fact[], nameOf: (f: Fact) => string | null): Map<string, Fact[]> {
  const result = new Map<string, Fact[]>();
  for (const fact of facts) {
    const name = nameOf(fact);
    if (fact.todo && name !== null) result.set(name, [...(result.get(name) ?? []), fact]);
  }
  return result;
}

/** 할 일이 남은 집과 꼭 넣을 말 (요약을 시킬 때 함께 준다). */
export function todoList(facts: Fact[], labelOf: (id: string) => string): string[] {
  return [...groupTodo(facts, (f) => (f.householdId === null ? null : labelOf(f.householdId)))].map(([label, list]) => {
    const words = [
      ...(list.every((f) => f.tags.includes("test")) ? ["시험 알림"] : []),
      ...(list.some((f) => f.tags.includes("agency")) ? ["기관 단계"] : []),
      ...(list.some((f) => f.tags.includes("visit_pending")) ? ["방문 결과는 아직 없음"] : []),
    ];
    return `${label} (${words.join(", ")})`;
  });
}

export const bannedWord = (text: string) => BANNED.exec(text)?.[0] ?? null;
