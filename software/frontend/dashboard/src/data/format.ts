// 시각·숫자 표시. 시각은 항상 한국 시간(KST)으로 보여 준다.

const timeFormat = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Seoul',
  hourCycle: 'h23',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
})

const hourMinuteFormat = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Seoul',
  hourCycle: 'h23',
  hour: '2-digit',
  minute: '2-digit',
})

const monthDayFormat = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Seoul',
  month: '2-digit',
  day: '2-digit',
})

/** "10:05:00" */
export function formatTime(value: string | Date): string {
  return timeFormat.format(new Date(value))
}

/** "05:40" */
export function formatHourMinute(value: string | Date): string {
  return hourMinuteFormat.format(new Date(value))
}

/** "12.30" */
export function formatMonthDay(value: string | Date): string {
  const parts = monthDayFormat.formatToParts(new Date(value))
  const month = parts.find((part) => part.type === 'month')?.value ?? ''
  const day = parts.find((part) => part.type === 'day')?.value ?? ''
  return `${month}.${day}`
}

/** "21.4°C". 값이 없으면 "–". */
export function formatTemp(tempC: number | null | undefined): string {
  return tempC === null || tempC === undefined ? NO_VALUE : `${tempC.toFixed(1)}°C`
}

/** "42%". 값이 없으면 "–". */
export function formatHumidity(humidity: number | null | undefined): string {
  return humidity === null || humidity === undefined ? NO_VALUE : `${Math.round(humidity)}%`
}

/** 값이 없을 때 쓰는 표시. */
export const NO_VALUE = '–'

const HOUR_MS = 60 * 60 * 1000
const DAY_MS = 24 * HOUR_MS
const KST_OFFSET_MS = 9 * HOUR_MS

/** 한국 시간 기준 날짜 번호 (하루에 1씩 커진다). 같은 날인지 견줄 때 쓴다. */
export function kstDayNumber(value: string | Date): number {
  return Math.floor((new Date(value).getTime() + KST_OFFSET_MS) / DAY_MS)
}

/** 날짜 번호의 그 날이 한국 시간으로 시작되는 순간. */
export function kstDayStart(dayNumber: number): Date {
  return new Date(dayNumber * DAY_MS - KST_OFFSET_MS)
}

/** 그 시각이 든 한국 시간 정시 (한국은 정시가 UTC 정시와 같다). */
export function startOfKstHour(value: string | Date): Date {
  return new Date(Math.floor(new Date(value).getTime() / HOUR_MS) * HOUR_MS)
}

/** 한국 시간의 시 (0~23). */
export function kstHour(value: string | Date): number {
  return Math.floor(((new Date(value).getTime() + KST_OFFSET_MS) % DAY_MS) / HOUR_MS)
}

/** 한국 시간의 요일 (0 = 월 … 6 = 일). */
export function kstWeekday(value: string | Date): number {
  // 1970-01-01은 목요일이다.
  return (kstDayNumber(value) + 3) % 7
}

/** 한국 시간의 연·월 ("2026-12"). 같은 달인지 견줄 때 쓴다. */
export function kstMonthKey(value: string | Date): string {
  return new Date(new Date(value).getTime() + KST_OFFSET_MS).toISOString().slice(0, 7)
}

/** "12.30 05:40" */
export function formatDateTime(value: string | Date): string {
  return `${formatMonthDay(value)} ${formatHourMinute(value)}`
}

/**
 * 최근 시각. 오늘이면 "10:05:00", 다른 날이면 "12.29 21:14" (시각만 쓰면 오늘로 읽히기 때문).
 * 값이 없으면 "–".
 */
export function formatRecent(value: string | Date | null | undefined, now: Date): string {
  if (value === null || value === undefined) return NO_VALUE
  return kstDayNumber(value) === kstDayNumber(now) ? formatTime(value) : formatDateTime(value)
}

/** 숫자만 있는 전화번호를 "010-0000-0001"처럼 끊어 보인다. */
export function formatPhone(phone: string): string {
  const match = /^(0[0-9]{1,2})([0-9]{3,4})([0-9]{4})$/.exec(phone)
  return match ? `${match[1]}-${match[2]}-${match[3]}` : phone
}

/** 알림 번호 "#103". */
export function formatAlertNo(alertNo: number): string {
  return `#${alertNo}`
}
