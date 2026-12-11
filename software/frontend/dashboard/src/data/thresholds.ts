// 화면 표시에 쓰는 기준값. 판정은 서버가 하고, 화면은 강조 표시에만 쓴다.

/** 저온 기준 (PRD 5장 S4: 15℃ 이하). */
export const TEMP_LOW_C = 15

/** 고온 기준 (PRD 5장 S4: 33℃ 이상). */
export const TEMP_HIGH_C = 33

export type TempLevel = 'low' | 'high' | 'ok'

export function tempLevel(tempC: number): TempLevel {
  if (tempC <= TEMP_LOW_C) return 'low'
  if (tempC >= TEMP_HIGH_C) return 'high'
  return 'ok'
}
