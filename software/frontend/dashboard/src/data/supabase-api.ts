// Supabase로 읽고 쓰는 구현 (서버–앱 약속 I3: software/backend/docs/I3_조회_제안.md).
// 읽기는 접근 정책(RLS)이 걸린 표·뷰 조회이고, 쓰기는 서버 함수(RPC)만 부른다.
import {
  FunctionsHttpError,
  FunctionsRelayError,
  type SupabaseClient,
} from '@supabase/supabase-js'
import { AiError, type BriefingResult, type ChatResult } from './ai.ts'
import type { AuthApi, DataApi } from './api.ts'
import type {
  AlertActionRow,
  AlertWithActions,
  DeviceAssignmentRow,
  DeviceOfflineSpanRow,
  DeviceRow,
  DeviceStatusRow,
  Guardian,
  HourlyActivityRow,
  HouseholdSettingsRow,
  HouseholdStatusRow,
  MemberRole,
  MemberRow,
  VisitResultRow,
} from './db.ts'
import { SETTINGS_RPC_MESSAGES, isMissingOnServer, toAppError, toAuthError } from './errors.ts'
import { defaultSettings } from './life-settings.ts'

type QueryResult = { data: unknown; error: { code?: string; message?: string } | null }

/** 조회 결과를 행 배열로 꺼낸다. 오류면 화면에 보일 글로 바꿔 던진다. */
async function rows<T>(query: PromiseLike<QueryResult>, what: string): Promise<T[]> {
  const { data, error } = await query
  if (error) throw toAppError(error, `${what} 불러오지 못했어요.`)
  return (data ?? []) as T[]
}

/** 포함 조회에서 하나짜리 관계가 배열로 올 때도 하나로 맞춘다. */
function single<T>(value: T | T[] | null | undefined): T | null {
  if (Array.isArray(value)) return value[0] ?? null
  return value ?? null
}

const byTime = (a: { created_at: string }, b: { created_at: string }) =>
  new Date(a.created_at).getTime() - new Date(b.created_at).getTime()

// I3 5절의 포함 조회: 처리한 사람의 이름과 역할을 함께 읽는다.
const ALERT_COLUMNS =
  '*, alert_actions(actor, type, created_at, member_id, member:members(display_name, role))'

// A1 설계 3.4절: 열 이름을 적어서 읽는다.
const ACTIVITY_COLUMNS =
  'household_id,hour,motion,temp,hum,covered_min,alive_slots,lost_slots,test_n,last_motion_at'

const SPAN_COLUMNS = 'id,device_id,household_id,started_at,ended_at,test_mode'

type RawAlert = Omit<AlertWithActions, 'alert_actions'> & {
  alert_actions:
    | (Omit<AlertActionRow, 'member'> & {
        member: AlertActionRow['member'] | AlertActionRow['member'][]
      })[]
    | null
}

function toAlert(raw: RawAlert): AlertWithActions {
  return {
    ...raw,
    alert_actions: (raw.alert_actions ?? [])
      .map((action) => ({ ...action, member: single(action.member) }))
      .sort(byTime),
  }
}

type RawGuardianHousehold = {
  household_members:
    | {
        member:
          | {
              id: string
              display_name: string | null
              role: MemberRole
              member_phones: { phone: string } | { phone: string }[] | null
            }
          | null
      }[]
    | null
}

const SETTINGS_FALLBACK = '생활 시간을 불러오지 못했어요.'

/** 뷰·표의 행을 화면이 쓰는 모양으로. 뷰에 없는 열은 기본값(바꾼 사람·시각은 null)으로 둔다. */
function toSettings(raw: Partial<HouseholdSettingsRow>, householdId: string): HouseholdSettingsRow {
  const base = defaultSettings(householdId)
  return {
    household_id: householdId,
    night_from: raw.night_from ?? base.night_from,
    night_to: raw.night_to ?? base.night_to,
    idle_limit_min: raw.idle_limit_min ?? base.idle_limit_min,
    away_until: raw.away_until ?? null,
    updated_at: raw.updated_at ?? null,
    updated_by: raw.updated_by ?? null,
  }
}

/** 함수는 5초 안에 답한다. 처음 켜질 때를 생각해 15초까지 기다린다. */
const AI_TIMEOUT_MS = 15_000

/** 함수가 준 오류 코드. 플랫폼이 준 오류(HTML 등)에는 코드가 없으므로 unavailable로 본다. */
async function aiErrorCode(error: unknown): Promise<string> {
  if (!(error instanceof FunctionsHttpError || error instanceof FunctionsRelayError)) {
    return 'network'
  }
  try {
    const body = await error.context.json()
    return typeof body?.error === 'string' ? body.error : 'unavailable'
  } catch {
    return 'unavailable'
  }
}

export function createSupabaseData(client: SupabaseClient): DataApi {
  async function call(
    fn: string,
    args: Record<string, unknown>,
    fallback: string,
    messages?: Record<string, string>,
  ): Promise<void> {
    const { error } = await client.rpc(fn, args)
    if (error) throw toAppError(error, fallback, messages)
  }

  /** 가구 하나의 생활 시간 행. 그 뷰·표가 서버에 없으면 'missing', 행이 없으면 null. */
  async function settingsFrom(
    source: string,
    householdId: string,
  ): Promise<Partial<HouseholdSettingsRow> | null | 'missing'> {
    // 뷰의 열 구성이 조금 달라도 읽히게 열 이름을 적지 않는다.
    const { data, error } = await client
      .from(source)
      .select('*')
      .eq('household_id', householdId)
      .maybeSingle()
    if (error) {
      if (isMissingOnServer(error)) return 'missing'
      throw toAppError(error, SETTINGS_FALLBACK)
    }
    return data as Partial<HouseholdSettingsRow> | null
  }

  /** AI 함수를 부른다. 보일 문장이 없는 답은 "이상 없음"으로 읽히지 않게 오류로 본다. */
  async function callAi<T>(
    name: 'briefing' | 'chat',
    body: Record<string, string>,
    lines: (result: Partial<T>) => unknown,
  ): Promise<T> {
    const { data, error } = await client.functions.invoke(name, { body, timeout: AI_TIMEOUT_MS })
    if (error) throw new AiError(await aiErrorCode(error))
    const list = typeof data === 'object' && data !== null ? lines(data as Partial<T>) : null
    if (!Array.isArray(list) || list.length === 0) throw new AiError('unavailable')
    return data as T
  }

  return {
    householdStatuses() {
      return rows<HouseholdStatusRow>(
        client
          .from('household_status')
          .select('*')
          .order('status_rank')
          .order('agency_alert_count', { ascending: false })
          .order('alias'),
        '가구 상태를',
      )
    },

    async alerts(since) {
      // "최근 것 또는 아직 열린 것"을 두 조회로 나눠 읽고 합친다.
      const [recent, open] = await Promise.all([
        rows<RawAlert>(
          client.from('alerts').select(ALERT_COLUMNS).gte('created_at', since),
          '알림을',
        ),
        rows<RawAlert>(
          client.from('alerts').select(ALERT_COLUMNS).neq('state', 'closed'),
          '알림을',
        ),
      ])
      const merged = new Map<string, AlertWithActions>()
      for (const raw of [...recent, ...open]) merged.set(raw.id, toAlert(raw))
      return [...merged.values()].sort((a, b) => byTime(b, a))
    },

    async guardians(householdId) {
      const { data, error } = await client
        .from('households')
        .select(
          'id, household_members(member:members(id, display_name, role, member_phones(phone)))',
        )
        .eq('id', householdId)
        .maybeSingle()
      if (error) throw toAppError(error, '보호자 정보를 불러오지 못했어요.')
      const links = (data as RawGuardianHousehold | null)?.household_members ?? []
      return links.flatMap((link): Guardian[] => {
        const member = single(link.member)
        if (!member || member.role !== 'guardian') return []
        return [
          {
            member_id: member.id,
            display_name: member.display_name,
            phone: single(member.member_phones)?.phone ?? null,
          },
        ]
      })
    },

    hourlyActivity(from, householdId) {
      const query = client.from('hourly_activity').select(ACTIVITY_COLUMNS).gte('hour', from)
      return rows<HourlyActivityRow>(
        (householdId ? query.eq('household_id', householdId) : query).order('hour'),
        '활동 기록을',
      )
    },

    deviceAssignments() {
      // 열 이름을 적지 않으면 권한 오류(42501)가 난다 (A1 설계 3.5절).
      return rows<DeviceAssignmentRow>(
        client.from('device_assignments').select('household_id,valid_from,valid_to'),
        '기기 배정을',
      )
    },

    devices() {
      return rows<DeviceRow>(
        client.from('devices').select('device_id,household_id,created_at').order('device_id'),
        '기기 목록을',
      )
    },

    deviceStatuses() {
      return rows<DeviceStatusRow>(client.from('device_status').select('*'), '기기 상태를')
    },

    async offlineSpans(from) {
      const [ongoing, ended] = await Promise.all([
        rows<DeviceOfflineSpanRow>(
          client.from('device_offline_spans').select(SPAN_COLUMNS).is('ended_at', null),
          '끊김 기록을',
        ),
        rows<DeviceOfflineSpanRow>(
          client.from('device_offline_spans').select(SPAN_COLUMNS).gte('ended_at', from),
          '끊김 기록을',
        ),
      ])
      return [...ongoing, ...ended].sort(
        (a, b) => new Date(a.started_at).getTime() - new Date(b.started_at).getTime(),
      )
    },

    async visitResults() {
      const { data, error } = await client
        .from('visit_results')
        .select('alert_id,member_id,visited_at,met_with,reason,memo,notify_guardian,created_at')
      if (error) {
        // 방문 결과 표는 B7(12.23)에서 생긴다. 그 전의 서버에서는 결과가 없는 것으로 본다.
        if (isMissingOnServer(error)) return []
        throw toAppError(error, '방문 결과를 불러오지 못했어요.')
      }
      return (data ?? []) as VisitResultRow[]
    },

    async householdSettings(householdId) {
      // 기본값까지 채운 뷰를 먼저 읽고, 뷰가 없으면 표를 읽는다 (행이 없으면 기본값).
      let raw = await settingsFrom('household_settings_effective', householdId)
      if (raw === 'missing') raw = await settingsFrom('household_settings', householdId)
      // 둘 다 없으면 생활 시간(B14)이 들어오기 전의 서버다. 화면은 기본값을 읽기만 한다.
      if (raw === 'missing') return { ready: false }

      const settings = toSettings(raw ?? {}, householdId)
      if (settings.updated_by === null) return { ready: true, settings, editor: null }
      // 바꾼 사람의 이름. 같은 가구의 구성원만 읽히므로, 지금 가구에 없으면 null이다.
      const { data, error } = await client
        .from('members')
        .select('id, role, display_name')
        .eq('id', settings.updated_by)
        .maybeSingle()
      if (error) throw toAppError(error, SETTINGS_FALLBACK)
      return { ready: true, settings, editor: data as MemberRow | null }
    },

    briefing(kind) {
      return callAi<BriefingResult>('briefing', { kind }, (result) => result.facts)
    },

    chat(question) {
      return callAi<ChatResult>('chat', { question }, (result) => result.answer)
    },

    ackAlert(alertId) {
      return call('ack_alert', { p_alert_id: alertId }, '확인을 남기지 못했어요.')
    },

    requestVisit(alertId) {
      return call('request_visit', { p_alert_id: alertId }, '방문 요청을 남기지 못했어요.')
    },

    closeAlert(alertId, reason) {
      return call(
        'close_alert',
        { p_alert_id: alertId, p_reason: reason },
        '알림을 종료하지 못했어요.',
      )
    },

    submitVisitResult(input) {
      return call(
        'submit_visit_result',
        {
          p_alert_id: input.alertId,
          p_reason: input.reason,
          p_visited_at: input.visitedAt,
          p_met_with: input.metWith,
          p_memo: input.memo,
          p_notify_guardian: input.notifyGuardian,
        },
        '방문 결과를 저장하지 못했어요.',
      )
    },

    updateHouseholdSettings(input) {
      return call(
        'update_household_settings',
        {
          p_household_id: input.householdId,
          p_night_from: input.nightFrom,
          p_night_to: input.nightTo,
          p_idle_limit_min: input.idleLimitMin,
          p_away_until: input.awayUntil,
        },
        '생활 시간을 저장하지 못했어요.',
        SETTINGS_RPC_MESSAGES,
      )
    },
  }
}

export function createSupabaseAuth(client: SupabaseClient): AuthApi {
  return {
    subscribe(listener) {
      // 이 안에서는 다른 Supabase 호출을 하지 않는다 (잠금이 풀리지 않아 멈출 수 있다).
      const { data } = client.auth.onAuthStateChange((_event, session) => {
        listener(session?.user.id ?? null)
      })
      return () => data.subscription.unsubscribe()
    },

    async sendCode(email) {
      // 대시보드는 새 사용자를 만들지 않는다. 담당자 계정은 운영자가 만든다 (I3 6절).
      const { error } = await client.auth.signInWithOtp({
        email,
        options: { shouldCreateUser: false },
      })
      if (error) throw toAuthError(error, '코드를 보내지 못했어요. 잠시 뒤에 다시 시도해 주세요.')
    },

    async verifyCode(email, code) {
      const { error } = await client.auth.verifyOtp({ email, token: code, type: 'email' })
      if (error) throw toAuthError(error, '로그인하지 못했어요. 코드를 확인해 주세요.')
    },

    async signOut() {
      const { error } = await client.auth.signOut()
      if (error) throw toAuthError(error, '로그아웃하지 못했어요.')
    },

    async member(userId) {
      const { data, error } = await client
        .from('members')
        .select('id, role, display_name')
        .eq('id', userId)
        .maybeSingle()
      if (error) throw toAppError(error, '계정 정보를 불러오지 못했어요.')
      return data as MemberRow | null
    },
  }
}
