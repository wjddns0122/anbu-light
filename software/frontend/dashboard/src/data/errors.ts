// 서버 오류를 화면에 보일 글로 바꾼다. 서버가 준 원문은 화면에 그대로 내보이지 않는다.

/** 화면에 그대로 보여도 되는 오류. */
export class AppError extends Error {}

const CONNECTION_FAILED = '서버에 연결하지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.'
const NOT_ON_SERVER_YET = '서버에 아직 이 기능이 없어요. 서버가 준비되면 쓸 수 있어요.'

/** 서버 함수(RPC)가 주는 오류 키 (I3 6절). */
const RPC_MESSAGES: Record<string, string> = {
  alert_not_found: '알림을 찾을 수 없어요. 지워졌거나 볼 수 없는 가구의 알림이에요.',
  alert_already_closed: '이미 종료된 알림이에요.',
  not_staff: '담당자만 할 수 있는 일이에요.',
  not_member: '로그인이 풀렸어요. 다시 로그인해 주세요.',
  invalid_reason: '종료 사유를 다시 골라 주세요.',
  invalid_input: '입력한 값을 확인해 주세요. 방문 시각은 알림이 생긴 뒤부터 지금까지여야 해요.',
}

/**
 * 생활 시간 저장(`update_household_settings`, B14)의 오류 키. 같은 키라도 뜻이 달라 따로 둔다:
 * not_member는 그 가구의 구성원(배정된 담당자)이 아님, invalid_input은 생활 시간 값이 규칙 밖.
 */
export const SETTINGS_RPC_MESSAGES: Record<string, string> = {
  not_member: '이 가구를 맡은 담당자만 생활 시간을 바꿀 수 있어요. 배정이 바뀌었는지 확인해 주세요.',
  invalid_input:
    '생활 시간 값을 확인해 주세요. 주무시는 시간은 3~14시간(10분 단위), 확인 시작은 4·6·8·12시간이고 둘을 더해 24시간보다 짧아야 하며, 외출·부재는 30일 안이어야 해요.',
}

type ServerError = { code?: string; message?: string; status?: number; name?: string }

function isConnectionError(error: ServerError): boolean {
  return (
    error.name === 'AuthRetryableFetchError' ||
    error.status === 0 ||
    /failed to fetch|networkerror|load failed/i.test(error.message ?? '')
  )
}

/**
 * 표·뷰 조회와 서버 함수의 오류. `messages`를 주면 그 서버 함수만의 오류 글을 먼저 쓴다
 * (예: SETTINGS_RPC_MESSAGES).
 */
export function toAppError(
  error: ServerError,
  fallback: string,
  messages: Record<string, string> = {},
): AppError {
  if (error.code === 'P0001') {
    const key = error.message ?? ''
    return new AppError(messages[key] ?? RPC_MESSAGES[key] ?? fallback)
  }
  // 함수나 표가 서버에 아직 없다 (예: 방문 요청·방문 결과는 B7에서 생긴다).
  if (isMissingOnServer(error)) return new AppError(NOT_ON_SERVER_YET)
  if (isConnectionError(error)) return new AppError(CONNECTION_FAILED)
  return new AppError(fallback)
}

/** 서버에 그 표나 함수가 아직 없어서 난 오류인지. */
export function isMissingOnServer(error: ServerError): boolean {
  return error.code === 'PGRST202' || error.code === 'PGRST205' || error.code === '42P01'
}

/** 로그인(이메일 코드) 오류. */
export function toAuthError(error: ServerError, fallback: string): AppError {
  if (isConnectionError(error)) return new AppError(CONNECTION_FAILED)
  switch (error.code) {
    case 'otp_disabled':
    case 'signup_disabled':
    case 'user_not_found':
      return new AppError('등록된 담당자 이메일이 아니에요. 기관 관리자에게 확인해 주세요.')
    case 'over_email_send_rate_limit':
    case 'over_request_rate_limit':
      return new AppError('코드를 너무 자주 요청했어요. 잠시 뒤에 다시 시도해 주세요.')
    case 'email_address_invalid':
    case 'validation_failed':
      return new AppError('이메일 주소를 확인해 주세요.')
    case 'otp_expired':
    case 'invalid_credentials':
      return new AppError('코드가 맞지 않거나 시간이 지났어요. 코드를 다시 받아 주세요.')
    default:
      return new AppError(error.status === 429 ? '잠시 뒤에 다시 시도해 주세요.' : fallback)
  }
}

/** 오류를 화면에 보일 한 줄로. */
export function describeError(error: unknown): string {
  return error instanceof AppError
    ? error.message
    : '문제가 생겼어요. 잠시 뒤에 다시 시도해 주세요.'
}
