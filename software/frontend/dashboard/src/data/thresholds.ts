// 화면 표시에 쓰는 기준값. 판정은 서버가 하고, 화면은 강조 표시에만 쓴다.

/** 저온 기준 (PRD 5장 S4: 15℃ 이하). */
export const TEMP_LOW_C = 15

/** 고온 기준 (PRD 5장 S4: 33℃ 이상). */
export const TEMP_HIGH_C = 33

export type TempLevel = 'low' | 'high' | 'ok'

export function tempLevel(tempC: number | null | undefined): TempLevel {
  if (tempC === null || tempC === undefined) return 'ok'
  if (tempC <= TEMP_LOW_C) return 'low'
  if (tempC >= TEMP_HIGH_C) return 'high'
  return 'ok'
}

/** 가구 상태에서 "연결 끊김"으로 보는 시간 (PRD 9장 D5: 마지막 수신 뒤 10분). */
export const OFFLINE_AFTER_MINUTES = 10

/** 서버가 가구 상태를 이보다 오래 다시 계산하지 않았으면 "서버 갱신 지연"을 보인다 (I3 3절). */
export const SERVER_DELAY_MINUTES = 3
