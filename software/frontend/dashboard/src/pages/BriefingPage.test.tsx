import { QueryClientProvider } from '@tanstack/react-query'
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  AiError,
  CALL_119,
  QUESTION_PRIVACY,
  type BriefingResult,
  type ChatResult,
} from '../data/ai.ts'
import { data } from '../data/api.ts'
import { AuthContext, type AuthValue } from '../data/auth-context.ts'
import { householdStatusRows } from '../data/mock/store.ts'
import { queryClient } from '../data/queries.ts'
import BriefingPage from './BriefingPage.tsx'

const HOME_1 = '00000000-0000-4000-8000-000000000001'
const HOME_2 = '00000000-0000-4000-8000-000000000002'

const COUNT_FACT = {
  id: 1,
  household_id: null,
  text: '12월 28일 14시 30분 기준, 맡은 가구 3곳 가운데 지금 확인이 필요한 집은 2곳입니다.',
}
const FACT_1 = {
  id: 5,
  household_id: HOME_1,
  text: '상계 1호: 12월 28일 5시 40분에 생긴 무응답 알림이 기관 단계이고, 아직 아무도 확인하지 않았습니다.',
}
const FACT_2 = { id: 7, household_id: HOME_2, text: '중계 2호: 비상 알림이 기관 단계입니다.' }
const AI_SENTENCE = '상계 1호는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.'

/** 요약과 notice가 모두 있는 브리핑. */
const FULL: BriefingResult = {
  kind: 'daily',
  summary: [
    { text: COUNT_FACT.text, facts: [1] },
    { text: AI_SENTENCE, facts: [5] },
  ],
  facts: [COUNT_FACT, FACT_1, FACT_2],
  notice: '위 요약에 상황을 적지 않은 집: 중계 2호 (비상, 기관 단계). 아래 사실 문장에서 확인해 주세요.',
  fallback: null,
}
/** AI가 꺼진 브리핑. */
const AI_OFF: BriefingResult = { ...FULL, summary: null, notice: null, fallback: 'no_key' }

const EMERGENCY: ChatResult = {
  intent: 'emergency',
  by: 'rule',
  answer: [
    '위급하면 지금 바로 119에 전화해 주세요. 아래는 기기가 기록한 상태입니다.',
    '상계 1호: 마지막 움직임 감지는 12월 27일 21시 10분입니다.',
    '상계 1호: 마지막 움직임 감지는 12월 27일 21시 10분입니다.',
    '상계 1호: 마지막으로 잰 실내 온도는 22.0도, 습도 41%입니다.',
  ],
  fallback: null,
}

const signOut = vi.fn<() => Promise<void>>()

function renderPage() {
  const auth: AuthValue = {
    state: { status: 'staff', member: { id: 'staff-1', role: 'staff', display_name: '담당자1' } },
    notice: null,
    sendCode: vi.fn(),
    verifyCode: vi.fn(),
    signOut,
  }
  return render(
    <QueryClientProvider client={queryClient}>
      <AuthContext value={auth}>
        <MemoryRouter>
          <BriefingPage />
        </MemoryRouter>
      </AuthContext>
    </QueryClientProvider>,
  )
}

const briefingApi = vi.spyOn(data, 'briefing')
const chatApi = vi.spyOn(data, 'chat')
const householdsApi = vi.spyOn(data, 'householdStatuses')

const input = () => screen.getByRole<HTMLInputElement>('textbox', { name: '질문' })
const type = (value: string) => fireEvent.change(input(), { target: { value } })
const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }))

beforeEach(() => {
  briefingApi.mockReset().mockResolvedValue(FULL)
  chatApi.mockReset().mockResolvedValue(EMERGENCY)
  householdsApi.mockReset().mockResolvedValue(householdStatusRows())
  signOut.mockReset().mockResolvedValue(undefined)
})

afterEach(() => {
  fireEvent(window, new Event('online'))
  cleanup()
  queryClient.clear()
  vi.useRealTimers()
})

describe('브리핑', () => {
  it('규칙 1: 요약이 있어도 사실 문장을 접지 않고 모두 보이고, 집이 정해진 문장에 가구 상세 링크를 단다', async () => {
    const { container } = renderPage()
    await screen.findByText(AI_SENTENCE)
    const facts = screen.getAllByRole('listitem')
    expect(facts.map((item) => item.querySelector('p')?.textContent)).toEqual(
      FULL.facts.map((fact) => fact.text),
    )
    expect(container.querySelector('details, [hidden], [aria-expanded]')).toBeNull()
    expect(within(facts[0]).queryByRole('link')).toBeNull()
    const link = within(facts[1]).getByRole('link', { name: '가구 상세: 상계 1호' })
    expect(link.getAttribute('href')).toBe(`/households/${HOME_1}`)
  })

  it('규칙 2: notice를 요약과 같은 칸에서, 사실 문장보다 먼저 보인다', async () => {
    renderPage()
    const notice = await screen.findByText(FULL.notice as string)
    expect(notice.parentElement?.contains(screen.getByText(AI_SENTENCE))).toBe(true)
    const heading = screen.getByRole('heading', { name: '사실 문장' })
    expect(notice.compareDocumentPosition(heading) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
  })

  it('규칙 3: 집이 정해진 사실을 가리키는 요약에만 "AI가 쓴 요약"을 붙인다', async () => {
    renderPage()
    expect(await screen.findByText('AI가 쓴 요약')).toBeTruthy()
    cleanup()
    queryClient.clear()

    briefingApi.mockResolvedValue({ ...FULL, summary: [{ text: COUNT_FACT.text, facts: [1] }], notice: null })
    renderPage()
    expect(await screen.findByRole('heading', { name: '요약' })).toBeTruthy()
    expect(screen.queryByText('AI가 쓴 요약')).toBeNull()
  })

  it('AI가 꺼져 있으면 요약 칸 없이 사실 문장만 보이고, 오류나 까닭을 보이지 않는다', async () => {
    briefingApi.mockResolvedValue(AI_OFF)
    const { container } = renderPage()
    expect(await screen.findByText(FACT_1.text)).toBeTruthy()
    expect(screen.queryByRole('heading', { name: '요약' })).toBeNull()
    expect(screen.queryByText('AI가 쓴 요약')).toBeNull()
    expect(screen.queryByRole('alert')).toBeNull()
    expect(container.textContent).not.toMatch(/no_key|AI를|못했/)
  })

  it('규칙 7: 받은 글을 문자로만 넣는다', async () => {
    const text = '상계 1호: <img src=x onerror=alert(1)>'
    briefingApi.mockResolvedValue({ ...AI_OFF, facts: [{ ...FACT_1, text }] })
    const { container } = renderPage()
    expect(await screen.findByText(text)).toBeTruthy()
    expect(container.querySelector('img')).toBeNull()
  })

  it('규칙 8: 저절로 다시 부르지 않고, 새로 고침을 누르면 부른다. 기다리는 동안 알린다', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    renderPage()
    expect(screen.getByText(/오늘 브리핑을 불러오는 중이에요/)).toBeTruthy()
    await screen.findByText(AI_SENTENCE)
    await act(() => vi.advanceTimersByTimeAsync(10 * 60 * 1000))
    fireEvent(window, new Event('visibilitychange'))
    fireEvent(window, new Event('online'))
    await act(() => vi.advanceTimersByTimeAsync(1000))
    expect(briefingApi).toHaveBeenCalledTimes(1)
    press('새로 고침')
    await waitFor(() => expect(briefingApi).toHaveBeenCalledTimes(2))
  })

  it('화면을 다시 열면 새로 부르고, 오늘과 주간을 오갈 때는 읽어 둔 것을 쓴다', async () => {
    renderPage()
    await screen.findByText(AI_SENTENCE)
    press('주간')
    await waitFor(() => expect(briefingApi).toHaveBeenLastCalledWith('weekly'))
    await screen.findByText(/주간 브리핑을 불러왔어요/)
    press('오늘')
    await screen.findByText(/오늘 브리핑을 불러왔어요/)
    expect(briefingApi).toHaveBeenCalledTimes(2)
    cleanup()
    renderPage()
    await waitFor(() => expect(briefingApi).toHaveBeenCalledTimes(3))
  })

  it.each(['unavailable', 'internal', 'network', 'method_not_allowed', 'WORKER_LIMIT'])(
    '규칙 6: %s 오류는 "불러오지 못했어요"와 다시 시도를 보이고, 0건이나 이상 없음으로 읽히지 않는다',
    async (code) => {
      briefingApi.mockRejectedValue(new AiError(code))
      renderPage()
      const alert = await screen.findByRole('alert')
      expect(alert.textContent).toContain('불러오지 못했어요')
      expect(document.body.textContent).not.toMatch(/0건|0곳|없습니다|이상 없|불러왔어요/)
      expect(screen.queryByRole('heading', { name: '사실 문장' })).toBeNull()
      // 저절로 다시 시도하지 않는다.
      expect(briefingApi).toHaveBeenCalledTimes(1)
      briefingApi.mockResolvedValue(FULL)
      fireEvent.click(within(alert).getByRole('button', { name: '다시 시도' }))
      expect(await screen.findByText(AI_SENTENCE)).toBeTruthy()
    },
  )

  it('새로 고침에 실패하면 앞의 내용이 언제 것인지 밝힌다', async () => {
    renderPage()
    await screen.findByText(AI_SENTENCE)
    briefingApi.mockRejectedValue(new AiError('network'))
    press('새로 고침')
    expect((await screen.findByRole('alert')).textContent).toMatch(/불러오지 못했어요.*에 읽은 내용이에요/)
    expect(screen.getByText(FACT_1.text)).toBeTruthy()
  })

  it('오프라인이면 멈춰 있지 않고 오류와 다시 시도를 보인다', async () => {
    renderPage()
    await screen.findByText(AI_SENTENCE)
    briefingApi.mockRejectedValue(new AiError('network'))
    fireEvent(window, new Event('offline'))
    press('주간')
    const alert = await screen.findByRole('alert')
    expect(within(alert).getByRole('button', { name: '다시 시도' })).toBeTruthy()
    expect(document.body.textContent).not.toMatch(/불러왔어요|null/)
  })

  it('다시 시도를 누르면 초점을 새로 고침으로 옮긴다', async () => {
    briefingApi.mockRejectedValueOnce(new AiError('network'))
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: '다시 시도' }))
    expect(document.activeElement).toBe(screen.getByRole('button', { name: '새로 고침' }))
    await screen.findByText(AI_SENTENCE)
  })

  it('새로 읽는 동안 보이는 앞의 내용이 언제 것인지 밝힌다', async () => {
    renderPage()
    await screen.findByText(AI_SENTENCE)
    briefingApi.mockReturnValue(new Promise(() => undefined))
    press('새로 고침')
    expect(await screen.findByText(/불러오는 중이에요.*아래는 .+에 읽은 내용이에요/)).toBeTruthy()
    expect(screen.getByText(FACT_1.text)).toBeTruthy()
  })

  it('맡은 가구가 없으면 사실 문장 위에서 배정을 확인하게 한다', async () => {
    householdsApi.mockResolvedValue([])
    briefingApi.mockResolvedValue({ ...AI_OFF, facts: [COUNT_FACT] })
    renderPage()
    const note = await screen.findByText('지금 맡은 집이 없습니다. 배정을 확인해 주세요.')
    const fact = screen.getByText(COUNT_FACT.text)
    expect(note.compareDocumentPosition(fact) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
  })

  it('unauthorized면 다시 로그인하게 한다', async () => {
    briefingApi.mockRejectedValue(new AiError('unauthorized'))
    renderPage()
    expect((await screen.findByRole('alert')).textContent).toContain('다시 로그인해 주세요')
    press('다시 로그인')
    expect(signOut).toHaveBeenCalledTimes(1)
  })

  it('not_staff면 브리핑과 채팅을 모두 숨긴다', async () => {
    briefingApi.mockRejectedValue(new AiError('not_staff'))
    renderPage()
    expect((await screen.findByRole('alert')).textContent).toContain('담당자만')
    expect(screen.queryByRole('heading', { name: '브리핑' })).toBeNull()
    expect(screen.queryByRole('textbox')).toBeNull()
  })
})

describe('채팅', () => {
  it('규칙 4: 입력 칸 옆에 이름·이야기를 쓰지 말라고 적고 입력 칸에 이어 준다', () => {
    renderPage()
    expect(QUESTION_PRIVACY).toBe(
      '어르신의 이름, 전화번호, 주소를 쓰지 마세요. 실제 어르신의 이야기를 적지 마세요. 집은 별칭으로 적어 주세요.',
    )
    const note = screen.getByText(QUESTION_PRIVACY)
    expect(input().getAttribute('aria-describedby')?.split(' ')).toContain(note.id)
  })

  it('규칙 5: 답을 순서대로 빠짐없이 보이고, 화면 읽기 프로그램에 알린다', async () => {
    renderPage()
    type('  쓰러지신 것 같아요 ')
    press('묻기')
    const guide = await screen.findByText(EMERGENCY.answer[0])
    expect([...(guide.parentElement?.children ?? [])].map((line) => line.textContent)).toEqual(
      EMERGENCY.answer,
    )
    expect(guide.closest('[aria-live="polite"]')).toBeTruthy()
    expect(chatApi.mock.calls).toEqual([['쓰러지신 것 같아요']])
    expect(input().value).toBe('')
  })

  it('규칙 5: 119 안내는 묻기 전에도, 답이 온 뒤에도, 오류일 때도 있다', async () => {
    renderPage()
    expect(screen.getByText(CALL_119)).toBeTruthy()
    chatApi.mockRejectedValue(new AiError('unavailable'))
    press('지금 확인이 필요한 집은?')
    expect(await screen.findByText(`불러오지 못했어요. 잠시 뒤에 다시 시도해 주세요. ${CALL_119}`)).toBeTruthy()
    expect(screen.getByText(CALL_119)).toBeTruthy()
  })

  it('다섯 가지 질문을 누르면 바로 묻고, 가구 질문은 담당 가구의 별칭으로 만든다', async () => {
    const [first, second] = householdStatusRows()
    renderPage()
    await screen.findByRole('button', { name: `${first.alias}의 지금 상태는?` })
    fireEvent.change(screen.getByRole('combobox', { name: '가구 고르기' }), {
      target: { value: second.household_id },
    })
    const questions = [
      '지금 확인이 필요한 집은?',
      '이번 주 알림을 정리해 줘',
      '방문 결과가 아직 없는 집은?',
      `${second.alias}의 지금 상태는?`,
      `${second.alias}의 최근 활동은?`,
    ]
    for (const [index, question] of questions.entries()) {
      press(question)
      await waitFor(() => expect(screen.getAllByText(EMERGENCY.answer[0])).toHaveLength(index + 1))
    }
    // 질문 하나씩만 보낸다. 앞 대화는 보내지 않는다.
    expect(chatApi.mock.calls).toEqual(questions.map((question) => [question]))
  })

  it('답을 받은 시각을 함께 보인다', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true, now: new Date('2026-12-28T14:30:05+09:00') })
    renderPage()
    press('지금 확인이 필요한 집은?')
    await screen.findByText(EMERGENCY.answer[0])
    expect(screen.getByText(/^14:30:\d\d 기준$/)).toBeTruthy()
    // 날이 바뀌면 날짜까지 보인다.
    await act(() => vi.advanceTimersByTimeAsync(10 * 60 * 60 * 1000))
    expect(screen.getByText('12.28 14:30 기준')).toBeTruthy()
  })

  it('목록의 순서가 바뀌어도 고른 가구가 그대로이고, 목록에서 빠지면 다시 고르게 한다', async () => {
    const rows = householdStatusRows()
    householdsApi.mockResolvedValue(rows)
    renderPage()
    const button = await screen.findByRole('button', { name: `${rows[0].alias}의 지금 상태는?` })
    button.focus()
    act(() => void queryClient.setQueryData(['household-status'], rows.toReversed()))
    await waitFor(() => expect(screen.getAllByRole('option')[0].textContent).toBe(rows.at(-1)?.alias))
    expect(document.activeElement).toBe(button)
    expect(button.textContent).toBe(`${rows[0].alias}의 지금 상태는?`)

    act(() => void queryClient.setQueryData(['household-status'], rows.slice(1)))
    expect(await screen.findByRole('option', { name: '가구를 골라 주세요' })).toBeTruthy()
    expect(screen.queryByRole('button', { name: /의 (지금 상태|최근 활동)은?는?\?$/ })).toBeNull()
  })

  it('오프라인에서 물으면 오류와 119를 보이고, 화면을 떠난 뒤 연결이 돌아와도 다시 묻지 않는다', async () => {
    chatApi.mockRejectedValue(new AiError('network'))
    renderPage()
    fireEvent(window, new Event('offline'))
    press('지금 확인이 필요한 집은?')
    expect(await screen.findByText(`불러오지 못했어요. 잠시 뒤에 다시 시도해 주세요. ${CALL_119}`)).toBeTruthy()
    cleanup()
    fireEvent(window, new Event('online'))
    await act(() => new Promise((resolve) => setTimeout(resolve, 50)))
    expect(chatApi).toHaveBeenCalledTimes(1)
  })

  it('기다리는 동안에는 또 묻지 않는다', async () => {
    let finish: (result: ChatResult) => void = () => undefined
    chatApi.mockReturnValue(new Promise((resolve) => (finish = resolve)))
    renderPage()
    press('지금 확인이 필요한 집은?')
    expect(screen.getByText('답을 찾는 중이에요…')).toBeTruthy()
    type('다른 질문')
    press('묻기')
    press('이번 주 알림을 정리해 줘')
    await waitFor(() => expect(chatApi).toHaveBeenCalledTimes(1))
    expect(input().value).toBe('다른 질문')
    await act(async () => finish(EMERGENCY))
    expect(await screen.findByText(EMERGENCY.answer[0])).toBeTruthy()
  })

  it('앞뒤 빈칸을 뺀 200자까지 보내고, 넘거나 비었으면 보내지 않는다', async () => {
    renderPage()
    press('묻기')
    type('가'.repeat(201))
    expect(screen.getByRole('alert').textContent).toContain('200자까지')
    expect(input().getAttribute('aria-invalid')).toBe('true')
    press('묻기')
    expect(chatApi).not.toHaveBeenCalled()
    type(` ${'가'.repeat(200)} `)
    expect(screen.queryByRole('alert')).toBeNull()
    press('묻기')
    await waitFor(() => expect(chatApi).toHaveBeenCalledWith('가'.repeat(200)))
  })

  it.each(['unavailable', 'internal', 'network', 'method_not_allowed', 'invalid_body', 'WORKER_LIMIT'])(
    '%s 오류는 저절로 다시 묻지 않고, 다시 시도를 누르면 같은 질문을 다시 묻는다',
    async (code) => {
      chatApi.mockRejectedValueOnce(new AiError(code))
      renderPage()
      press('지금 확인이 필요한 집은?')
      const retry = await screen.findByRole('button', { name: '다시 시도' })
      expect(chatApi).toHaveBeenCalledTimes(1)
      expect(retry.parentElement?.textContent).not.toMatch(/0건|0곳|없습니다|이상 없/)
      fireEvent.click(retry)
      expect(await screen.findByText(EMERGENCY.answer[0])).toBeTruthy()
      expect(chatApi.mock.calls).toEqual([['지금 확인이 필요한 집은?'], ['지금 확인이 필요한 집은?']])
      expect(document.activeElement).toBe(input())
    },
  )

  it('question_too_long이면 줄이라고 하고 같은 질문을 다시 묻게 하지 않는다', async () => {
    chatApi.mockRejectedValue(new AiError('question_too_long'))
    renderPage()
    press('지금 확인이 필요한 집은?')
    expect(await screen.findByText(/질문은 200자까지 쓸 수 있어요/)).toBeTruthy()
    expect(screen.queryByRole('button', { name: '다시 시도' })).toBeNull()
  })

  it('unauthorized면 다시 로그인하게 하고, 로그아웃하지 못하면 그렇다고 알린다', async () => {
    chatApi.mockRejectedValue(new AiError('unauthorized'))
    signOut.mockRejectedValue(new AiError('network'))
    renderPage()
    press('지금 확인이 필요한 집은?')
    fireEvent.click(await screen.findByRole('button', { name: '다시 로그인' }))
    expect(await screen.findByText(/불러오지 못했어요/)).toBeTruthy()
  })

  it('not_staff면 브리핑과 채팅을 모두 숨긴다', async () => {
    chatApi.mockRejectedValue(new AiError('not_staff'))
    renderPage()
    await screen.findByText(AI_SENTENCE)
    press('지금 확인이 필요한 집은?')
    await waitFor(() => expect(screen.queryByRole('textbox')).toBeNull())
    expect(screen.queryByText(AI_SENTENCE)).toBeNull()
  })

  it('화면을 떠나면 주고받은 것이 남지 않는다', async () => {
    renderPage()
    press('지금 확인이 필요한 집은?')
    await screen.findByText(EMERGENCY.answer[0])
    cleanup()
    renderPage()
    expect(screen.queryByText(EMERGENCY.answer[0])).toBeNull()
    await waitFor(() => expect(queryClient.getMutationCache().getAll()).toHaveLength(0))
  })

  it('가구 목록을 읽지 못하면 배정이 없는 것처럼 보이지 않는다', async () => {
    householdsApi.mockRejectedValue(new Error('down'))
    renderPage()
    expect(await screen.findByText(/가구 목록을 읽지 못했어요/, {}, { timeout: 3000 })).toBeTruthy()
    expect(screen.queryByText(/배정된 가구가 없어요/)).toBeNull()
  })
})
