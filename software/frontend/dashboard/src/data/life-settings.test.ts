import { describe, expect, it } from 'vitest'
import type { HouseholdSettingsRow, MemberRow } from './db.ts'
import {
  awayProblem,
  changeNote,
  checkSettings,
  defaultSettings,
  describeNight,
  draftFrom,
  formatAwayUntil,
  formatClock,
  idleProblem,
  isAway,
  nightLengthMin,
  nightProblem,
  parseClock,
  quickAwayUntil,
  resolveAway,
} from './life-settings.ts'

const HOUSEHOLD = '00000000-0000-4000-8000-00000000000b'
/** 2026-12-25(금) 10:05 한국 시간. */
const NOW = new Date('2026-12-25T10:05:00+09:00')
const kst = (text: string) => new Date(`${text}+09:00`)
const MINUTE_MS = 60 * 1000
const DAY_MS = 24 * 60 * MINUTE_MS

function stored(overrides: Partial<HouseholdSettingsRow> = {}): HouseholdSettingsRow {
  return {
    household_id: HOUSEHOLD,
    night_from: '23:00:00',
    night_to: '06:30:00',
    idle_limit_min: 480,
    away_until: null,
    updated_at: '2026-12-25T01:05:00Z',
    updated_by: 'guardian-2',
    ...overrides,
  }
}

const guardian2: MemberRow = { id: 'guardian-2', role: 'guardian', display_name: '보호자2' }

describe('시각', () => {
  it('서버의 time 값("22:00:00")과 "06:30"을 분으로 읽는다', () => {
    expect(parseClock('22:00:00')).toBe(1320)
    expect(parseClock('06:30')).toBe(390)
    expect(parseClock('7:00')).toBeNull()
    expect(parseClock('24:00')).toBeNull()
  })

  it('분을 "06:30"으로 쓴다', () => {
    expect(formatClock(390)).toBe('06:30')
    expect(formatClock(0)).toBe('00:00')
  })

  it('자정을 넘기는 주무시는 시간의 길이를 센다', () => {
    expect(nightLengthMin(22 * 60, 7 * 60)).toBe(9 * 60)
    expect(nightLengthMin(60, 5 * 60)).toBe(4 * 60)
    expect(nightLengthMin(600, 600)).toBe(0)
  })
})

describe('값 검사 (서버 함수와 같은 규칙)', () => {
  it('주무시는 시간은 10분 단위, 3~14시간이다 (경계 포함)', () => {
    expect(nightProblem(22 * 60, 7 * 60)).toBeNull()
    expect(nightProblem(21 * 60, 0)).toBeNull() // 정확히 3시간
    expect(nightProblem(18 * 60, 8 * 60)).toBeNull() // 정확히 14시간
    expect(nightProblem(22 * 60 + 5, 7 * 60)).toBe('시각은 10분 단위로 골라 주세요.')
    expect(nightProblem(22 * 60, 30)).toContain('3시간 이상')
    expect(nightProblem(22 * 60, 30)).toContain('2시간 30분')
    expect(nightProblem(6 * 60, 21 * 60)).toContain('14시간을 넘을 수 없어요')
    expect(nightProblem(600, 600)).toContain('3시간 이상')
  })

  it('확인 시작은 4·6·8·12시간만 받는다', () => {
    for (const value of [240, 360, 480, 720]) expect(idleProblem(value)).toBeNull()
    expect(idleProblem(300)).not.toBeNull()
  })

  it('외출·부재 끝은 지금 뒤, 30일 안이어야 한다', () => {
    expect(awayProblem(null, NOW)).toBeNull()
    expect(awayProblem(new Date(NOW.getTime() - MINUTE_MS), NOW)).toContain('이미 지났어요')
    expect(awayProblem(new Date(NOW.getTime() + 30 * DAY_MS), NOW)).toBeNull()
    expect(awayProblem(new Date(NOW.getTime() + 30 * DAY_MS + MINUTE_MS), NOW)).toContain('30일')
  })

  it('맞는 값은 서버 함수에 보낼 값으로 만든다', () => {
    const awayUntil = kst('2026-12-28T18:00:00')
    expect(
      checkSettings(
        HOUSEHOLD,
        { nightFromMin: 23 * 60, nightToMin: 6 * 60 + 30, idleLimitMin: 360, awayUntil },
        NOW,
      ),
    ).toEqual({
      input: {
        householdId: HOUSEHOLD,
        nightFrom: '23:00',
        nightTo: '06:30',
        idleLimitMin: 360,
        awayUntil: '2026-12-28T09:00:00.000Z',
      },
    })
  })

  it('틀린 칸마다 까닭을 준다', () => {
    const result = checkSettings(
      HOUSEHOLD,
      { nightFromMin: 22 * 60, nightToMin: 23 * 60, idleLimitMin: 100, awayUntil: null },
      NOW,
    )
    expect(result).toHaveProperty('problems.night')
    expect(result).toHaveProperty('problems.idle')
    expect(result).not.toHaveProperty('problems.away')
  })
})

describe('외출·부재 빠른 선택', () => {
  it('그날 저녁 18시(한국 시간)까지로 정한다', () => {
    expect(quickAwayUntil('tonight', NOW)).toEqual(kst('2026-12-25T18:00:00'))
    expect(quickAwayUntil('tomorrow', NOW)).toEqual(kst('2026-12-26T18:00:00'))
    expect(quickAwayUntil('three_days', NOW)).toEqual(kst('2026-12-28T18:00:00'))
  })

  it('오늘 저녁 18시가 지났으면 "오늘 저녁까지"는 고를 수 없다', () => {
    const evening = kst('2026-12-25T19:00:00')
    expect(quickAwayUntil('tonight', evening)).toBeNull()
    expect(resolveAway({ kind: 'quick', option: 'tonight' }, null, evening)).toHaveProperty('problem')
    expect(quickAwayUntil('tomorrow', evening)).toEqual(kst('2026-12-26T18:00:00'))
  })

  it('그대로 둔 끝 시각이 그사이 지났으면 부재 없음이다', () => {
    const current = kst('2026-12-25T10:00:00')
    expect(resolveAway({ kind: 'keep' }, current, NOW)).toEqual({ at: null })
    expect(resolveAway({ kind: 'none' }, current, NOW)).toEqual({ at: null })
  })

  it('날짜 고르기는 "2026-12-30 18:00"(한국 시간) 꼴만 받는다', () => {
    expect(resolveAway({ kind: 'custom', text: '2026-12-30 18:00' }, null, NOW)).toEqual({
      at: kst('2026-12-30T18:00:00'),
    })
    expect(resolveAway({ kind: 'custom', text: '12/30' }, null, NOW)).toHaveProperty('problem')
  })
})

describe('표시', () => {
  it('외출·부재 끝을 요일과 함께 한국 시간으로 쓴다', () => {
    expect(formatAwayUntil('2026-12-28T09:00:00Z')).toBe('12.28(월) 18:00까지')
  })

  it('주무시는 시간을 "23:00 ~ 06:30"으로 쓴다', () => {
    expect(describeNight(stored())).toBe('23:00 ~ 06:30')
    expect(describeNight(defaultSettings(HOUSEHOLD))).toBe('22:00 ~ 07:00')
  })

  it('지난 부재 끝 시각은 부재 중이 아니다', () => {
    expect(isAway(stored({ away_until: '2026-12-28T09:00:00Z' }), NOW)).toBe(true)
    expect(isAway(stored({ away_until: '2026-12-24T09:00:00Z' }), NOW)).toBe(false)
  })

  it('바꾼 사람·시각을 처리 기록과 같은 이름 규칙으로 쓴다', () => {
    expect(changeNote(stored(), guardian2)).toBe('보호자2가 12.25 10:05에 바꿈')
    expect(changeNote(stored(), null)).toBe('이전 구성원이 12.25 10:05에 바꿈')
    expect(changeNote(stored({ updated_by: null }), null)).toBe('삭제된 사용자가 12.25 10:05에 바꿈')
    expect(
      changeNote(stored({ updated_by: 'staff-1' }), { id: 'staff-1', role: 'staff', display_name: null }),
    ).toBe('담당자가 12.25 10:05에 바꿈')
    expect(changeNote(defaultSettings(HOUSEHOLD), null)).toBeNull()
  })

  it('대화상자의 처음 값은 지금 값이고, 지난 부재는 비운다', () => {
    expect(draftFrom(stored({ away_until: '2026-12-24T09:00:00Z' }), NOW)).toEqual({
      nightFromMin: 23 * 60,
      nightToMin: 6 * 60 + 30,
      idleLimitMin: 480,
      awayUntil: null,
    })
    expect(draftFrom(stored({ away_until: '2026-12-28T09:00:00Z' }), NOW).awayUntil).toEqual(
      new Date('2026-12-28T09:00:00Z'),
    )
  })
})
