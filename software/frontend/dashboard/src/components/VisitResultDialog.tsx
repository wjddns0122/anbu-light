import { useEffect, useId, useRef, useState, type FormEvent } from 'react'
import { ALERT_KIND_LABEL, CLOSE_REASON_LABEL } from '../data/alert-labels.ts'
import { formatHourMinute } from '../data/format.ts'
import { now } from '../data/mock.ts'
import { STATUS_ICON, STATUS_LABEL } from '../data/status.ts'
import type { Alert, CloseReason, Household } from '../data/types.ts'
import Icon from './Icon.tsx'
import type { IconName } from './icons.ts'
import SegmentedControl from './SegmentedControl.tsx'
import './VisitResultDialog.css'

/** 방문해서 만난 사람. */
export type MetWith = 'self' | 'family' | 'neighbor' | 'none'

/** 대화상자에서 저장하는 방문 결과. reason이 알림의 종료 사유로 남는다. */
export type VisitResult = {
  reason: CloseReason
  /** "2026-12-30 10:20" (KST). */
  visitedAt: string
  metWith: MetWith
  memo: string
  notifyGuardian: boolean
}

type VisitResultDialogProps = {
  open: boolean
  household: Household
  /** 방문 결과로 닫을 알림. */
  alert: Alert
  /** 취소·닫기(X, Esc)로 닫혔을 때. */
  onClose: () => void
  onSave: (result: VisitResult) => void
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

const MET_WITH_OPTIONS = [
  { value: 'self', label: '본인' },
  { value: 'family', label: '가족' },
  { value: 'neighbor', label: '이웃' },
  { value: 'none', label: '못 만남' },
] as const

const VISITED_AT_PATTERN = '\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}'

// sv-SE 표기가 "2026-12-30 10:20" 꼴이라 그대로 쓴다. 시각은 한국 시간.
const visitedAtFormat = new Intl.DateTimeFormat('sv-SE', {
  timeZone: 'Asia/Seoul',
  dateStyle: 'short',
  timeStyle: 'short',
})

/**
 * D4 방문 결과 입력 (PRD F6). 고른 결과가 알림의 종료 사유가 된다.
 * 서버가 아직 없어 저장하면 값을 부모에게 넘기기만 한다.
 */
function VisitResultDialog({ open, household, alert, onClose, onSave }: VisitResultDialogProps) {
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
          onCancel={onClose}
          onSave={onSave}
        />
      ) : null}
    </dialog>
  )
}

type VisitResultFormProps = {
  titleId: string
  household: Household
  alert: Alert
  onCancel: () => void
  onSave: (result: VisitResult) => void
}

function VisitResultForm({ titleId, household, alert, onCancel, onSave }: VisitResultFormProps) {
  const [reason, setReason] = useState<CloseReason | null>(null)
  const [reasonMissing, setReasonMissing] = useState(false)
  const [visitedAt, setVisitedAt] = useState(() => visitedAtFormat.format(now))
  const [metWith, setMetWith] = useState<MetWith>('self')
  const [memo, setMemo] = useState('')
  const [notifyGuardian, setNotifyGuardian] = useState(true)

  const firstReasonRef = useRef<HTMLInputElement>(null)
  const reasonLabelId = useId()
  const reasonErrorId = useId()
  const visitedAtId = useId()
  const metWithLabelId = useId()
  const memoId = useId()
  const memoHintId = useId()

  const guardian = household.guardians[0]
  const acknowledged = alert.actions.find((action) => action.type === 'acknowledged')
  const summary = [
    household.alias,
    `${alert.id} ${ALERT_KIND_LABEL[alert.kind]}`,
    `${formatHourMinute(alert.created_at)} 발생`,
    acknowledged ? `${acknowledged.by} ${formatHourMinute(acknowledged.at)} 확인` : null,
  ]
    .filter(Boolean)
    .join(' · ')

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (reason === null) {
      setReasonMissing(true)
      firstReasonRef.current?.focus()
      return
    }
    onSave({
      reason,
      visitedAt,
      metWith,
      memo: memo.trim(),
      notifyGuardian: guardian ? notifyGuardian : false,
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
        <button type="button" className="visit-dialog-close" aria-label="닫기" onClick={onCancel}>
          <Icon name="x" size={18} />
        </button>
      </div>

      <div className="visit-field visit-field--wide">
        <p id={reasonLabelId} className="visit-label">
          결과 <span className="visit-label-note">· 고른 결과가 종료 사유로 남아요</span>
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
              id={visitedAtId}
              type="text"
              inputMode="numeric"
              autoComplete="off"
              required
              pattern={VISITED_AT_PATTERN}
              title="2026-12-30 10:20 처럼 적어 주세요"
              placeholder="2026-12-30 10:20"
              value={visitedAt}
              onChange={(event) => setVisitedAt(event.target.value)}
            />
          </div>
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
          maxLength={500}
          aria-describedby={memoHintId}
          placeholder="예: 현관에서 만나 이야기 나눔. 감기 기운이 있어 내일 다시 전화하기로 함."
          value={memo}
          onChange={(event) => setMemo(event.target.value)}
        />
        {/* 개인정보를 남기지 않도록 입력칸 바로 아래에서 알린다. */}
        <p id={memoHintId} className="visit-hint">
          실명·주소·연락처는 쓰지 마세요.
        </p>
      </div>

      {guardian ? (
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
          {guardian.name}에게 결과 알림 보내기
        </label>
      ) : null}

      <hr className="visit-divider" />

      <div className="visit-dialog-foot">
        <p className="visit-dialog-119">
          <Icon name="siren" size={14} />
          위급하면 119 먼저
        </p>
        <div className="visit-dialog-spacer" />
        <button type="button" className="visit-button visit-button--outline" onClick={onCancel}>
          취소
        </button>
        <button type="submit" className="visit-button visit-button--primary">
          <Icon name="check" size={16} />
          저장하고 알림 닫기
        </button>
      </div>
    </form>
  )
}

export default VisitResultDialog
