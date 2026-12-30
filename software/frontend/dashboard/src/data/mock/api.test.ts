import { describe, expect, it } from 'vitest'
import { SETTINGS_RPC_MESSAGES } from '../errors.ts'
import { createMockData } from './api.ts'
import { MOCK_STAFF_ID } from './store.ts'

// 예시 자료의 가구 (store.ts): 중계동 B는 생활 시간을 바꿨고, 공릉동 D는 기본값이다.
const HOUSEHOLD_B = '00000000-0000-4000-8000-00000000000b'
const HOUSEHOLD_D = '00000000-0000-4000-8000-00000000000d'
const HOUR_MS = 60 * 60 * 1000

describe('예시 자료의 생활 시간', () => {
  const data = createMockData()

  it('바꾼 가구는 그 값과 바꾼 사람을, 나머지는 기본값을 준다', async () => {
    await expect(data.householdSettings(HOUSEHOLD_B)).resolves.toMatchObject({
      ready: true,
      settings: { night_from: '23:00:00', night_to: '06:30:00' },
      editor: { display_name: '보호자2' },
    })
    await expect(data.householdSettings(HOUSEHOLD_D)).resolves.toMatchObject({
      ready: true,
      settings: { night_from: '22:00', night_to: '07:00', idle_limit_min: 480, updated_at: null },
      editor: null,
    })
  })

  it('서버 함수처럼 규칙 밖의 값은 invalid_input으로 막는다', async () => {
    await expect(
      data.updateHouseholdSettings({
        householdId: HOUSEHOLD_D,
        nightFrom: '23:00',
        nightTo: '00:30',
        idleLimitMin: 480,
        awayUntil: null,
      }),
    ).rejects.toThrow(SETTINGS_RPC_MESSAGES.invalid_input)
    await expect(
      data.updateHouseholdSettings({
        householdId: HOUSEHOLD_D,
        nightFrom: '19:00',
        nightTo: '07:00',
        idleLimitMin: 720,
        awayUntil: null,
      }),
    ).rejects.toThrow(SETTINGS_RPC_MESSAGES.invalid_input)
  })

  it('지난 부재 끝 시각은 부재 없음으로 저장하고, 바꾼 사람은 로그인한 담당자다', async () => {
    await data.updateHouseholdSettings({
      householdId: HOUSEHOLD_D,
      nightFrom: '21:30',
      nightTo: '06:00',
      idleLimitMin: 720,
      awayUntil: new Date(Date.now() - HOUR_MS).toISOString(),
    })
    await expect(data.householdSettings(HOUSEHOLD_D)).resolves.toMatchObject({
      ready: true,
      settings: {
        night_from: '21:30:00',
        night_to: '06:00:00',
        idle_limit_min: 720,
        away_until: null,
        updated_by: MOCK_STAFF_ID,
      },
      editor: { display_name: '담당자1' },
    })
  })
})
