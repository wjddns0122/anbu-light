// 서버 없이 화면을 볼 때 쓰는 구현. 서버 함수가 하는 일(I3 6절)을 지어낸 자료 위에서 흉내 낸다.
// 바꾼 내용은 페이지를 새로 읽으면 처음으로 돌아간다.
import type { AuthApi, DataApi } from '../api.ts'
import type { AlertActionRow, AlertActionType, AlertRow, AlertWithActions, Guardian } from '../db.ts'
import { AppError, SETTINGS_RPC_MESSAGES } from '../errors.ts'
import {
  awayProblem,
  defaultSettings,
  formatClock,
  idleDayProblem,
  idleProblem,
  nightProblem,
  parseClock,
} from '../life-settings.ts'
import { mockBriefing, mockChat } from './ai.ts'
import {
  MOCK_STAFF_ID,
  alertActions,
  alerts,
  currentDeviceStatusRows,
  deviceAssignments,
  devices,
  hourlyActivity,
  householdMembers,
  householdSettings,
  householdStatusRows,
  memberPhones,
  members,
  offlineSpans,
  visitResults,
} from './store.ts'
import { CLOSE_REASONS } from '../alert-labels.ts'

const MINUTE_MS = 60 * 1000

/** 받은 쪽이 고쳐도 원본이 바뀌지 않게 복사해서, 조금 늦게 준다 (불러오는 중 화면을 볼 수 있게). */
function respond<T>(value: T): Promise<T> {
  return new Promise((resolve) => setTimeout(() => resolve(structuredClone(value)), 120))
}

function withActions(alert: AlertRow): AlertWithActions {
  const actions = alertActions
    .filter((action) => action.alert_id === alert.id)
    .map((action): AlertActionRow => {
      const member = members.find((item) => item.id === action.member_id)
      return {
        actor: action.actor,
        type: action.type,
        created_at: action.created_at,
        member_id: action.member_id,
        member: member ? { display_name: member.display_name, role: member.role } : null,
      }
    })
    .sort((a, b) => new Date(a.created_at).getTime() - new Date(b.created_at).getTime())
  return { ...alert, alert_actions: actions }
}

function findAlert(alertId: string): AlertRow {
  const alert = alerts.find((item) => item.id === alertId)
  if (!alert) throw new AppError('알림을 찾을 수 없어요. 지워졌거나 볼 수 없는 가구의 알림이에요.')
  return alert
}

function addAction(alertId: string, type: AlertActionType, byStaff: boolean): void {
  alertActions.push({
    alert_id: alertId,
    actor: byStaff ? 'member' : 'system',
    member_id: byStaff ? MOCK_STAFF_ID : null,
    type,
    created_at: new Date().toISOString(),
  })
}

function close(alert: AlertRow, reason: AlertRow['close_reason']): void {
  alert.state = 'closed'
  alert.closed_at = new Date().toISOString()
  alert.close_reason = reason
  addAction(alert.id, 'closed', true)
}

export function createMockData(): DataApi {
  return {
    householdStatuses: () => respond(householdStatusRows()),

    alerts(since) {
      const sinceTime = new Date(since).getTime()
      return respond(
        alerts
          .filter(
            (alert) => alert.state !== 'closed' || new Date(alert.created_at).getTime() >= sinceTime,
          )
          .map(withActions)
          .sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime()),
      )
    },

    guardians(householdId) {
      const memberIds = householdMembers
        .filter((link) => link.household_id === householdId)
        .map((link) => link.member_id)
      return respond(
        members
          .filter((member) => member.role === 'guardian' && memberIds.includes(member.id))
          .map(
            (member): Guardian => ({
              member_id: member.id,
              display_name: member.display_name,
              phone: memberPhones.find((item) => item.member_id === member.id)?.phone ?? null,
            }),
          ),
      )
    },

    hourlyActivity(from, householdId) {
      const fromTime = new Date(from).getTime()
      return respond(
        hourlyActivity.filter(
          (row) =>
            new Date(row.hour).getTime() >= fromTime &&
            (householdId === undefined || row.household_id === householdId),
        ),
      )
    },

    deviceAssignments: () => respond(deviceAssignments),
    devices: () => respond(devices),
    deviceStatuses: () => respond(currentDeviceStatusRows()),

    offlineSpans(from) {
      const fromTime = new Date(from).getTime()
      return respond(
        offlineSpans.filter(
          (span) => span.ended_at === null || new Date(span.ended_at).getTime() >= fromTime,
        ),
      )
    },

    visitResults: () => respond(visitResults),

    householdSettings(householdId) {
      const settings =
        householdSettings.find((row) => row.household_id === householdId) ??
        defaultSettings(householdId)
      const editor = members.find((member) => member.id === settings.updated_by) ?? null
      return respond({ ready: true, settings, editor })
    },

    briefing: (kind) => respond(mockBriefing(kind)),
    chat: (question) => respond(mockChat(question)),

    async ackAlert(alertId) {
      const alert = findAlert(alertId)
      if (alert.state !== 'closed') {
        const already = alertActions.some(
          (action) =>
            action.alert_id === alertId &&
            action.type === 'acknowledged' &&
            action.member_id === MOCK_STAFF_ID,
        )
        if (!already) addAction(alertId, 'acknowledged', true)
        if (alert.state === 'open') alert.state = 'acknowledged'
      }
      await respond(null)
    },

    async requestVisit(alertId) {
      const alert = findAlert(alertId)
      if (alert.state === 'closed') throw new AppError('이미 종료된 알림이에요.')
      if (alert.state !== 'visit_requested') {
        alert.state = 'visit_requested'
        addAction(alertId, 'visit_requested', true)
        if (alert.stage === 'guardian') {
          alert.stage = 'agency'
          addAction(alertId, 'notified_agency', false)
        }
      }
      await respond(null)
    },

    async closeAlert(alertId, reason) {
      const alert = findAlert(alertId)
      if (!CLOSE_REASONS.includes(reason)) throw new AppError('종료 사유를 다시 골라 주세요.')
      if (alert.state !== 'closed') close(alert, reason)
      await respond(null)
    },

    async submitVisitResult(input) {
      const alert = findAlert(input.alertId)
      const visitedAt = new Date(input.visitedAt).getTime()
      const valid =
        CLOSE_REASONS.includes(input.reason) &&
        input.memo.length <= 500 &&
        visitedAt >= new Date(alert.created_at).getTime() &&
        visitedAt <= Date.now() + 5 * MINUTE_MS
      if (!valid) {
        throw new AppError(
          '입력한 값을 확인해 주세요. 방문 시각은 알림이 생긴 뒤부터 지금까지여야 해요.',
        )
      }
      const existing = visitResults.findIndex((result) => result.alert_id === alert.id)
      if (existing >= 0) visitResults.splice(existing, 1)
      visitResults.push({
        alert_id: alert.id,
        member_id: MOCK_STAFF_ID,
        visited_at: new Date(visitedAt).toISOString(),
        met_with: input.metWith,
        reason: input.reason,
        memo: input.memo.trim() === '' ? null : input.memo,
        notify_guardian: input.notifyGuardian,
        created_at: new Date().toISOString(),
      })
      addAction(alert.id, 'visit_result', true)
      if (alert.state !== 'closed') close(alert, input.reason)
      await respond(null)
    },

    async updateHouseholdSettings(input) {
      // 서버 함수(B14)처럼: 그 가구의 구성원만 바꾸고, 지난 부재 끝 시각은 부재 없음으로 둔다.
      const isMember = householdMembers.some(
        (link) => link.household_id === input.householdId && link.member_id === MOCK_STAFF_ID,
      )
      if (!isMember) throw new AppError(SETTINGS_RPC_MESSAGES.not_member)
      const now = new Date()
      const from = parseClock(input.nightFrom)
      const to = parseClock(input.nightTo)
      let awayUntil = input.awayUntil === null ? null : new Date(input.awayUntil)
      if (awayUntil !== null && awayUntil.getTime() <= now.getTime()) awayUntil = null
      const valid =
        from !== null &&
        to !== null &&
        nightProblem(from, to) === null &&
        idleProblem(input.idleLimitMin) === null &&
        idleDayProblem(from, to, input.idleLimitMin) === null &&
        (awayUntil === null || (!Number.isNaN(awayUntil.getTime()) && awayProblem(awayUntil, now) === null))
      if (!valid || from === null || to === null) {
        throw new AppError(SETTINGS_RPC_MESSAGES.invalid_input)
      }
      const row = {
        household_id: input.householdId,
        night_from: `${formatClock(from)}:00`,
        night_to: `${formatClock(to)}:00`,
        idle_limit_min: input.idleLimitMin,
        away_until: awayUntil ? awayUntil.toISOString() : null,
        updated_at: now.toISOString(),
        updated_by: MOCK_STAFF_ID,
      }
      const existing = householdSettings.findIndex((item) => item.household_id === input.householdId)
      if (existing >= 0) householdSettings.splice(existing, 1, row)
      else householdSettings.push(row)
      await respond(null)
    },
  }
}

const SESSION_KEY = 'anbu-dashboard-mock-session'

/** 예시 자료용 로그인: 어떤 이메일이든, 6자리 숫자면 담당자1로 들어간다. 메일은 보내지 않는다. */
export function createMockAuth(): AuthApi {
  const listeners = new Set<(userId: string | null) => void>()
  const current = () => (sessionStorage.getItem(SESSION_KEY) === '1' ? MOCK_STAFF_ID : null)
  const notify = () => listeners.forEach((listener) => listener(current()))

  return {
    subscribe(listener) {
      listeners.add(listener)
      queueMicrotask(() => {
        if (listeners.has(listener)) listener(current())
      })
      return () => listeners.delete(listener)
    },
    sendCode: () => respond(undefined),
    async verifyCode(_email, code) {
      await respond(null)
      if (!/^[0-9]{6}$/.test(code)) throw new AppError('6자리 숫자를 넣어 주세요.')
      sessionStorage.setItem(SESSION_KEY, '1')
      notify()
    },
    async signOut() {
      sessionStorage.removeItem(SESSION_KEY)
      notify()
    },
    member: (userId) => respond(members.find((member) => member.id === userId) ?? null),
  }
}
