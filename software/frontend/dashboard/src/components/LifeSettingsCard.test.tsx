import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { HouseholdSettingsRow } from '../data/db.ts'
import { defaultSettings } from '../data/life-settings.ts'
import LifeSettingsCard, { type LifeSettingsState } from './LifeSettingsCard.tsx'

const HOUSEHOLD = '00000000-0000-4000-8000-00000000000b'
/** 2026-12-25(금) 10:05 한국 시간. */
const NOW = new Date('2026-12-25T10:05:00+09:00')

const storedRow: HouseholdSettingsRow = {
  household_id: HOUSEHOLD,
  night_from: '23:00:00',
  night_to: '06:30:00',
  idle_limit_min: 480,
  away_until: null,
  updated_at: '2026-12-25T01:05:00Z',
  updated_by: 'guardian-2',
}

function renderCard(state: LifeSettingsState, saved = false) {
  const onEdit = vi.fn()
  const onRetry = vi.fn()
  render(
    <LifeSettingsCard
      householdId={HOUSEHOLD}
      state={state}
      now={NOW}
      saved={saved}
      onEdit={onEdit}
      onRetry={onRetry}
    />,
  )
  return { onEdit, onRetry, edit: screen.getByRole('button', { name: '바꾸기' }) }
}

afterEach(cleanup)

describe('생활 시간 카드', () => {
  it('아무도 바꾸지 않은 가구는 기본값과 "기본값이에요"를 보이고 바꿀 수 있다', () => {
    const { edit, onEdit } = renderCard({
      kind: 'ready',
      settings: defaultSettings(HOUSEHOLD),
      editor: null,
    })
    expect(screen.getByText('기본값이에요 · 아직 아무도 바꾸지 않았어요')).toBeTruthy()
    expect(screen.getByText('22:00 ~ 07:00')).toBeTruthy()
    expect(screen.getByText('8시간')).toBeTruthy()
    expect(screen.getByText('집에 계심')).toBeTruthy()
    expect((edit as HTMLButtonElement).disabled).toBe(false)
    fireEvent.click(edit)
    expect(onEdit).toHaveBeenCalledTimes(1)
  })

  it('저장된 값은 바꾼 사람·시각과 함께 보인다 (Figma 생활 시간 카드)', () => {
    renderCard({
      kind: 'ready',
      settings: storedRow,
      editor: { id: 'guardian-2', role: 'guardian', display_name: '보호자2' },
    })
    expect(
      screen.getByText('보호자2가 12.25 10:05에 바꿈 · 기기는 다음 전송 때 받아요'),
    ).toBeTruthy()
    expect(screen.getByText('23:00 ~ 06:30')).toBeTruthy()
    expect(screen.getByText('이때는 확인을 쉬고 기기 불을 꺼요')).toBeTruthy()
    expect(screen.getByText('낮에 움직임이 이만큼 없으면 여쭤봐요')).toBeTruthy()
  })

  it('외출·부재 중이면 끝 시각을 파란 글자로, 비상은 그대로라고 보인다', () => {
    renderCard({
      kind: 'ready',
      settings: { ...storedRow, idle_limit_min: 360, away_until: '2026-12-28T09:00:00Z' },
      editor: { id: 'guardian-2', role: 'guardian', display_name: '보호자2' },
    })
    const until = screen.getByText('12.28(월) 18:00까지')
    expect(until.className).toContain('life-tile-value--away')
    expect(screen.getByText('확인·끊김 알림을 쉬어요 · 비상은 그대로')).toBeTruthy()
    expect(screen.getByText('6시간')).toBeTruthy()
  })

  it('끝 시각이 지난 부재는 집에 계신 것으로 보인다', () => {
    renderCard({
      kind: 'ready',
      settings: { ...storedRow, away_until: '2026-12-24T09:00:00Z' },
      editor: null,
    })
    expect(screen.getByText('집에 계심')).toBeTruthy()
    expect(screen.queryByText(/까지$/)).toBeNull()
  })

  it('서버에 아직 생활 시간 기능이 없으면 기본값을 읽기만 하고 "준비 중"을 알린다', () => {
    const { edit } = renderCard({ kind: 'not_ready' })
    expect(screen.getByText('기본값 · 서버에 아직 생활 시간 기능이 없어요')).toBeTruthy()
    expect(screen.getByRole('note').textContent).toContain('아직 준비 중이에요')
    expect(screen.getByText('22:00 ~ 07:00')).toBeTruthy()
    expect(screen.getByText('8시간')).toBeTruthy()
    expect((edit as HTMLButtonElement).disabled).toBe(true)
  })

  it('불러오는 중에는 값을 보이지 않고 바꿀 수 없다', () => {
    const { edit } = renderCard({ kind: 'loading' })
    expect(screen.getByRole('status').textContent).toContain('불러오는 중')
    expect(screen.queryByText('주무시는 시간')).toBeNull()
    expect((edit as HTMLButtonElement).disabled).toBe(true)
  })

  it('읽지 못했으면 까닭과 다시 시도를 보인다 (기본값으로 속이지 않는다)', () => {
    const { onRetry, edit } = renderCard({
      kind: 'error',
      message: '서버에 연결하지 못했어요.',
    })
    expect(screen.getByRole('alert').textContent).toContain('서버에 연결하지 못했어요.')
    expect(screen.queryByText('22:00 ~ 07:00')).toBeNull()
    expect((edit as HTMLButtonElement).disabled).toBe(true)
    fireEvent.click(screen.getByRole('button', { name: '다시 시도' }))
    expect(onRetry).toHaveBeenCalledTimes(1)
  })

  it('저장한 뒤에는 기기가 다음 전송 때 받는다고 알린다', () => {
    renderCard({ kind: 'ready', settings: storedRow, editor: null }, true)
    expect(screen.getByRole('status').textContent).toBe(
      '생활 시간을 저장했어요. 기기는 다음 전송 때 받아요.',
    )
  })
})
