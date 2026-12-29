// 이름 가리기. 별칭을 "가구 A"로 바꾸고, 화면에 보일 때만 되돌린다.
import { fitParticle } from "./format.ts";
import type { HouseholdRow } from "./types.ts";

/** 0 → A, 25 → Z, 26 → AA, 27 → AB … */
export function letters(index: number): string {
  let text = "";
  for (let n = index + 1; n > 0; n = Math.floor((n - 1) / 26)) {
    text = String.fromCharCode(65 + ((n - 1) % 26)) + text;
  }
  return text;
}

/** 글자 모양을 하나로 맞추고 보이지 않는 글자를 지운다. 남겨 두면 별칭 사이에 낀 채로 가려지지 않고 나간다. */
export const cleanText = (text: string) => text.replace(/[\p{Cf}\p{Default_Ignorable_Code_Point}]/gu, "").normalize("NFKC");

export type MaskedQuestion = {
  text: string;
  /** 질문에 나온 등록된 가구 (나온 순서, 겹치지 않게). */
  householdIds: string[];
  /** 집 이름처럼 쓴, 등록되지 않은 말 ("상계 9호", 직접 쓴 "가구 B"). 글에서는 "어느 집"으로 바꾼다. */
  unknownNames: string[];
  /** 별칭이 느슨하게 남아 있지만 그 집이라고 정하지 못한 것. 있으면 글을 밖으로 보내지 않는다. */
  unclear: { alias: string; ids: string[]; /** 낱말을 넘지 않아 정말 그 이름일 가능성이 큰지. */ likely: boolean }[];
};

export type Mask = {
  /** 가구 ID → "가구 A" */
  label(householdId: string): string;
  /** 별칭 칸을 가린 이름으로 바꾼 행. */
  households(rows: HouseholdRow[]): HouseholdRow[];
  unmask(text: string): string;
  question(text: string): MaskedQuestion;
};

const LABEL = /가구\s*([A-Z]+)(?![A-Za-z])(으로|로|은|는|이|가|을|를|과|와)?(?![가-힣])|가구\s*([A-Z]+)(?![A-Za-z])/g;
const escape = (text: string) => text.replace(/[.*+?^${}()|[\]\\/-]/g, "\\$&");

// 숫자가 8개 이상 이어지거나 1234-5678 꼴인 것. 숫자 사이에는 글자와 숫자가 아닌 것이면 무엇이든 세 개까지 넘긴다.
// 자판의 ㅡ(U+3161)는 글자로 분류되고 NFKC를 거치면 U+1173이 되므로 따로 적는다. 한글로 읽은 번호도 본다.
const SEP = "(?:[^\\p{L}\\p{N}]|[\\u3161\\u1173])";
const SPOKEN = "[공영일이삼사오육륙칠팔구]";
const PHONE = `\\+?\\d(?:${SEP}{0,3}\\d){7,}|\\d{3,4}${SEP}{1,3}\\d{4}(?!\\d)|${SPOKEN}(?:${SEP}?${SPOKEN}){7,}`;

export function maskPhones(text: string): string {
  return text.replace(new RegExp(PHONE, "gu"), "(번호)");
}

// 별칭 바로 뒤에 붙을 수 있는 말. 이 밖의 한글이 붙으면 다른 낱말의 일부로 본다 ("상계동 가" + "구").
const SUFFIX =
  "(?:은|는|이|가|을|를|의|에|엔|도|만|과|와|랑|로|으로|께|께서|께선|에서|에선|에게|에겐|한테|한텐|하고|부터|까지|보다|처럼|마다|네|님|씨|댁|집|쪽|어르신|할머니|할아버지|할머님|할아버님|어머님|아버님|어머니|아버지|여사|선생|요|야|인데|인가|에요|예요|입니다|라고|나)";
const PUNCT = "[\\s\\p{P}\\p{S}]*";

/** 띄어쓰기, 문장 부호, 대소문자를 뺀 별칭. 이것이 같으면 같은 이름으로 본다. */
const aliasKey = (alias: string) => alias.normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}]/gu, "");
const script = (char: string) => /[0-9]/.test(char) ? "digit" : /[a-z]/i.test(char) ? "latin" : "other";

function aliasPattern(alias: string): string {
  const parts = alias.normalize("NFKC").split(/[^\p{L}\p{N}]+/u).filter(Boolean);
  // 별칭에 띄어쓰기나 부호가 있던 곳과, 한글과 숫자·영문이 바뀌는 곳에서만 사이를 벌려 쓴 것을 받아들인다.
  const body = parts.map((part) =>
    [...part].map((c, i, all) => (i > 0 && script(all[i - 1]) !== script(c) ? PUNCT : "") + escape(c)).join("")
  ).join(PUNCT);
  const first = script(parts[0][0]);
  const last = script(parts.at(-1)!.at(-1)!);
  const start = first === "digit" ? "(?<![0-9])" : first === "latin" ? "(?<![A-Za-z])" : "(?:(?<![가-힣])|(?<=\\d\\s?호))";
  // "상계 1호"의 "호"처럼 숫자 뒤의 글자로 끝나면 다른 낱말과 섞이지 않으므로 "상계 1호어때"도 받아들인다.
  const afterDigit = /\d[가-힣]$/.test(parts.at(-1)!);
  const end = afterDigit ? "" : last === "digit" ? "(?![0-9])" : last === "latin" ? "(?![A-Za-z])" : `(?=${SUFFIX}{0,4}(?![가-힣]))`;
  return start + body + end;
}

// 집 이름처럼 보이는 말: "상계 9호", "공릉동 C". 등록된 별칭과 앞 글자가 같으면 "호"가 없어도 본다 ("상계 9").
const COUNTED = "\\s*(?:일|건|월|분|시|곳|번|개|명|주|층|도|회)";
function namePattern(rows: HouseholdRow[]): string {
  const heads = new Set(rows.flatMap((r) => /^([가-힣]{2,})[\s\p{P}]*[0-9]/u.exec(r.alias.normalize("NFKC"))?.[1] ?? []));
  return [
    `(?<![가-힣])[가-힣]{2,10}[\\s\\p{P}]{0,2}\\d{1,4}\\s*호`,
    `(?<![가-힣])[가-힣]{1,9}동\\s*[A-Za-z](?![A-Za-z])`,
    ...[...heads].map((head) => `(?<![가-힣])${head}${PUNCT}\\d{1,4}(?!\\d|${COUNTED})`),
  ].join("|");
}

/** 글자 사이가 어떻게 벌어졌든, 앞뒤에 무엇이 붙었든 별칭이 있는지 본다. 막을 때만 쓰고 집을 고를 때는 쓰지 않는다. */
function loosePattern(key: string): RegExp {
  const body = [...key].map(escape).join(PUNCT);
  return new RegExp(`${/^\d/.test(key) ? "(?<!\\d)" : ""}${body}${/\d$/.test(key) ? "(?!\\d)" : ""}`, "iu");
}

export function createMask(rows: HouseholdRow[]): Mask {
  const byId = new Map(rows.map((row, i) => [row.household_id, letters(i)]));
  const aliasOf = new Map(rows.map((row, i) => [letters(i), row.alias]));
  const label = (id: string) => `가구 ${byId.get(id) ?? "?"}`;

  // 같은 이름의 집이 여럿이면 한 묶음으로 찾아 모두 돌려준다. 긴 별칭을 먼저 찾는다.
  const groups = new Map<string, { ids: string[]; sources: Set<string> }>();
  for (const row of rows) {
    const key = aliasKey(row.alias);
    if (!key) continue;
    const group = groups.get(key) ?? { ids: [], sources: new Set() };
    group.ids.push(row.household_id);
    group.sources.add(aliasPattern(row.alias));
    groups.set(key, group);
  }
  const patterns = [...groups].sort(([a], [b]) => b.length - a.length)
    .map(([key, g]) => ({ key, ids: g.ids, source: [...g.sources].join("|") }));

  const names = namePattern(rows);

  return {
    label,
    households: (list) => list.map((row) => ({ ...row, alias: label(row.household_id) })),
    unmask: (text) =>
      text.replace(LABEL, (whole, a?: string, particle?: string, b?: string) => {
        const alias = aliasOf.get(a ?? b ?? "");
        if (alias === undefined) return whole;
        return alias + (particle ? fitParticle(alias, particle) : "");
      }),
    question(raw) {
      const text = cleanText(raw);
      const found: string[] = [];
      const unknownNames: string[] = [];
      // 전화번호를 먼저, 그다음 별칭과 질문한 사람이 직접 쓴 "가구 B"를 한 번에 찾는다.
      // 직접 쓴 이름은 우리가 붙인 이름과 섞이지 않게 지운다.
      const all = [`(?<phone>${PHONE})`, ...patterns.map((p, i) => `(?<h${i}>${p.source})`), "(?<typed>가구\\s*[A-Za-z]+(?![A-Za-z]))", `(?<name>${names})`];
      const masked = text.replace(new RegExp(all.join("|"), "giu"), (...args) => {
        const groups = args.at(-1) as Record<string, string | undefined>;
        if (groups.phone !== undefined) {
          // "101-1204"처럼 번호 모양인 별칭. 번호 전체가 별칭과 같을 때만 그 집으로 본다.
          const same = patterns.find((p) => p.key === aliasKey(groups.phone!));
          if (!same) return "(번호)";
          found.push(...same.ids);
          return label(same.ids[0]);
        }
        const unknown = groups.name ?? groups.typed;
        if (unknown !== undefined) unknownNames.push(unknown.trim());
        const index = patterns.findIndex((_, i) => groups[`h${i}`] !== undefined);
        if (index < 0) return "어느 집";
        found.push(...patterns[index].ids);
        return label(patterns[index].ids[0]);
      });
      // 우리가 바꿔 넣은 이름을 넘어서 이어진 것은 별칭으로 보지 않는다.
      const rest = masked.split(/가구 [A-Z]+(?![A-Za-z])|어느 집|\(번호\)/);
      const spaces = (value: string) => value.split(/\s+/).length;
      const unclear = patterns.filter((p) => [...p.key].length > 1).flatMap(({ key, ids }) => {
        const pattern = loosePattern(key);
        const hit = rest.map((part) => pattern.exec(part)?.[0]).find((m) => m !== undefined);
        const { alias } = rows.find((r) => r.household_id === ids[0])!;
        return hit === undefined ? [] : [{ alias, ids, likely: spaces(hit) <= spaces(alias.trim()) }];
      });
      return { unclear, text: masked, householdIds: [...new Set(found)], unknownNames: [...new Set(unknownNames)] };
    },
  };
}
