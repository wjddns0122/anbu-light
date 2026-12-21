import { useEffect, useId, useRef, useState, type FormEvent } from 'react'
import { ALERT_KIND_LABEL, CLOSE_REASON_LABEL } from '../data/alert-labels.ts'
import { alertTime, firstResponse } from '../data/alert-view.ts'
import type {
  AlertWithActions,
  Guardian,
  HouseholdStatusRow,
  MetWith,
  VisitResultInput,
} from '../data/db.ts'
import { formatAlertNo } from '../data/format.ts'
import {
  MEMO_MAX_LENGTH,
  MET_WITH_OPTIONS,
  checkVisitedAt,
  formatKstMinute,
  formatWhen,
} from '../data/household-detail-view.ts'
import { STATUS_ICON, STATUS_LABEL } from '../data/status.ts'
import type { CloseReason } from '../data/types.ts'
import Icon from './Icon.tsx'
import type { IconName } from './icons.ts'
import SegmentedControl from './SegmentedControl.tsx'
import './VisitResultDialog.css'

type VisitResultDialogProps = {
  open: boolean
  household: HouseholdStatusRow
  /** 방문 결과를 남길 알림. 열려 있으면 고른 결과로 닫힌다. */
  alert: AlertWithActions
  /** 그 가구의 보호자 (결과 알림을 받을 사람). */
  guardians: Guardian[]
  /** 기준 시각 (방문 시각의 처음 값과 범위 확인에 쓴다). */
  now: Date
  /** 서버에 저장하는 중. */
  saving: boolean
  /** 저장에 실패했으면 그 까닭. */
  error: string | null
  /** 취소·닫기(X, Esc)로 닫혔을 때. */
  onClose: () => void
  onSave: (input: VisitResultInput) => void
}

type ReasonOption = {
  value: CloseReason
  description: string
  icon: IconName
  /** 아이콘 원의 색 묶음 (CSS에서 정한다). */
  tone: 'green' | 'blue' | 'red' | 'zinc' | 'amber'
}

/** 종료 사유 6가지 (PRD 5장). 이름은 CLOSE_REASON_LABEL을 쓴다. */
const REASON_OPTIONS: ReasonOption[] = [
  { value: 'normal', description: '만나서 괜찮음을 확인', icon: 'circle-check', tone: 'green' },
  { value: 'outing', description: '집에 안 계심', icon: 'log-out', tone: 'blue' },
  { value: 'hospital', description: '입원·진료 중', icon: 'activity', tone: 'blue' },
  { value: 'ems', description: '구급대 이송', icon: 'siren', tone: 'red' },
  { value: 'device_issue', description: '플러그·위치 등', icon: 'wifi-off', tone: 'zinc' },
  { value: 'false_alarm', description: '감지 오류 의심', icon: 'triangle-alert', tone: 'amber' },
]

const VISITED_AT_PATTERN = '\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}'

/**
 * D4 방문 결과 입력 (PRD F6). 고른 결과가 알림의 종료 사유가 된다.
 * 저장은 부모가 서버 함수(`submit_visit_result`, I3 6절)로 하고, 끝나면 부모가 닫는다.
 */
function VisitResultDialog({
  open,
  household,
  alert,
  guardians,
  now,
  saving,
  error,
  onClose,
  onSave,
}: VisitResultDialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null)
  const titleId = useId()

  useEffect(() => {
    const dialog = dialogRef.current
    if (!dialog) return
    if (open && !dialog.open) dialog.showModal()
    if (!open && dialog.open) dialog.close()
  }, [open])

  return (
    <dialog ref={dialogRef} className="visit-dialog" aria-labelledby={titleId} onClose={onClose}>
      {/* 열 때마다 입력값이 처음 상태로 돌아가도록 열렸을 때만 그린다. */}
      {open ? (
        <VisitResultForm
          titleId={titleId}
          household={household}
          alert={alert}
          guardians={guardians}
          now={now}
          saving={saving}
          error={error}
          onCancel={onClose}
          onSave={onSave}
        />
      ) : null}
    </dialog>
  )
}

type VisitResultFormProps = Omit<VisitResultDialogProps, 'open' | 'onClose'> & {
  titleId: string
  onCancel: () => void
}

function VisitResultForm({
  titleId,
  household,
  alert,
  guardians,
  now,
  saving,
  error,
  onCancel,
  onSave,
}: VisitResultFormProps) {
  const [reason, setReason] = useState<CloseReason | null>(null)
  const [reasonMissing, setReasonMissing] = useState(false)
  const [visitedAt, setVisitedAt] = useState(() => formatKstMinute(now))
  const [visitedAtProblem, setVisitedAtProblem] = useState<string | null>(null)
  const [metWith, setMetWith] = useState<MetWith>('self')
  const [memo, setMemo] = useState('')
  const [notifyGuardian, setNotifyGuardian] = useState(true)

  const firstReasonRef = useRef<HTMLInputElement>(null)
  const visitedAtRef = useRef<HTMLInputElement>(null)
  const reasonLabelId = useId()
  const reasonErrorId = useId()
  const visitedAtId = useId()
  const visitedAtErrorId = useId()
  const metWithLabelId = useId()
  const memoId = useId()
  const memoHintId = useId()

  const alreadyClosed = alert.state === 'closed'
  const response = firstResponse(alert)
  const summary = [
    household.alias,
    `${alert.test_mode ? '[시험] ' : ''}${formatAlertNo(alert.alert_no)} ${ALERT_KIND_LABEL[alert.kind]}`,
    `${formatWhen(alertTime(alert), now)} 발생`,
    response ? `${response.name} ${formatWhen(response.at, now)} 확인` : null,
  ]
    .filter(Boolean)
    .join(' · ')

  // 보호자가 한 명이면 이름을, 여러 명이면 "보호자"라고 쓴다.
  const notifyTarget =
    guardians.length === 1 ? (guardians[0].display_name ?? '보호자') : '보호자'

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (reason === null) {
      setReasonMissing(true)
      firstReasonRef.current?.focus()
      return
    }
    // 창을 연 뒤 시간이 흘렀을 수 있어서 누른 순간을 기준으로 다시 본다.
    const checked = checkVisitedAt(visitedAt, alert.created_at, new Date())
    if ('problem' in checked) {
      setVisitedAtProblem(checked.problem)
      visitedAtRef.current?.focus()
      return
    }
    onSave({
      alertId: alert.id,
      reason,
      // 오프셋(Z)을 붙인 ISO 8601로 보낸다 (I3 1절 2번).
      visitedAt: checked.at.toISOString(),
      metWith,
      memo: memo.trim(),
      notifyGuardian: guardians.length > 0 ? notifyGuardian : false,
    })
  }

  return (
    <form className="visit-dialog-form" onSubmit={handleSubmit}>
      <div className="visit-dialog-head">
        <div className="visit-dialog-heading">
          <div className="visit-dialog-title-row">
            <h2 id={titleId} className="visit-dialog-title">
              방문 결과 입력
            </h2>
            <span className="visit-dialog-badge">
              <Icon name={STATUS_ICON[household.status]} size={12} />
              {STATUS_LABEL[household.status]}
            </span>
          </div>
          <p className="visit-dialog-summary">{summary}</p>
        </div>
        <button
          type="button"
          className="visit-dialog-close"
          aria-label="닫기"
          disabled={saving}
          onClick={onCancel}
        >
          <Icon name="x" size={18} />
        </button>
      </div>

      <div className="visit-field visit-field--wide">
        <p id={reasonLabelId} className="visit-label">
          결과{' '}
          <span className="visit-label-note">
            {/* 이미 닫힌 알림은 종료 사유가 바뀌지 않고, 방문 결과만 따로 남는다 (I3 6절). */}
            {alreadyClosed
              ? `· 알림은 이미 종료됐어요${
                  alert.close_reason ? ` (종료 사유: ${CLOSE_REASON_LABEL[alert.close_reason]})` : ''
                }. 방문 결과는 따로 남아요`
              : '· 고른 결과가 종료 사유로 남아요'}
          </span>
        </p>
        <div
          className="visit-reasons"
          role="radiogroup"
          aria-labelledby={reasonLabelId}
          aria-describedby={reasonMissing ? reasonErrorId : undefined}
          aria-required="true"
        >
          {REASON_OPTIONS.map((option, index) => (
            <label key={option.value} className="visit-reason">
              <input
                ref={index === 0 ? firstReasonRef : undefined}
                className="visually-hidden"
                type="radio"
                name="visit-reason"
                value={option.value}
                checked={reason === option.value}
                onChange={() => {
                  setReason(option.value)
                  setReasonMissing(false)
                }}
              />
              <span className={`visit-reason-icon visit-reason-icon--${option.tone}`}>
                <Icon name={option.icon} size={14} />
              </span>
              <span className="visit-reason-text">
                <strong>{CLOSE_REASON_LABEL[option.value]}</strong>
                <span>{option.description}</span>
              </span>
            </label>
          ))}
        </div>
        {reasonMissing ? (
          <p id={reasonErrorId} className="visit-error" role="alert">
            결과를 하나 골라 주세요.
          </p>
        ) : null}
      </div>

      <div className="visit-row">
        <div className="visit-field">
          <label htmlFor={visitedAtId} className="visit-label">
            방문 시각
          </label>
          <div className="visit-input">
            <Icon name="clock" size={18} />
            <input
              ref={visitedAtRef}
              id={visitedAtId}
              type="text"
              inputMode="numeric"
              autoComplete="off"
              required
              pattern={VISITED_AT_PATTERN}
              title="2026-12-30 10:20 처럼 적어 주세요"
              placeholder="2026-12-30 10:20"
              aria-invalid={visitedAtProblem !== null}
              aria-describedby={visitedAtProblem ? visitedAtErrorId : undefined}
              value={visitedAt}
              onChange={(event) => {
                setVisitedAt(event.target.value)
                setVisitedAtProblem(null)
              }}
            />
          </div>
          {visitedAtProblem ? (
            <p id={visitedAtErrorId} className="visit-error" role="alert">
              {visitedAtProblem}
            </p>
          ) : null}
        </div>
        <div className="visit-field">
          <p id={metWithLabelId} className="visit-label">
            만난 사람
          </p>
          <SegmentedControl
            label="만난 사람"
            options={MET_WITH_OPTIONS}
            value={metWith}
            onChange={setMetWith}
          />
        </div>
      </div>

      <div className="visit-field visit-field--wide">
        <label htmlFor={memoId} className="visit-label">
          메모
        </label>
        <textarea
          id={memoId}
          className="visit-memo"
          maxLength={MEMO_MAX_LENGTH}
          aria-describedby={memoHintId}
          placeholder="예: 현관에서 만나 이야기 나눔. 내일 다시 전화하기로 함."
          value={memo}
          onChange={(event) => setMemo(event.target.value)}
        />
        {/* 개인정보를 남기지 않도록 입력칸 바로 아래에서 알린다 (I3 10절 2번: 보호자도 이 메모를 읽는다). */}
        <p id={memoHintId} className="visit-hint visit-hint--row">
          <span>실명·주소·연락처·건강 정보는 쓰지 마세요.</span>
          <span>
            {memo.length}/{MEMO_MAX_LENGTH}
          </span>
        </p>
      </div>

      {guardians.length > 0 ? (
        <label className="visit-check">
          <input
            className="visually-hidden"
            type="checkbox"
            checked={notifyGuardian}
            onChange={(event) => setNotifyGuardian(event.target.checked)}
          />
          <span className="visit-check-box">
            <Icon name="check" size={12} />
          </span>
          {notifyTarget}에게 결과 알림 보내기
        </label>
      ) : null}

      {error ? (
        <p className="visit-save-error" role="alert">
          <Icon name="triangle-alert" size={14} />
          {error}
        </p>
      ) : null}

      <hr className="visit-divider" />

      <div className="visit-dialog-foot">
        <p className="visit-dialog-119">
          <Icon name="siren" size={14} />
          위급하면 119 먼저
        </p>
        <div className="visit-dialog-spacer" />
        <button
          type="button"
          className="visit-button visit-button--outline"
          disabled={saving}
          onClick={onCancel}
        >
          취소
        </button>
        <button type="submit" className="visit-button visit-button--primary" disabled={saving}>
          <Icon name="check" size={16} />
          {saving ? '저장하는 중…' : alreadyClosed ? '결과 저장' : '저장하고 알림 닫기'}
        </button>
      </div>
    </form>
  )
}

export default VisitResultDialog
