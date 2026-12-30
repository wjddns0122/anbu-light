// 서버 없이 볼 때의 브리핑과 채팅. 지어낸 가구(store.ts)의 지금 상태로 서버와 비슷한 문장을 만든다.
// 문장의 기준은 서버(software/backend/supabase/functions/_shared/briefing/)이고, 여기서는 화면을 보는 데 필요한 만큼만 흉내 낸다.
import type { BriefingFact, BriefingKind, BriefingResult, ChatResult } from '../ai.ts'
import { CLOSE_REASON_LABEL } from '../alert-labels.ts'
import { alertTime, alertsInLastDays, realAlerts } from '../alert-view.ts'
import type { AlertRow, HouseholdStatusRow } from '../db.ts'
import { kstDayNumber, kstDayStart } from '../format.ts'
import { isDeviceOffline, needsAttention } from '../household-view.ts'
import type { AlertKind } from '../types.ts'
import {
  alertActions,
  alerts,
  hourlyActivity,
  householdStatusRows,
  members,
  visitResults,
} from './store.ts'

const WEEK_DAYS = 7

const KIND_TEXT: Record<AlertKind, string> = {
  emergency: '비상',
  no_response: '무응답',
  temp_high: '온도 높음',
  temp_low: '온도 낮음',
  offline: '연결 끊김',
}

const dateFormat = new Intl.DateTimeFormat('ko-KR', {
  timeZone: 'Asia/Seoul',
  month: 'long',
  day: 'numeric',
})
const timeFormat = new Intl.DateTimeFormat('ko-KR', {
  timeZone: 'Asia/Seoul',
  hourCycle: 'h23',
  hour: 'numeric',
  minute: 'numeric',
})

/** "12월 28일" */
const dateText = (value: string | Date) => dateFormat.format(new Date(value))

/** "12월 28일 9시 5분" */
function timeText(value: string | Date): string {
  const parts = timeFormat.formatToParts(new Date(value))
  const part = (type: 'hour' | 'minute') => Number(parts.find((item) => item.type === type)?.value)
  return `${dateText(value)} ${part('hour')}시${part('minute') === 0 ? '' : ` ${part('minute')}분`}`
}

const actionOf = (alert: AlertRow, type: string) =>
  alertActions.find((action) => action.alert_id === alert.id && action.type === type)

const awaitsVisit = (alert: AlertRow) =>
  actionOf(alert, 'visit_requested') !== undefined &&
  !visitResults.some((result) => result.alert_id === alert.id)

/** 확인한 사람. 보호자가 확인했으면 보호자를 쓴다. */
function ackedBy(alert: AlertRow): string {
  const byGuardian = alertActions.some(
    (action) =>
      action.alert_id === alert.id &&
      action.type === 'acknowledged' &&
      members.find((member) => member.id === action.member_id)?.role === 'guardian',
  )
  return byGuardian ? '보호자가' : '담당자가'
}

const openAlerts = (row: HouseholdStatusRow) =>
  alerts.filter((alert) => alert.household_id === row.household_id && alert.state !== 'closed')

/** 열린 알림의 상황. 요약과 사실 문장이 함께 쓴다. */
function situation(alert: AlertRow): string {
  const name = `${alert.test_mode ? '시험 ' : ''}${KIND_TEXT[alert.kind]} 알림`
  const when = timeText(alertTime(alert))
  const head = alert.kind === 'offline' ? `마지막 수신 ${when} 뒤에 생긴 ${name}` : `${when}에 생긴 ${name}`
  const stage = alert.stage === 'agency' ? '기관 단계' : '보호자 단계'
  const state = awaitsVisit(alert)
    ? '방문을 요청했고 방문 결과는 아직 없습니다'
    : alert.state === 'open'
      ? '아직 아무도 확인하지 않았습니다'
      : `${ackedBy(alert)} 확인했고 아직 종료되지 않았습니다`
  return `${head}이 ${stage}이고 ${state}.`
}

/** 한 집의 지금 문장: 열린 알림과 기기의 특이 사항. */
function currentTexts(row: HouseholdStatusRow, now: Date): string[] {
  const texts = openAlerts(row).map((alert) => {
    const reconnected = actionOf(alert, 'reconnected') ? ' 기기는 다시 연결되었습니다.' : ''
    return situation(alert) + reconnected
  })
  if (row.device_id === null) texts.push('등록된 기기가 없습니다.')
  else if (isDeviceOffline(row, now)) {
    texts.push(
      row.last_seen_at === null
        ? '기기가 아직 한 번도 기록을 보내지 않았습니다.'
        : `기기 연결이 끊겨 있습니다. 마지막 수신은 ${timeText(row.last_seen_at)}입니다.`,
    )
  } else if (row.check_started_at !== null) {
    texts.push(`${timeText(row.check_started_at)}부터 기기가 본인 확인을 하고 있습니다.`)
  }
  if (row.sensor_error_at !== null) texts.push('온습도 센서를 점검해야 합니다.')
  return texts.map((text) => `${row.alias}: ${text}`)
}

function statusTexts(row: HouseholdStatusRow, now: Date): string[] {
  const texts = currentTexts(row, now)
  if (row.status === 'normal' && texts.length === 0) {
    texts.push(`${row.alias}: 정상입니다. 열린 알림이 없고 기기가 연결되어 있습니다.`)
  }
  if (row.last_motion_at !== null) {
    texts.push(`${row.alias}: 마지막 움직임 감지는 ${timeText(row.last_motion_at)}입니다.`)
  }
  if (row.temp_c !== null) {
    const label = row.env_simulated ? '시험으로 넣은 온도는' : '마지막으로 잰 실내 온도는'
    const humidity = row.humidity === null ? '' : `, 습도 ${Math.round(row.humidity)}%`
    texts.push(`${row.alias}: ${label} ${row.temp_c.toFixed(1)}도${humidity}입니다.`)
  }
  return texts
}

/** 최근 7일의 움직임. 기록이 있는 시간만으로 하루 평균을 낸다. */
function activityText(row: HouseholdStatusRow, now: Date): string {
  const from = kstDayStart(kstDayNumber(now) - (WEEK_DAYS - 1)).getTime()
  const rows = hourlyActivity.filter(
    (item) => item.household_id === row.household_id && new Date(item.hour).getTime() >= from,
  )
  const covered = rows.reduce((sum, item) => sum + item.covered_min, 0)
  if (covered === 0) return `${row.alias}: 최근 7일 움직임 기록이 없어 활동을 알 수 없습니다.`
  const motion = rows.reduce((sum, item) => sum + item.motion, 0)
  return `${row.alias}: 최근 7일에 기록이 있는 시간은 ${Math.floor(covered / 60)}시간이고, 하루 평균 움직임은 ${Math.round((motion / covered) * 60 * 24)}회입니다.`
}

const counted = (items: string[]) =>
  [...new Set(items)]
    .map((item) => `${item} ${items.filter((other) => other === item).length}건`)
    .join(', ')

/** 최근 `days`일(오늘 포함)의 알림 수와 종료 사유. 시험 알림은 세지 않는다. */
function alertTexts(days: number, now: Date): string[] {
  const list = alertsInLastDays(realAlerts(alerts), days, now)
  const first = kstDayStart(kstDayNumber(now) - (days - 1))
  const range =
    days === WEEK_DAYS
      ? `최근 7일(${dateText(first)}부터 ${dateText(now)}까지)`
      : `${dateText(first)} 0시부터 지금까지`
  if (list.length === 0) return [`${range} 알림이 없었습니다.`]
  const reasons = list.flatMap((alert) =>
    alert.close_reason ? [CLOSE_REASON_LABEL[alert.close_reason]] : [],
  )
  const closed = list.filter((alert) => alert.state === 'closed').length
  return [
    `${range} 알림은 ${list.length}건입니다 (${counted(list.map((alert) => KIND_TEXT[alert.kind]))}).`,
    closed === 0
      ? '이 가운데 종료된 알림은 아직 없습니다.'
      : `이 가운데 종료된 알림은 ${closed}건입니다 (${counted(reasons)}).`,
  ]
}

function silentTexts(rows: HouseholdStatusRow[], now: Date): string[] {
  const silent = rows.filter((row) => row.device_id === null || isDeviceOffline(row, now))
  if (silent.length === 0) return []
  return [
    `기기에서 지금 기록이 오지 않는 집은 ${silent.length}곳입니다: ${silent.map((row) => row.alias).join(', ')}.`,
  ]
}

/**
 * 오늘은 요약이 있는 답, 주간은 AI가 꺼진 답이다. 서버 없이도 두 모양을 모두 볼 수 있게 한다.
 * 오늘은 할 일이 남은 집이 둘 이상이면 마지막 집을 요약에서 빼고 notice에 적는다.
 */
export function mockBriefing(kind: BriefingKind, now: Date = new Date()): BriefingResult {
  const rows = householdStatusRows(now.getTime())
  const todo = rows.filter(needsAttention)
  const facts: BriefingFact[] = []
  const add = (household_id: string | null, texts: string[]) => {
    for (const text of texts) facts.push({ id: facts.length + 1, household_id, text })
  }

  const attention = todo.length > 0 ? `${todo.length}곳입니다` : '없습니다'
  add(null, [
    `${timeText(now)} 기준, 맡은 가구 ${rows.length}곳 가운데 지금 확인이 필요한 집은 ${attention}.`,
    ...silentTexts(rows, now),
    ...alertTexts(kind === 'daily' ? 2 : WEEK_DAYS, now),
  ])
  const headlines = facts.slice(0, -1)
  for (const row of rows) {
    add(row.household_id, currentTexts(row, now))
    if (kind === 'weekly') add(row.household_id, [activityText(row, now)])
  }
  if (kind === 'weekly') return { kind, summary: null, facts, notice: null, fallback: 'no_key' }

  const leftOut = todo.length > 1 ? todo.slice(-1) : []
  return {
    kind,
    summary: [
      ...headlines.map((fact) => ({ text: fact.text, facts: [fact.id] })),
      ...todo
        .filter((row) => !leftOut.includes(row))
        .map((row) => ({
          text: `${row.alias} 댁은 ${openAlerts(row).filter((alert) => alert.stage === 'agency').map(situation).join(' ')}`,
          facts: facts.filter((fact) => fact.household_id === row.household_id).map((fact) => fact.id),
        })),
    ],
    facts,
    notice:
      leftOut.length > 0
        ? `위 요약에 상황을 적지 않은 집: ${leftOut
            .map((row) => {
              const alert = openAlerts(row).find((item) => item.stage === 'agency')
              return `${row.alias} (${alert ? `${KIND_TEXT[alert.kind]}, ` : ''}기관 단계)`
            })
            .join(', ')}. 아래 사실 문장에서 확인해 주세요.`
        : null,
    fallback: null,
  }
}

const EXAMPLES = [
  '이렇게 물어볼 수 있습니다.',
  '- 지금 확인이 필요한 집은?',
  '- (집 별칭)은 지금 어때?',
  '- 이번 주 알림을 정리해 줘',
  '- (집 별칭)의 최근 활동은?',
  '- 방문 결과가 아직 없는 집은?',
]

/** 정해진 질문의 모양 (별칭, 빈칸, 문장 부호를 뺀 글). 이 모양이 아니면 답하지 않고 119가 있는 안내를 준다. */
const QUESTIONS = {
  attention: /^(지금)?확인(이필요한|할)(집|가구|곳)(은|이)?(어디야|어디예요)?$/,
  weekly_alerts: /^(이번주|최근7일)?알림(을|은)?(정리|요약)?(해줘|해주세요|알려줘)?$/,
  visit_pending: /^방문결과가(아직)?없는(집|가구|곳)(은|이)?$/,
  household_status: /^(의|은|는)?(지금|현재)?(상태(는|가)?)?(어때|어때요|알려줘)?$/,
  activity: /^(의|은|는)?(최근|요즘)?(활동|움직임)(은|이)?(어때|어때요|줄었어|알려줘)?$/,
}

export function mockChat(question: string, now: Date = new Date()): ChatResult {
  const rows = householdStatusRows(now.getTime())
  const named = rows.filter((row) => question.includes(row.alias))
  const rest = named
    .reduce((text, row) => text.replaceAll(row.alias, ''), question)
    .replace(/[\s?!.,~]/g, '')
  const attention = () => {
    const todo = rows.filter(needsAttention)
    return [
      todo.length > 0
        ? `지금 확인이 필요한 집은 ${todo.length}곳입니다.`
        : '기관 단계 알림이 열린 집은 없습니다.',
      ...todo.flatMap((row) => currentTexts(row, now)),
      ...silentTexts(rows, now),
    ]
  }
  const reply = (intent: ChatResult['intent'], answer: string[]): ChatResult => ({
    intent,
    by: intent === 'unknown' ? 'none' : 'rule',
    answer,
    fallback: intent === 'unknown' ? 'no_key' : null,
  })

  if (/119|쓰러|넘어[지졌진]|못일어|의식|숨|가슴|다치|다쳤|불이/.test(rest)) {
    return reply('emergency', [
      '위급하면 지금 바로 119에 전화해 주세요. 이 서비스는 쓰러짐이나 몸 상태를 알 수 없습니다. 아래는 기기가 기록한 상태입니다.',
      ...(named.length > 0 ? named.flatMap((row) => statusTexts(row, now)) : attention()),
    ])
  }
  if (named.length > 0) {
    if (QUESTIONS.activity.test(rest)) {
      return reply(
        'activity',
        named.flatMap((row) => [...currentTexts(row, now), activityText(row, now)]),
      )
    }
    if (QUESTIONS.household_status.test(rest)) {
      return reply('household_status', named.flatMap((row) => statusTexts(row, now)))
    }
  } else if (QUESTIONS.visit_pending.test(rest)) {
    const waiting = alerts.filter(awaitsVisit)
    return reply(
      'visit_pending',
      waiting.length === 0
        ? ['방문을 요청하고 방문 결과를 기다리는 알림은 없습니다.']
        : waiting.map((alert) => {
            const alias = rows.find((row) => row.household_id === alert.household_id)?.alias
            return `${alias}: 방문을 요청했고 방문 결과는 아직 없습니다 (${KIND_TEXT[alert.kind]} 알림).`
          }),
    )
  } else if (QUESTIONS.weekly_alerts.test(rest)) {
    return reply('weekly_alerts', ['맡은 집 모두를 센 것입니다.', ...alertTexts(WEEK_DAYS, now)])
  } else if (QUESTIONS.attention.test(rest)) {
    return reply('attention', attention())
  }
  return reply('unknown', [
    '무엇을 묻는지 알기 어렵습니다. 위급하면 지금 바로 119에 전화해 주세요. 집의 별칭과 궁금한 것을 넣어 다시 물어 주세요.',
    ...EXAMPLES,
  ])
}
