import type { SupabaseClient } from '@supabase/supabase-js'
import { describe, expect, it } from 'vitest'
import { AppError, SETTINGS_RPC_MESSAGES } from './errors.ts'
import { createSupabaseData } from './supabase-api.ts'

const HOUSEHOLD = '00000000-0000-4000-8000-00000000000b'

type Result = { data: unknown; error: { code?: string; message?: string } | null }

const MISSING: Result = { data: null, error: { code: 'PGRST205', message: 'not in schema cache' } }

/** 생활 시간 조회·저장에 쓰는 만큼만 흉내 낸 Supabase. 표마다 돌려줄 결과를 정한다. */
function fakeClient(tables: Record<string, Result>, rpcResult: Result = { data: {}, error: null }) {
  const reads: { table: string; filters: [string, unknown][] }[] = []
  const rpcs: { fn: string; args: unknown }[] = []
  const client = {
    from(table: string) {
      const filters: [string, unknown][] = []
      reads.push({ table, filters })
      const builder = {
        select: () => builder,
        eq: (column: string, value: unknown) => {
          filters.push([column, value])
          return builder
        },
        maybeSingle: () => Promise.resolve(tables[table] ?? MISSING),
      }
      return builder
    },
    rpc(fn: string, args: unknown) {
      rpcs.push({ fn, args })
      return Promise.resolve(rpcResult)
    },
  }
  return { data: createSupabaseData(client as unknown as SupabaseClient), reads, rpcs }
}

describe('생활 시간 읽기 (서버가 아직 준비되지 않았을 때 포함)', () => {
  it('기본값 뷰도 표도 없으면 준비 전으로 알린다 (오류를 내지 않는다)', async () => {
    const { data, reads } = fakeClient({})
    await expect(data.householdSettings(HOUSEHOLD)).resolves.toEqual({ ready: false })
    expect(reads.map((read) => read.table)).toEqual([
      'household_settings_effective',
      'household_settings',
    ])
  })

  it('뷰가 없고 표에 행이 없으면 기본값이다', async () => {
    const { data, reads } = fakeClient({ household_settings: { data: null, error: null } })
    await expect(data.householdSettings(HOUSEHOLD)).resolves.toEqual({
      ready: true,
      settings: {
        household_id: HOUSEHOLD,
        night_from: '22:00',
        night_to: '07:00',
        idle_limit_min: 480,
        away_until: null,
        updated_at: null,
        updated_by: null,
      },
      editor: null,
    })
    expect(reads.at(-1)?.filters).toEqual([['household_id', HOUSEHOLD]])
    // 바꾼 사람이 없으면 구성원을 읽지 않는다.
    expect(reads.some((read) => read.table === 'members')).toBe(false)
  })

  it('뷰의 행과 바꾼 사람의 이름을 읽는다', async () => {
    const editor = { id: 'guardian-2', role: 'guardian', display_name: '보호자2' }
    const { data, reads } = fakeClient({
      household_settings_effective: {
        data: {
          household_id: HOUSEHOLD,
          night_from: '23:00:00',
          night_to: '06:30:00',
          idle_limit_min: 360,
          away_until: '2026-12-28T09:00:00+00:00',
          updated_at: '2026-12-25T01:05:00+00:00',
          updated_by: 'guardian-2',
        },
        error: null,
      },
      members: { data: editor, error: null },
    })
    const result = await data.householdSettings(HOUSEHOLD)
    expect(result).toMatchObject({
      ready: true,
      settings: { night_from: '23:00:00', idle_limit_min: 360, updated_by: 'guardian-2' },
      editor,
    })
    expect(reads.map((read) => read.table)).toEqual(['household_settings_effective', 'members'])
  })

  it('뷰에 바꾼 사람·시각 열이 없어도 기본값으로 채워 읽는다', async () => {
    const { data } = fakeClient({
      household_settings_effective: {
        data: { household_id: HOUSEHOLD, night_from: '21:30:00', night_to: '06:00:00', idle_limit_min: 720 },
        error: null,
      },
    })
    await expect(data.householdSettings(HOUSEHOLD)).resolves.toMatchObject({
      ready: true,
      settings: { night_from: '21:30:00', away_until: null, updated_at: null, updated_by: null },
      editor: null,
    })
  })

  it('없는 것이 아닌 다른 오류는 화면에 보일 글로 바꿔 던진다', async () => {
    const { data } = fakeClient({
      household_settings_effective: { data: null, error: { code: '42501', message: 'permission denied' } },
    })
    await expect(data.householdSettings(HOUSEHOLD)).rejects.toEqual(
      new AppError('생활 시간을 불러오지 못했어요.'),
    )
  })
})

describe('생활 시간 저장', () => {
  const input = {
    householdId: HOUSEHOLD,
    nightFrom: '23:00',
    nightTo: '06:30',
    idleLimitMin: 360,
    awayUntil: '2026-12-28T09:00:00.000Z',
  }

  it('서버 함수 update_household_settings에 약속한 이름으로 보낸다', async () => {
    const { data, rpcs } = fakeClient({})
    await data.updateHouseholdSettings(input)
    expect(rpcs).toEqual([
      {
        fn: 'update_household_settings',
        args: {
          p_household_id: HOUSEHOLD,
          p_night_from: '23:00',
          p_night_to: '06:30',
          p_idle_limit_min: 360,
          p_away_until: '2026-12-28T09:00:00.000Z',
        },
      },
    ])
  })

  it('오류 키 not_member·invalid_input을 생활 시간에 맞는 글로 바꾼다', async () => {
    for (const key of ['not_member', 'invalid_input']) {
      const { data } = fakeClient({}, { data: null, error: { code: 'P0001', message: key } })
      await expect(data.updateHouseholdSettings(input)).rejects.toEqual(
        new AppError(SETTINGS_RPC_MESSAGES[key]),
      )
    }
  })

  it('서버 함수가 아직 없으면 "서버에 아직 이 기능이 없어요"', async () => {
    const { data } = fakeClient({}, { data: null, error: { code: 'PGRST202', message: 'not found' } })
    await expect(data.updateHouseholdSettings(input)).rejects.toEqual(
      new AppError('서버에 아직 이 기능이 없어요. 서버가 준비되면 쓸 수 있어요.'),
    )
  })
})
