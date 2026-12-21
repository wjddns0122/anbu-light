// 시간대별 활동(`hourly_activity`)을 시간 칸으로 보일 때의 규칙.
// 기준: software/ai/docs/A1_시간대별_집계_설계.md 5.3절 (I3 7절이 확정). 위에서부터 처음 맞는 줄 하나만 쓴다.
// 기록이 비면 "움직임 없음"이 아니라 "기록 없음"이다 (PRD 7장: 연결 끊김일 수 있다).
import type { DeviceAssignmentRow, HourlyActivityRow } from './db.ts'
import { formatHourMinute, startOfKstHour } from './format.ts'

const MINUTE_MS = 60 * 1000
const HOUR_MS = 60 * MINUTE_MS
const SLOT_MS = 5 * MINUTE_MS
const SLOTS = 12

export type HourCellKind =
  /** 1행: 설치 전 / 기기 없음. */
  | 'not_installed'
  /** 2행: 지금 시간 (진행 중). */
  | 'in_progress'
  /** 3행: 배정 칸이 하나도 없는 시간 (설치·이동만 있었다). */
  | 'boundary'
  /** 4행: 시험 모드. */
  | 'test'
  /** 5행: 기록 없음 (연결 끊김일 수 있음). */
  | 'no_record'
  /** 6행: 일부 시험 모드. */
  | 'partial_test'
  /** 7행: 일부 기록 없음. */
  | 'partial'
  /** 8행: 움직임 없음. */
  | 'no_motion'
  /** 9행: 움직임 n회. */
  | 'motion'

export type HourCell = {
  /** 그 시간이 시작되는 순간. */
  hour: Date
  kind: HourCellKind
  /** 막대로 그릴 움직임 횟수. 그릴 기록이 없으면 null (0과 다르다). */
  motion: number | null
  /** 그 시간의 기록. 없으면 null. */
  row: HourlyActivityRow | null
  /** 화면에 보일 글 (예: "움직임 4회", "일부 기록 없음 (15분)"). */
  label: string
}

type Span = { from: number; to: number }

/** 가구의 배정 구간 (길이 0 구간은 뺀다). 끝이 없으면 지금까지. */
function assignmentSpans(assignments: DeviceAssignmentRow[], now: number): Span[] {
  return assignments
    .map((item) => ({
      from: new Date(item.valid_from).getTime(),
      to: item.valid_to === null ? Math.max(now, new Date(item.valid_from).getTime() + 1) : new Date(item.valid_to).getTime(),
    }))
    .filter((span) => span.to > span.from)
}

const bit = (mask: number, index: number) => (mask >> index) & 1

/**
 * 한 가구의 최근 `hours`시간을 시간 칸으로 만든다 (오래된 시간부터, 마지막이 지금 시간).
 * `rows`와 `assignments`는 그 가구의 것만 준다.
 */
export function hourCells(
  rows: HourlyActivityRow[],
  assignments: DeviceAssignmentRow[],
  hours: number,
  now: Date,
): HourCell[] {
  const nowTime = now.getTime()
  const currentHour = startOfKstHour(now).getTime()
  const spans = assignmentSpans(assignments, nowTime)
  const rowByHour = new Map(rows.map((row) => [new Date(row.hour).getTime(), row]))

  return Array.from({ length: hours }, (_, index) => {
    const start = currentHour - (hours - 1 - index) * HOUR_MS
    const end = start + HOUR_MS
    const row = rowByHour.get(start) ?? null
    const cell = (kind: HourCellKind, motion: number | null, label: string): HourCell => ({
      hour: new Date(start),
      kind,
      motion,
      row,
      label,
    })

    // 1행
    const overlapping = spans.filter((span) => span.from < end && span.to > start)
    if (overlapping.length === 0) return cell('not_installed', null, '설치 전 / 기기 없음')

    // 설치·이동 표시: 배정 구간의 시작이나 끝이 이 시간 안에 있으면 함께 보인다.
    const edges = overlapping
      .flatMap((span) => [span.from, span.to])
      .filter((time) => time > start && time < end && time < nowTime)
    const moved = edges.length > 0 ? `설치·이동 ${formatHourMinute(new Date(edges[0]))}` : null
    const withMoved = (label: string) => (moved ? `${label} · ${moved}` : label)

    // 2행
    if (start === currentHour) {
      return cell('in_progress', row ? row.motion : null, withMoved('진행 중'))
    }

    // 배정 칸: 배정 구간이 칸 전체를 덮는 5분 칸.
    const assigned = Array.from({ length: SLOTS }, (_, slot) => {
      const slotStart = start + slot * SLOT_MS
      return spans.some((span) => span.from <= slotStart && span.to >= slotStart + SLOT_MS)
    })
    const assignedCount = assigned.filter(Boolean).length

    // 3행
    if (assignedCount === 0) {
      const parts = [moved ?? '설치·이동']
      if (row && row.test_n > 0) parts.push('시험 모드')
      if (row && row.motion > 0) parts.push(`움직임 ${row.motion}회`)
      return cell('boundary', row && row.motion > 0 ? row.motion : null, parts.join(' · '))
    }

    const recorded = row !== null && row.covered_min > 0
    // 4행, 5행
    if (!recorded) {
      return row !== null && row.test_n > 0
        ? cell('test', null, withMoved('시험 모드'))
        : cell('no_record', null, withMoved('기록 없음 (연결 끊김일 수 있음)'))
    }

    // 빈 칸: 배정 칸 가운데 기록이 없거나 빠진 기록이 있을 수 있는 칸.
    const empty = assigned.filter(
      (isAssigned, slot) =>
        isAssigned && (bit(row.alive_slots, slot) === 0 || bit(row.lost_slots, slot) === 1),
    ).length

    // 6행, 7행
    if (empty > 0) {
      return row.test_n > 0
        ? cell('partial_test', row.motion, withMoved(`일부 시험 모드 · 움직임 ${row.motion}회`))
        : cell(
            'partial',
            row.motion,
            withMoved(`일부 기록 없음 (${empty * 5}분) · 움직임 ${row.motion}회`),
          )
    }

    // 8행, 9행
    return row.motion === 0
      ? cell('no_motion', 0, withMoved('움직임 없음'))
      : cell('motion', row.motion, withMoved(`움직임 ${row.motion}회`))
  })
}

export type ActivitySummary = {
  /** 움직임 횟수의 합. 기록이 있는 시간이 하나도 없으면 null ("기록 없음"). */
  motion: number | null
  /** 대상 시간 수: 배정 구간과 겹치는 지난 시간 (진행 중인 시간은 뺀다). */
  targetHours: number
  /** 대상 시간 가운데 기록이 없는 시간 수 (시험 모드였던 시간도 들어 있다). */
  missingHours: number
  /** 기록이 없는 시간 가운데 시험 모드였던 시간 수. */
  testHours: number
  /** 기록으로 덮인 비율 (0~1). 대상 시간이 없으면 null. */
  coverage: number | null
}

/** 여러 시간을 묶은 값 (A1 설계 5.3절 A1-3): 빈 시간을 0으로 채우지 않고, 빠진 시간 수를 함께 준다. */
export function summarizeCells(cells: HourCell[]): ActivitySummary {
  const target = cells.filter((cell) => cell.kind !== 'not_installed' && cell.kind !== 'in_progress')
  const recorded = target.filter((cell) => cell.row !== null && cell.row.covered_min > 0)
  // 지금 시간도 통계 기록이 있을 때만 센다 (시험 모드 기록만 있으면 움직임을 알 수 없다).
  const current = cells.find((cell) => cell.kind === 'in_progress')
  const currentRow = current?.row && current.row.covered_min > 0 ? current.row : null
  const hasAny = recorded.length > 0 || currentRow !== null
  const coveredMin = recorded.reduce((sum, cell) => sum + (cell.row?.covered_min ?? 0), 0)

  return {
    motion: hasAny
      ? recorded.reduce((sum, cell) => sum + (cell.row?.motion ?? 0), 0) + (currentRow?.motion ?? 0)
      : null,
    targetHours: target.length,
    missingHours: target.length - recorded.length,
    testHours: target.filter((cell) => cell.kind === 'test').length,
    coverage: target.length > 0 ? coveredMin / (target.length * 60) : null,
  }
}

/** "최근 24시간 움직임 감지 31회 (기록 없는 시간 4시간)" 같은 한 줄. */
export function describeSummary(summary: ActivitySummary, hours: number): string {
  const notes = missingNotes(summary)
  if (summary.motion === null) {
    return `최근 ${hours}시간 기록 없음${summary.testHours > 0 ? ` (시험 모드 ${summary.testHours}시간)` : ''}`
  }
  return `최근 ${hours}시간 움직임 감지 ${summary.motion}회${notes.length > 0 ? ` (${notes.join(', ')})` : ''}`
}

/** 빠진 시간을 까닭별로 적은 글. 예: ["기록 없는 시간 3시간", "시험 모드 2시간"]. */
export function missingNotes(summary: ActivitySummary): string[] {
  const plain = summary.missingHours - summary.testHours
  return [
    ...(plain > 0 ? [`기록 없는 시간 ${plain}시간`] : []),
    ...(summary.testHours > 0 ? [`시험 모드 ${summary.testHours}시간`] : []),
  ]
}
