import {
  FunctionsFetchError,
  FunctionsHttpError,
  FunctionsRelayError,
  type SupabaseClient,
} from '@supabase/supabase-js'
import { describe, expect, it, vi } from 'vitest'
import { AiError } from './ai.ts'
import { createSupabaseData } from './supabase-api.ts'

/** 함수 호출만 흉내 낸 Supabase. */
function fakeClient(result: { data: unknown; error: unknown }) {
  const invoke = vi.fn().mockResolvedValue(result)
  const client = { functions: { invoke } } as unknown as SupabaseClient
  return { data: createSupabaseData(client), invoke }
}

const httpError = (status: number, body: BodyInit) =>
  new FunctionsHttpError(new Response(body, { status }))

const briefing = {
  kind: 'daily',
  summary: null,
  facts: [{ id: 1, household_id: null, text: '지금 확인이 필요한 집은 없습니다.' }],
  notice: null,
  fallback: 'no_key',
}
const answer = { intent: 'attention', by: 'rule', answer: ['지금 확인이 필요한 집은 2곳입니다.'], fallback: null }

describe('AI 함수 부르기 (AI_브리핑_채팅.md 7절)', () => {
  it('브리핑은 kind만, 채팅은 질문 하나만 보내고 15초까지 기다린다', async () => {
    const first = fakeClient({ data: briefing, error: null })
    await expect(first.data.briefing('weekly')).resolves.toEqual(briefing)
    expect(first.invoke.mock.calls).toEqual([['briefing', { body: { kind: 'weekly' }, timeout: 15_000 }]])

    const second = fakeClient({ data: answer, error: null })
    await expect(second.data.chat('지금 확인이 필요한 집은?')).resolves.toEqual(answer)
    expect(second.invoke.mock.calls).toEqual([
      ['chat', { body: { question: '지금 확인이 필요한 집은?' }, timeout: 15_000 }],
    ])
  })

  it.each([
    [401, 'unauthorized'],
    [403, 'not_staff'],
    [400, 'invalid_body'],
    [400, 'question_too_long'],
    [503, 'unavailable'],
    [500, 'internal'],
    [405, 'method_not_allowed'],
  ])('%i %s 코드를 그대로 알린다', async (status, code) => {
    const { data } = fakeClient({ data: null, error: httpError(status, JSON.stringify({ error: code })) })
    const error = await data.chat('질문').catch((problem: unknown) => problem)
    expect(error).toBeInstanceOf(AiError)
    expect((error as AiError).code).toBe(code)
  })

  it.each([
    ['표에 없는 코드', httpError(546, JSON.stringify({ error: 'WORKER_LIMIT' }))],
    ['코드가 없는 본문', httpError(404, JSON.stringify({ message: 'not found' }))],
    ['HTML 오류', httpError(504, '<html>timeout</html>')],
    ['중계 오류', new FunctionsRelayError(new Response('', { status: 500 }))],
  ])('%s는 unavailable로 본다', async (_name, error) => {
    const { data } = fakeClient({ data: null, error })
    await expect(data.briefing('daily')).rejects.toMatchObject({ code: 'unavailable' })
  })

  it('연결이 끊겼거나 15초를 넘으면 network다', async () => {
    const { data } = fakeClient({ data: null, error: new FunctionsFetchError(new Error('aborted')) })
    await expect(data.briefing('daily')).rejects.toMatchObject({ code: 'network' })
  })

  it.each([null, '', {}, { ...briefing, facts: [] }])(
    '사실 문장이 없는 답(%j)은 빈 화면 대신 오류로 본다',
    async (body) => {
      const { data } = fakeClient({ data: body, error: null })
      await expect(data.briefing('daily')).rejects.toMatchObject({ code: 'unavailable' })
    },
  )

  it('답 줄이 없는 채팅도 오류로 본다', async () => {
    const { data } = fakeClient({ data: { ...answer, answer: [] }, error: null })
    await expect(data.chat('질문')).rejects.toMatchObject({ code: 'unavailable' })
  })
})
