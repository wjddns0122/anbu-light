import { describe, expect, it } from 'vitest'
import { COMMON_QUESTIONS, householdQuestions, isWrittenByAi } from '../ai.ts'
import { mockBriefing, mockChat } from './ai.ts'
import { households } from './store.ts'

const ALIASES = households.map((household) => household.alias)

describe('예시 자료의 브리핑과 채팅', () => {
  it('오늘은 AI가 쓴 요약과 notice가 함께 있고, 요약의 근거는 모두 사실 문장에 있다', () => {
    const briefing = mockBriefing('daily')
    expect(isWrittenByAi(briefing)).toBe(true)
    // 할 일이 남은 두 집(store.ts): 상계동 A는 요약에, 창동 F는 notice에 있다.
    expect(briefing.summary?.some((sentence) => sentence.text.startsWith('상계동 A 댁은'))).toBe(true)
    expect(briefing.notice).toContain('창동 F (연결 끊김, 기관 단계)')
    const ids = briefing.facts.map((fact) => fact.id)
    expect(briefing.summary?.flatMap((sentence) => sentence.facts).every((id) => ids.includes(id))).toBe(true)
  })

  it('주간은 AI가 꺼진 모양이고, 가구 문장은 예시 가구의 별칭으로 시작한다', () => {
    const { summary, notice, facts } = mockBriefing('weekly')
    expect(summary).toBeNull()
    expect(notice).toBeNull()
    for (const fact of facts.filter((item) => item.household_id !== null)) {
      const alias = households.find((household) => household.id === fact.household_id)?.alias
      expect(fact.text.startsWith(`${alias}: `)).toBe(true)
    }
  })

  it('다섯 가지 질문에 모두 답하고, 위급한 말에는 119를 먼저 안내한다', () => {
    const intents = [...COMMON_QUESTIONS, ...householdQuestions(ALIASES[0])].map(
      (question) => mockChat(question).intent,
    )
    expect(intents).toEqual(['attention', 'weekly_alerts', 'visit_pending', 'household_status', 'activity'])
    expect(mockChat('쓰러지신 것 같아요').answer[0]).toContain('119에 전화')
    expect(mockChat('점심 뭐 먹지').intent).toBe('unknown')
  })

  it.each([
    ['하계동 E 어르신이 넘어져서 못 일어나신대요', 'emergency'],
    ['하계동 E 가슴이 아프시대요', 'emergency'],
    ['하계동 E 치매인가요?', 'unknown'],
    ['하계동 E 어르신이 이상해요, 지금 상태는?', 'unknown'],
    ['어르신이 아프신지 확인해 주세요', 'unknown'],
  ])('"%s"에는 상태로 답하지 않고 119를 먼저 안내한다', (question, intent) => {
    const result = mockChat(question)
    expect(result.intent).toBe(intent)
    expect(result.answer[0]).toContain('119에 전화')
  })
})
