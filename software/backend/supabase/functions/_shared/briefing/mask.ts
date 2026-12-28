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

export type MaskedQuestion = {
  text: string;
  /** 질문에 나온 등록된 가구 (나온 순서, 겹치지 않게). */
  householdIds: string[];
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
const escape = (text: string) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

// 숫자가 8개 이상 이어지거나(사이의 띄어쓰기·줄표·점·괄호는 넘긴다) 1234-5678 꼴인 것. 한글로 읽은 번호도 본다.
const PHONES = [
  /\+?\d(?:[\s().\-–—]{0,3}\d){7,}/g,
  /\d{3,4}[\s.\-–—]\d{4}(?!\d)/g,
  /[공영일이삼사오육륙칠팔구](?:[\s\-]?[공영일이삼사오육륙칠팔구]){7,}/g,
];

export function maskPhones(text: string): string {
  return PHONES.reduce((result, pattern) => result.replace(pattern, "(번호)"), text);
}

export function createMask(rows: HouseholdRow[]): Mask {
  const byId = new Map(rows.map((row, i) => [row.household_id, letters(i)]));
  const aliasOf = new Map(rows.map((row, i) => [letters(i), row.alias]));
  const label = (id: string) => `가구 ${byId.get(id) ?? "?"}`;

  // 긴 별칭을 먼저 찾는다. 띄어쓰기와 대소문자는 달라도 같은 별칭으로 본다.
  // "상계 1호"가 "상계 11호"나 "상계 1호점"의 일부로 잡히지 않게, 숫자나 영문으로 끝나면 뒤 글자를 본다.
  const aliases = rows
    .map((row) => ({ id: row.household_id, key: row.alias.normalize("NFKC").replace(/\s+/g, "") }))
    .filter((item) => item.key.length > 0)
    .sort((a, b) => b.key.length - a.key.length);
  const patterns = aliases.map(({ id, key }) => {
    const body = [...key].map(escape).join("\\s*");
    const start = /^[0-9]/.test(key) ? "(?<![0-9])" : /^[a-z]/i.test(key) ? "(?<![A-Za-z])" : "";
    const end = /[0-9]$/.test(key) ? "(?![0-9])" : /[a-z]$/i.test(key) ? "(?![A-Za-z])" : "";
    return { id, source: `${start}${body}${end}` };
  });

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
      const text = raw.normalize("NFKC");
      const found: { at: number; id: string }[] = [];
      // 별칭과, 질문한 사람이 직접 쓴 "가구 B"를 한 번에 찾는다. 뒤의 것은 우리가 붙인 이름과 섞이지 않게 지운다.
      const all = patterns.map((p, i) => `(?<h${i}>${p.source})`).concat("(?<typed>가구\\s*[A-Za-z]+(?![A-Za-z]))");
      const masked = text.replace(new RegExp(all.join("|"), "gi"), (...args) => {
        const groups = args.at(-1) as Record<string, string | undefined>;
        const at = args.at(-3) as number;
        const index = patterns.findIndex((_, i) => groups[`h${i}`] !== undefined);
        if (index < 0) return "어느 집";
        found.push({ at, id: patterns[index].id });
        return label(patterns[index].id);
      });
      return {
        text: maskPhones(masked),
        householdIds: [...new Set(found.sort((a, b) => a.at - b.at).map((item) => item.id))],
      };
    },
  };
}
