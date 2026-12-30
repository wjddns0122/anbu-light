// 화면이 자료를 읽고 상태를 바꾸는 창구.
// 서버 주소·키가 있으면 Supabase(서버–앱 약속 I3), 없으면 지어낸 예시 자료를 쓴다.
import type { BriefingKind, BriefingResult, ChatResult } from './ai.ts'
import type {
  AlertWithActions,
  DeviceAssignmentRow,
  DeviceOfflineSpanRow,
  DeviceRow,
  DeviceStatusRow,
  Guardian,
  HourlyActivityRow,
  HouseholdSettingsInput,
  HouseholdSettingsRow,
  HouseholdStatusRow,
  MemberRow,
  VisitResultInput,
  VisitResultRow,
} from './db.ts'
import { createMockAuth, createMockData } from './mock/api.ts'
import { createSupabaseAuth, createSupabaseData } from './supabase-api.ts'
import { supabase } from './supabase.ts'
import type { CloseReason } from './types.ts'

/** 가구의 생활 시간. 서버에 아직 생활 시간 표가 없으면 ready가 false다 (B14 전의 서버). */
export type HouseholdSettingsResult =
  | { ready: false }
  | {
      ready: true
      /** 행이 없는 가구는 기본값으로 채워 준다. */
      settings: HouseholdSettingsRow
      /** 바꾼 사람의 구성원 행. 아무도 바꾸지 않았거나 지금 같은 가구에 없으면 null. */
      editor: MemberRow | null
    }

/** 읽기는 표·뷰 조회, 쓰기는 서버 함수(RPC)만 쓴다 (I3 1절 3번). 시각은 ISO 8601 문자열. */
export type DataApi = {
  /** 가구 상태. 위험한 가구부터. */
  householdStatuses(): Promise<HouseholdStatusRow[]>
  /** `since` 뒤에 생긴 알림과 아직 닫히지 않은 알림 모두. 최신 순, 처리 기록은 시각 순. */
  alerts(since: string): Promise<AlertWithActions[]>
  /** 가구의 보호자와 연락처. */
  guardians(householdId: string): Promise<Guardian[]>
  /** `from` 뒤의 시간대별 활동 (시간 순). 가구를 주지 않으면 볼 수 있는 모든 가구. */
  hourlyActivity(from: string, householdId?: string): Promise<HourlyActivityRow[]>
  /** 기기 배정 구간. */
  deviceAssignments(): Promise<DeviceAssignmentRow[]>
  devices(): Promise<DeviceRow[]>
  deviceStatuses(): Promise<DeviceStatusRow[]>
  /** `from` 뒤까지 이어졌거나 아직 끝나지 않은 끊김 기록. */
  offlineSpans(from: string): Promise<DeviceOfflineSpanRow[]>
  /** 방문 결과. */
  visitResults(): Promise<VisitResultRow[]>
  /** 가구의 생활 시간 (주무시는 시간, 확인 시작, 외출·부재). */
  householdSettings(householdId: string): Promise<HouseholdSettingsResult>

  /** 오늘·주간 브리핑. 오류는 AiError. 부를 때마다 AI를 쓸 수 있으므로 저절로 다시 부르지 않는다. */
  briefing(kind: BriefingKind): Promise<BriefingResult>
  /** 질문 하나의 답. 앞 대화는 보내지 않는다. 오류는 AiError. */
  chat(question: string): Promise<ChatResult>

  /** 확인했다고 남긴다. */
  ackAlert(alertId: string): Promise<void>
  /** 기관 방문을 요청한다. */
  requestVisit(alertId: string): Promise<void>
  /** 사유를 골라 알림을 끝낸다. */
  closeAlert(alertId: string, reason: CloseReason): Promise<void>
  /** 방문 결과를 넣는다. 알림이 열려 있으면 그 사유로 닫힌다. */
  submitVisitResult(input: VisitResultInput): Promise<void>
  /** 생활 시간을 바꾼다. 보호자 앱과 같은 서버 함수이고, 기기는 다음 전송 응답에서 받는다. */
  updateHouseholdSettings(input: HouseholdSettingsInput): Promise<void>
}

export type AuthApi = {
  /**
   * 로그인 상태가 바뀔 때마다 사용자 id(없으면 null)를 알려 준다. 처음 한 번은 곧바로 알려 준다.
   * 돌려준 함수를 부르면 그만 듣는다.
   */
  subscribe(listener: (userId: string | null) => void): () => void
  /** 이메일로 6자리 코드를 보낸다. 새 사용자는 만들지 않는다. */
  sendCode(email: string): Promise<void>
  /** 받은 코드로 로그인한다. */
  verifyCode(email: string, code: string): Promise<void>
  signOut(): Promise<void>
  /** 그 사용자의 구성원 행. 없으면 null. */
  member(userId: string): Promise<MemberRow | null>
}

/** 서버 없이 지어낸 예시 자료로 보는 중인지. */
export const isMockMode = supabase === null

export const data: DataApi = supabase ? createSupabaseData(supabase) : createMockData()

export const auth: AuthApi = supabase ? createSupabaseAuth(supabase) : createMockAuth()
