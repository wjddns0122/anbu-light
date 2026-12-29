// 한국 시간 날짜와 한국어 표기. 날짜 계산은 대시보드 format.ts와 같은 정의다.
const MINUTE_MS = 60_000;
export const HOUR_MS = 60 * MINUTE_MS;
export const DAY_MS = 24 * HOUR_MS;
const KST_MS = 9 * HOUR_MS;

export const ms = (value: string | Date) => new Date(value).getTime();

/** 한국 시간 날짜 번호 (하루에 1씩 커진다). */
export const kstDay = (value: string | Date) => Math.floor((ms(value) + KST_MS) / DAY_MS);

/** 날짜 번호의 그 날이 한국 시간으로 시작되는 순간(ms). */
export const kstDayStart = (day: number) => day * DAY_MS - KST_MS;

const kst = (value: string | Date) => new Date(ms(value) + KST_MS);

/** "12월 28일" */
export function dateText(value: string | Date): string {
  const d = kst(value);
  return `${d.getUTCMonth() + 1}월 ${d.getUTCDate()}일`;
}

/** "12월 28일 9시 5분" (정각이면 분을 뺀다) */
export function timeText(value: string | Date): string {
  const d = kst(value);
  const minute = d.getUTCMinutes();
  return `${dateText(value)} ${d.getUTCHours()}시${minute === 0 ? "" : ` ${minute}분`}`;
}

/** "6시간 10분", "25분", "1분 미만" */
export function durationText(minutes: number): string {
  const total = Math.floor(minutes);
  if (total < 1) return "1분 미만";
  const hours = Math.floor(total / 60);
  const rest = total % 60;
  return [hours > 0 ? `${hours}시간` : "", rest > 0 ? `${rest}분` : ""].filter(Boolean).join(" ");
}

export const minutesBetween = (from: string | Date, to: string | Date) => (ms(to) - ms(from)) / MINUTE_MS;

// 읽는 소리에 받침이 있는지: 0 없음, 1 있음, 2 ㄹ ("으로"가 아니라 "로"를 쓴다).
function finalSound(word: string): 0 | 1 | 2 {
  const last = word.trim().at(-1) ?? "";
  const code = last.charCodeAt(0);
  if (code >= 0xac00 && code <= 0xd7a3) {
    const jong = (code - 0xac00) % 28;
    return jong === 0 ? 0 : jong === 8 ? 2 : 1;
  }
  if ("178".includes(last) || /^[lr]$/i.test(last)) return 2;
  if ("036".includes(last) || /^[mn]$/i.test(last)) return 1;
  return 0;
}

const PARTICLES: [string, string][] = [["은", "는"], ["이", "가"], ["을", "를"], ["과", "와"], ["으로", "로"]];

/** 조사를 낱말의 읽는 소리에 맞춘다. 모르는 조사는 그대로 둔다. */
export function fitParticle(word: string, particle: string): string {
  const pair = PARTICLES.find((p) => p.includes(particle));
  if (!pair) return particle;
  const sound = finalSound(word);
  if (pair[0] === "으로") return sound === 1 ? "으로" : "로";
  return sound === 0 ? pair[1] : pair[0];
}
