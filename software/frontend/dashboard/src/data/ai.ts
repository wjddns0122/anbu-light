// AI 브리핑·채팅이 주고받는 값의 모양과 표시 규칙.
// 기준은 software/backend/docs/AI_브리핑_채팅.md 7절이다 (화면 약속 I3에는 아직 없다).
import { AppError } from './errors.ts'

/** 오늘 | 주간 */
export type BriefingKind = 'daily' | 'weekly'

export type BriefingFact = {
  id: number
  /** null이면 여러 집을 센 문장이다. */
  household_id: string | null
  text: string
}

export type BriefingResult = {
  kind: BriefingKind
  /** 요약. 앞의 몇 문장은 서버가, 뒤는 AI가 썼다. null이면 facts만 보인다. facts는 근거가 된 사실 문장의 id다. */
  summary: { text: string; facts: number[] }[] | null
  /** 사실 문장. 늘 있다. */
  facts: BriefingFact[]
  /** 할 일이 남았는데 요약에 상황을 적지 않은 집. null이 아니면 꼭 보인다. */
  notice: string | null
  /** 요약이 없는 까닭. 화면에 쓰지 않는다. */
  fallback: string | null
}

export type ChatResult = {
  intent:
    | 'attention'
    | 'household_status'
    | 'weekly_alerts'
    | 'activity'
    | 'visit_pending'
    | 'emergency'
    | 'medical'
    | 'out_of_scope'
    | 'unknown'
  by: 'rule' | 'ai' | 'none'
  /** 답. 한 칸이 한 줄이다. 순서를 바꾸거나 빼지 않는다. */
  answer: string[]
  fallback: string | null
}

/** 질문의 글자 수 한도 (앞뒤 빈칸을 뺀 뒤. 서버와 같은 방식으로 센다). */
export const MAX_QUESTION_LENGTH = 200

/** 위급 안내. 답을 불러오지 못하면 서버가 119 안내를 주지 못하므로 화면이 늘 적어 둔다. */
export const CALL_119 = '위급하면 119에 전화해 주세요.'

/** 입력 칸 옆에 늘 적는 말. 등록된 별칭과 전화번호 모양만 가려지고, 나머지는 쓴 그대로 AI로 나갈 수 있다. */
export const QUESTION_PRIVACY =
  '어르신의 이름, 전화번호, 주소를 쓰지 마세요. 실제 어르신의 이야기를 적지 마세요. 집은 별칭으로 적어 주세요.'

/** 집 이름 없이 묻는 질문. */
export const COMMON_QUESTIONS = [
  '지금 확인이 필요한 집은?',
  '이번 주 알림을 정리해 줘',
  '방문 결과가 아직 없는 집은?',
] as const

/** 집 하나를 두고 묻는 질문. 별칭의 받침에 따라 달라지지 않는 말로 쓴다. */
export const householdQuestions = (alias: string) => [
  `${alias}의 지금 상태는?`,
  `${alias}의 최근 활동은?`,
]

/**
 * 요약에 AI가 쓴 문장이 있는지. 여러 집을 센 문장은 서버가 쓰고 AI는 집마다 한 문장을 쓰므로,
 * 요약이 가리키는 사실 가운데 집이 정해진 문장이 하나라도 있으면 그렇다.
 */
export function isWrittenByAi({ summary, facts }: BriefingResult): boolean {
  const cited = new Set((summary ?? []).flatMap((sentence) => sentence.facts))
  return facts.some((fact) => fact.household_id !== null && cited.has(fact.id))
}

/** 함수가 주는 오류 코드와, 함수에 닿지 못한 network. */
const AI_ERROR_CODES = [
  'unauthorized',
  'not_staff',
  'invalid_body',
  'question_too_long',
  'method_not_allowed',
  'unavailable',
  'internal',
  'network',
] as const

export type AiErrorCode = (typeof AI_ERROR_CODES)[number]

const AI_NOT_LOADED = '불러오지 못했어요. 잠시 뒤에 다시 시도해 주세요.'

const AI_MESSAGES: Partial<Record<AiErrorCode, string>> = {
  unauthorized: '로그인이 풀렸어요. 다시 로그인해 주세요.',
  not_staff: '담당자만 볼 수 있어요. 기관 관리자에게 확인해 주세요.',
  invalid_body: '요청을 보내지 못했어요. 다시 시도해 주세요.',
  question_too_long: `질문은 ${MAX_QUESTION_LENGTH}자까지 쓸 수 있어요. 줄여서 다시 물어 주세요.`,
}

/** 브리핑·채팅을 불러오지 못한 까닭. 표에 없는 코드는 unavailable로 본다. */
export class AiError extends AppError {
  readonly code: AiErrorCode

  constructor(code: string) {
    const known = AI_ERROR_CODES.find((item) => item === code) ?? 'unavailable'
    super(AI_MESSAGES[known] ?? AI_NOT_LOADED)
    this.code = known
  }
}

export const isAiError = (error: unknown, code: AiErrorCode): boolean =>
  error instanceof AiError && error.code === code
