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

/** "21.4°C" */
export function formatTemp(tempC: number): string {
  return `${tempC.toFixed(1)}°C`
}

/** "42%" */
export function formatHumidity(humidity: number): string {
  return `${Math.round(humidity)}%`
}
