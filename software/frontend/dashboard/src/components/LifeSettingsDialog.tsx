import { useEffect, useId, useRef, useState, type FormEvent } from 'react'
import type { HouseholdSettingsInput, HouseholdSettingsRow } from '../data/db.ts'
import { formatDuration } from '../data/household-detail-view.ts'
import {
  AWAY_QUICK_OPTIONS,
  IDLE_LIMIT_OPTIONS,
  SETTINGS_STEP_MIN,
  checkSettings,
  draftFrom,
  formatAwayUntil,
  initialCustomAway,
  nightLengthMin,
  resolveAway,
  type AwayChoice,
  type SettingsProblems,
} from '../data/life-settings.ts'
import Icon from './Icon.tsx'
import SegmentedControl from './SegmentedControl.tsx'
import './LifeSettingsDialog.css'

type LifeSettingsDialogProps = {
  open: boolean
  /** 가구 별칭 (제목 아래에 보인다). */
  alias: string
  /** 지금 값 (처음 값으로 쓴다). */
  settings: HouseholdSettingsRow
  /** 기준 시각 (외출·부재 미리 보기와 빠른 선택에 쓴다). */
  now: Date
  /** 서버에 저장하는 중. */
  saving: boolean
  /** 저장에 실패했으면 그 까닭. */
  error: string | null
  /** 취소·닫기(X, Esc)로 닫혔을 때. */
  onClose: () => void
  onSave: (input: HouseholdSettingsInput) => void
}

/**
 * 생활 시간 바꾸기 (F15). 보호자 앱의 C6 생활 시간과 같은 값을 같은 서버 함수
 * (`update_household_settings`)로 바꾼다. 저장은 부모가 하고, 끝나면 부모가 닫는다.
 */
function LifeSettingsDialog({ open, ...props }: LifeSettingsDialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null)
  const titleId = useId()

  useEffect(() => {
    const dialog = dialogRef.current
    if (!dialog) return
    if (open && !dialog.open) dialog.showModal()
    if (!open && dialog.open) dialog.close()
  }, [open])

  return (
    <dialog
      ref={dialogRef}
      className="life-dialog"
      aria-labelledby={titleId}
      onClose={props.onClose}
    >
      {/* 열 때마다 지금 값에서 다시 시작하도록 열렸을 때만 그린다. */}
      {open ? <LifeSettingsForm titleId={titleId} {...props} /> : null}
    </dialog>
  )
}

const HOURS = Array.from({ length: 24 }, (_, hour) => hour)
const MINUTES = Array.from({ length: 60 / SETTINGS_STEP_MIN }, (_, index) => index * SETTINGS_STEP_MIN)

const IDLE_OPTIONS = IDLE_LIMIT_OPTIONS.map((minutes) => ({
  value: String(minutes),
  label: formatDuration(minutes),
}))

type ClockSelectProps = {
  /** 화면 읽기 도구용 이름 (예: "주무시기 시작"). */
  label: string
  minutes: number
  disabled: boolean
  invalid: boolean
  onChange: (minutes: number) => void
}

/** 시·분(10분 단위)을 고르는 두 칸. 10분 단위 밖의 값은 고를 수 없다. */
function ClockSelect({ label, minutes, disabled, invalid, onChange }: ClockSelectProps) {
  const hour = Math.floor(minutes / 60)
  const minute = minutes % 60
  return (
    <span className="life-clock" role="group" aria-label={label}>
      <select
        className="life-select"
        aria-label={`${label} 시`}
        aria-invalid={invalid}
        value={hour}
        disabled={disabled}
        onChange={(event) => onChange(Number(event.target.value) * 60 + minute)}
      >
        {HOURS.map((item) => (
          <option key={item} value={item}>
            {String(item).padStart(2, '0')}시
          </option>
        ))}
      </select>
      <select
        className="life-select"
        aria-label={`${label} 분`}
        aria-invalid={invalid}
        value={minute}
        disabled={disabled}
        onChange={(event) => onChange(hour * 60 + Number(event.target.value))}
      >
        {MINUTES.map((item) => (
          <option key={item} value={item}>
            {String(item).padStart(2, '0')}분
          </option>
        ))}
      </select>
    </span>
  )
}

type LifeSettingsFormProps = Omit<LifeSettingsDialogProps, 'open'> & { titleId: string }

function LifeSettingsForm({
  titleId,
  alias,
  settings,
  now,
  saving,
  error,
  onClose,
  onSave,
}: LifeSettingsFormProps) {
  const [initial] = useState(() => draftFrom(settings, now))
  const [nightFrom, setNightFrom] = useState(initial.nightFromMin)
  const [nightTo, setNightTo] = useState(initial.nightToMin)
  const [idle, setIdle] = useState(String(initial.idleLimitMin))
  const [away, setAway] = useState<AwayChoice>(() =>
    initial.awayUntil ? { kind: 'keep' } : { kind: 'none' },
  )
  const [problems, setProblems] = useState<SettingsProblems>({})

  const customRef = useRef<HTMLInputElement>(null)
  const nightLabelId = useId()
  const nightErrorId = useId()
  const idleLabelId = useId()
  const idleErrorId = useId()
  const awayLabelId = useId()
  const awayErrorId = useId()
  const customId = useId()

  // 고른 외출·부재가 언제까지인지 미리 보인다.
  const preview = resolveAway(away, initial.awayUntil, now)
  const awayStatus =
    'problem' in preview
      ? away.kind === 'custom'
        ? '날짜를 적어 주세요'
        : preview.problem
      : preview.at
        ? `${formatAwayUntil(preview.at)} 확인을 쉬어요`
        : '부재 없음 · 집에 계심'

  function chooseAway(choice: AwayChoice) {
    setAway(choice)
    setProblems((current) => ({ ...current, away: undefined }))
  }

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    // 창을 연 뒤 시간이 흘렀을 수 있어서 누른 순간을 기준으로 다시 본다.
    const at = new Date()
    const resolved = resolveAway(away, initial.awayUntil, at)
    const checked = checkSettings(
      settings.household_id,
      {
        nightFromMin: nightFrom,
        nightToMin: nightTo,
        idleLimitMin: Number(idle),
        awayUntil: 'at' in resolved ? resolved.at : null,
      },
      at,
    )
    const found: SettingsProblems = 'problems' in checked ? { ...checked.problems } : {}
    if ('problem' in resolved) found.away = resolved.problem
    if (Object.keys(found).length > 0 || 'problems' in checked) {
      setProblems(found)
      if (found.away && away.kind === 'custom') customRef.current?.focus()
      return
    }
    setProblems({})
    onSave(checked.input)
  }

  return (
    <form className="life-dialog-form" onSubmit={handleSubmit} noValidate>
      <div className="life-dialog-head">
        <div className="life-dialog-heading">
          <h2 id={titleId} className="life-dialog-title">
            생활 시간 바꾸기
          </h2>
          <p className="life-dialog-summary">
            {alias} · 보호자 앱의 생활 시간과 같은 값이에요
          </p>
        </div>
        <button
          type="button"
          className="life-dialog-close"
          aria-label="닫기"
          disabled={saving}
          onClick={onClose}
        >
          <Icon name="x" size={18} />
        </button>
      </div>

      <p className="life-dialog-lead">어르신 생활에 맞춰 두면 잘못 울리는 알림이 줄어요.</p>

      {/* 주무시는 시간 */}
      <div className="life-field" role="group" aria-labelledby={nightLabelId}>
        <p id={nightLabelId} className="life-label">
          주무시는 시간{' '}
          <span className="life-label-note">· {formatDuration(nightLengthMin(nightFrom, nightTo))}</span>
        </p>
        <div className="life-night">
          <Icon name="moon" size={16} />
          <ClockSelect
            label="주무시기 시작"
            minutes={nightFrom}
            disabled={saving}
            invalid={problems.night !== undefined}
            onChange={(value) => {
              setNightFrom(value)
              setProblems((current) => ({ ...current, night: undefined }))
            }}
          />
          <span className="life-night-sep">~</span>
          <Icon name="clock" size={16} />
          <ClockSelect
            label="일어나시는 시간"
            minutes={nightTo}
            disabled={saving}
            invalid={problems.night !== undefined}
            onChange={(value) => {
              setNightTo(value)
              setProblems((current) => ({ ...current, night: undefined }))
            }}
          />
        </div>
        <p className="life-hint">
          <Icon name="info" size={14} />
          이 시간에는 움직임이 없어도 여쭤보지 않고 기기 불도 꺼요. 3~14시간, 10분 단위로 정해요.
        </p>
        {problems.night ? (
          <p id={nightErrorId} className="life-error" role="alert">
            {problems.night}
          </p>
        ) : null}
      </div>

      {/* 확인 시작 */}
      <div className="life-field">
        <p id={idleLabelId} className="life-label">
          확인 시작
        </p>
        <SegmentedControl
          label="확인 시작"
          options={IDLE_OPTIONS}
          value={idle}
          onChange={(value) => {
            setIdle(value)
            setProblems((current) => ({ ...current, idle: undefined }))
          }}
        />
        <p className="life-hint">
          <Icon name="info" size={14} />
          낮에 움직임이 이만큼 없으면 가족 목소리로 여쭤봐요. 짧을수록 빨리 알지만 잘못 울림이 늘어요.
        </p>
        {problems.idle ? (
          <p id={idleErrorId} className="life-error" role="alert">
            {problems.idle}
          </p>
        ) : null}
      </div>

      {/* 외출·부재 */}
      <div className="life-field" role="group" aria-labelledby={awayLabelId}>
        <p id={awayLabelId} className="life-label">
          외출·부재
        </p>
        <div className="life-away">
          <div className="life-away-status">
            <Icon name="log-out" size={16} />
            <strong
              className={
                'at' in preview && preview.at ? 'life-away-until life-away-until--on' : 'life-away-until'
              }
              aria-live="polite"
            >
              {awayStatus}
            </strong>
            {away.kind !== 'none' ? (
              <button
                type="button"
                className="life-away-end"
                disabled={saving}
                onClick={() => chooseAway({ kind: 'none' })}
              >
                부재 끝내기
              </button>
            ) : null}
          </div>
          <div className="life-chips" role="group" aria-label="외출·부재 끝 고르기">
            {AWAY_QUICK_OPTIONS.map((option) => (
              <button
                key={option.value}
                type="button"
                className="life-chip"
                aria-pressed={away.kind === 'quick' && away.option === option.value}
                disabled={saving}
                onClick={() => chooseAway({ kind: 'quick', option: option.value })}
              >
                {option.label}
              </button>
            ))}
            <button
              type="button"
              className="life-chip"
              aria-pressed={away.kind === 'custom'}
              disabled={saving}
              onClick={() =>
                chooseAway({
                  kind: 'custom',
                  text: initialCustomAway(
                    'at' in preview ? preview.at : initial.awayUntil,
                    now,
                  ),
                })
              }
            >
              날짜 고르기
            </button>
          </div>
          {away.kind === 'custom' ? (
            <div className="life-custom">
              <label htmlFor={customId} className="life-custom-label">
                끝 날짜·시각 (한국 시간)
              </label>
              <div className="life-input">
                <Icon name="clock" size={16} />
                <input
                  ref={customRef}
                  id={customId}
                  type="text"
                  inputMode="numeric"
                  autoComplete="off"
                  placeholder="2026-12-30 18:00"
                  aria-invalid={problems.away !== undefined}
                  aria-describedby={problems.away ? awayErrorId : undefined}
                  value={away.text}
                  disabled={saving}
                  onChange={(event) => chooseAway({ kind: 'custom', text: event.target.value })}
                />
              </div>
            </div>
          ) : null}
        </div>
        <p className="life-hint">
          <Icon name="info" size={14} />
          이 동안은 여쭤보지 않고 끊김 알림도 쉬어요. 비상 버튼과 온도 알림은 그대로예요. 30일 안으로
          정해요.
        </p>
        {problems.away ? (
          <p id={awayErrorId} className="life-error" role="alert">
            {problems.away}
          </p>
        ) : null}
      </div>

      {error ? (
        <p className="life-save-error" role="alert">
          <Icon name="triangle-alert" size={14} />
          {error}
        </p>
      ) : null}

      <hr className="life-divider" />

      <div className="life-dialog-foot">
        <p className="life-dialog-note">기기는 다음 전송 때 받아요</p>
        <div className="life-dialog-spacer" />
        <button
          type="button"
          className="life-button life-button--outline"
          disabled={saving}
          onClick={onClose}
        >
          취소
        </button>
        <button type="submit" className="life-button life-button--primary" disabled={saving}>
          <Icon name="check" size={16} />
          {saving ? '저장하는 중…' : '저장'}
        </button>
      </div>
    </form>
  )
}

export default LifeSettingsDialog
