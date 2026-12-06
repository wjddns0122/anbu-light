// 가구 상세 화면(D3)에서만 쓰는 예시 값.
// 서버에 시간별 온습도 조회가 생기면 이 파일을 지우고 그 조회로 바꾼다.
import { now } from './mock.ts'
import type { Household } from './types.ts'

/**
 * 최근 24시간의 시간별 온도·습도.
 * 0번이 24시간 전(어제 11시), 23번이 지금 시간대(오늘 10시). 수신이 없던 시간은 null.
 */
export type EnvHistory = {
  temp: (number | null)[]
  humidity: (number | null)[]
}

const HOURS = 24
const HOUR_MS = 60 * 60 * 1000

// 아래 모양은 모두 예시다: "지금 값"에서 얼마나 떨어져 있었는지를 시간순으로 적었다 (마지막이 0).

/** 밤사이 조금 내려갔다가 아침에 다시 오르는 온도. */
const TEMP_DIP_THEN_RISE = [
  -0.7, -0.8, -0.9, -1.0, -1.1, -1.2, -1.3, -1.4, -1.4, -1.5, -1.5, -1.5, -1.4, -1.3, -1.2,
  -1.0, -0.9, -0.7, -0.6, -0.4, -0.3, -0.2, -0.1, 0,
]

/** 저녁에 따뜻했다가 새벽에 식고 아침에 돌아오는 온도. */
const TEMP_WARM_EVENING = [
  0.4, 0.5, 0.6, 0.5, 0.3, 0.1, -0.1, -0.3, -0.5, -0.6, -0.8, -0.9, -1.0, -1.1, -1.2, -1.2,
  -1.3, -1.2, -1.0, -0.8, -0.5, -0.3, -0.1, 0,
]

/** 천천히 낮아지는 습도. */
const HUMIDITY_FALLING = [
  2.5, 2.5, 2.3, 1.7, 1.5, 1.8, 1.9, 1.5, 1.1, 0.9, 0.8, 1.1, 1.3, 1.1, 0.7, 0.3, -0.1, -0.4,
  -0.5, -0.3, 0.3, 0.2, 0.1, 0,
]

/** 밤에 올랐다가 아침에 내려오는 습도. */
const HUMIDITY_NIGHT_PEAK = [
  -1.5, -1.2, -1.0, -0.6, -0.2, 0.3, 0.8, 1.2, 1.5, 1.8, 2.0, 2.1, 2.2, 2.0, 1.8, 1.6, 1.2,
  0.9, 0.6, 0.4, 0.3, 0.2, 0.1, 0,
]

const SHAPES: Record<string, { temp: number[]; humidity: number[] }> = {
  'h-002': { temp: TEMP_DIP_THEN_RISE, humidity: HUMIDITY_FALLING },
  'h-004': { temp: TEMP_DIP_THEN_RISE, humidity: HUMIDITY_NIGHT_PEAK },
}
const DEFAULT_SHAPE = { temp: TEMP_WARM_EVENING, humidity: HUMIDITY_NIGHT_PEAK }

const round1 = (value: number) => Math.round(value * 10) / 10

/** 마지막 수신이 들어 있는 시간 칸의 번호 (0~23). 24시간보다 오래됐으면 -1. */
export function lastSeenHourIndex(household: Household): number {
  const hoursAgo =
    Math.floor(now.getTime() / HOUR_MS) -
    Math.floor(new Date(household.last_seen_at).getTime() / HOUR_MS)
  return Math.min(HOURS - 1, HOURS - 1 - hoursAgo)
}

/**
 * 가구의 최근 24시간 온도·습도 (예시).
 * 마지막으로 받은 값(household.env)에서 끝나도록 만들고, 그 뒤로 수신이 없던 시간은 비운다.
 */
export function envHistoryFor(household: Household): EnvHistory {
  const shape = SHAPES[household.id] ?? DEFAULT_SHAPE
  const lastIndex = lastSeenHourIndex(household)
  const shift = HOURS - 1 - lastIndex

  const build = (current: number, offsets: number[]) =>
    Array.from({ length: HOURS }, (_, index) =>
      index > lastIndex ? null : round1(current + offsets[Math.min(HOURS - 1, index + shift)]),
    )

  return {
    temp: build(household.env.temp_c, shape.temp),
    humidity: build(household.env.humidity, shape.humidity),
  }
}
