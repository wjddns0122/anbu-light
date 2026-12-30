import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'
import type { HouseholdSettingsRow } from '../data/db.ts'
import LifeSettingsDialog from './LifeSettingsDialog.tsx'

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

function renderDialog(settings: HouseholdSettingsRow = storedRow, error: string | null = null) {
  const onSave = vi.fn()
  const onClose = vi.fn()
  render(
    <LifeSettingsDialog
      open
      alias="중계동 B"
      settings={settings}
      now={NOW}
      saving={false}
      error={error}
      onClose={onClose}
      onSave={onSave}
    />,
  )
  return { onSave, onClose }
}

const save = () => fireEvent.click(screen.getByRole('button', { name: '저장' }))

beforeAll(() => {
  // jsdom에 모달 대화상자가 없을 때를 대비해 열림 표시만 흉내 낸다.
  if (typeof HTMLDialogElement.prototype.showModal !== 'function') {
    HTMLDialogElement.prototype.showModal = function showModal(this: HTMLDialogElement) {
      this.setAttribute('open', '')
    }
  }
  if (typeof HTMLDialogElement.prototype.close !== 'function') {
    HTMLDialogElement.prototype.close = function close(this: HTMLDialogElement) {
      this.removeAttribute('open')
    }
  }
})

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] })
  vi.setSystemTime(NOW)
})

afterEach(() => {
  cleanup()
  vi.useRealTimers()
})

describe('생활 시간 바꾸기', () => {
  it('지금 값에서 시작한다', () => {
    renderDialog()
    expect((screen.getByRole('combobox', { name: '주무시기 시작 시' }) as HTMLSelectElement).value).toBe('23')
    expect((screen.getByRole('combobox', { name: '일어나시는 시간 분' }) as HTMLSelectElement).value).toBe(
      '30',
    )
    expect(screen.getByRole('button', { name: '8시간' }).getAttribute('aria-pressed')).toBe('true')
    expect(screen.getByText('부재 없음 · 집에 계심')).toBeTruthy()
    // 분은 10분 단위만 고를 수 있다.
    const minutes = screen.getByRole('combobox', { name: '주무시기 시작 분' })
    expect([...(minutes as HTMLSelectElement).options].map((option) => option.value)).toEqual([
      '0',
      '10',
      '20',
      '30',
      '40',
      '50',
    ])
  })

  it('주무시는 시간이 3시간보다 짧으면 저장하지 않고 까닭을 보인다', () => {
    const { onSave } = renderDialog()
    // 23:00 ~ 00:30 (1시간 30분)
    fireEvent.change(screen.getByRole('combobox', { name: '일어나시는 시간 시' }), {
      target: { value: '0' },
    })
    save()
    expect(screen.getByRole('alert').textContent).toContain('3시간 이상')
    expect(onSave).not.toHaveBeenCalled()
  })

  it('14시간을 넘기면 저장하지 않는다', () => {
    const { onSave } = renderDialog()
    // 15:00 ~ 06:30 (15시간 30분)
    fireEvent.change(screen.getByRole('combobox', { name: '주무시기 시작 시' }), {
      target: { value: '15' },
    })
    save()
    expect(screen.getByRole('alert').textContent).toContain('14시간을 넘을 수 없어요')
    expect(onSave).not.toHaveBeenCalled()
  })

  it('주무시는 시간 12시간 이상에 확인 12시간이면 저장하지 않고, 줄이면 저장한다', () => {
    const { onSave } = renderDialog()
    // 18:00 ~ 06:30 (12시간 30분)
    fireEvent.change(screen.getByRole('combobox', { name: '주무시기 시작 시' }), {
      target: { value: '18' },
    })
    fireEvent.click(screen.getByRole('button', { name: '12시간' }))
    save()
    expect(screen.getByRole('alert').textContent).toContain('깨어 계신 동안 여쭤보지 못해요')
    expect(onSave).not.toHaveBeenCalled()

    fireEvent.click(screen.getByRole('button', { name: '8시간' }))
    save()
    expect(onSave).toHaveBeenCalledWith(expect.objectContaining({ nightFrom: '18:00', idleLimitMin: 480 }))
  })

  it('빠른 선택 "3일"과 확인 시작 6시간을 서버 함수 값으로 보낸다', () => {
    const { onSave } = renderDialog()
    fireEvent.click(screen.getByRole('button', { name: '6시간' }))
    fireEvent.click(screen.getByRole('button', { name: '3일' }))
    expect(screen.getByText('12.28(월) 18:00까지 확인을 쉬어요')).toBeTruthy()
    save()
    expect(onSave).toHaveBeenCalledWith({
      householdId: HOUSEHOLD,
      nightFrom: '23:00',
      nightTo: '06:30',
      idleLimitMin: 360,
      awayUntil: '2026-12-28T09:00:00.000Z',
    })
  })

  it('부재 중인 가구는 "부재 끝내기"로 부재를 없앤다', () => {
    const { onSave } = renderDialog({ ...storedRow, away_until: '2026-12-28T09:00:00Z' })
    expect(screen.getByText('12.28(월) 18:00까지 확인을 쉬어요')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: '부재 끝내기' }))
    expect(screen.getByText('부재 없음 · 집에 계심')).toBeTruthy()
    save()
    expect(onSave).toHaveBeenCalledWith(expect.objectContaining({ awayUntil: null }))
  })

  it('부재 중인 가구를 그대로 저장하면 끝 시각을 바꾸지 않는다', () => {
    const { onSave } = renderDialog({ ...storedRow, away_until: '2026-12-28T09:00:00Z' })
    save()
    expect(onSave).toHaveBeenCalledWith(
      expect.objectContaining({ awayUntil: '2026-12-28T09:00:00.000Z' }),
    )
  })

  it('날짜 고르기는 30일 안만 받는다', () => {
    const { onSave } = renderDialog()
    fireEvent.click(screen.getByRole('button', { name: '날짜 고르기' }))
    const input = screen.getByRole('textbox', { name: '끝 날짜·시각 (한국 시간)' }) as HTMLInputElement
    // 처음 값은 내일 저녁 18시다.
    expect(input.value).toBe('2026-12-26 18:00')
    fireEvent.change(input, { target: { value: '2027-02-01 18:00' } })
    save()
    expect(screen.getByRole('alert').textContent).toContain('30일')
    expect(onSave).not.toHaveBeenCalled()

    fireEvent.change(input, { target: { value: '2027-01-02 09:30' } })
    save()
    expect(onSave).toHaveBeenCalledWith(
      expect.objectContaining({ awayUntil: '2027-01-02T00:30:00.000Z' }),
    )
  })

  it('저장에 실패하면 서버가 준 까닭을 보인다', () => {
    renderDialog(storedRow, '이 가구를 맡은 담당자만 생활 시간을 바꿀 수 있어요.')
    expect(screen.getByRole('alert').textContent).toContain('이 가구를 맡은 담당자만')
  })
})
