import { useEffect, useRef, useState } from 'react'
import { alertTime } from '../data/alert-view.ts'
import type { AlertWithActions, Guardian, HouseholdStatusRow } from '../data/db.ts'
import {
  formatHumidity,
  formatPhone,
  formatRecent,
  formatTemp,
  formatTime,
} from '../data/format.ts'
import Icon from './Icon.tsx'
import type { IconName } from './icons.ts'
import './EmergencyAlertDialog.css'

/** 담당자가 비상 창에서 고른 처리. */
export type EmergencyResponse = 'acknowledged' | 'visit_requested'

type EmergencyAlertDialogProps = {
  alert: AlertWithActions
  /** 그 가구의 지금 상태. 아직 읽지 못했으면 null. */
  household: HouseholdStatusRow | null
  /** 그 가구의 보호자와 연락처. */
  guardians: Guardian[]
  /** 기준 시각 ("N분째" 계산용). */
  now: Date
  /** 서버에 처리를 보내는 중. */
  busy: boolean
  /** 처리에 실패했으면 그 까닭. */
  error: string | null
  /** 담당자가 "확인했어요" 또는 "방문 요청"을 눌렀을 때. */
  onRespond: (response: EmergencyResponse) => void
  /** 처리에 실패했을 때 창을 닫는다. */
  onDismiss: () => void
}

type Reading = {
  icon: IconName
  /** 아이콘 색 (CSS 색 또는 var()). */
  color: string
  label: string
  value: string
}

/**
 * D8 비상 알림 도착 (PRD F6). 비상 버튼 알림이 오면 화면 위에 뜬다.
 * 담당자가 처리를 고를 때까지 닫히지 않는다 (Esc로 닫지 못한다).
 */
function EmergencyAlertDialog({
  alert,
  household,
  guardians,
  now,
  busy,
  error,
  onRespond,
  onDismiss,
}: EmergencyAlertDialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null)
  const confirmRef = useRef<HTMLButtonElement>(null)
  const [contactShown, setContactShown] = useState(false)

  useEffect(() => {
    const dialog = dialogRef.current
    if (dialog && !dialog.open) dialog.showModal()
    // 처음 초점은 "확인했어요"에 둔다. 창이 뜨자마자 Enter를 눌러도 방문 요청이 나가지 않게 한다.
    confirmRef.current?.focus()
    return () => dialog?.close()
  }, [])

  const alias = household?.alias ?? '가구'
  // 연락처가 있는 보호자를 먼저 안내한다.
  const guardian = guardians.find((item) => item.phone !== null) ?? guardians[0]
  const guardianName = guardian ? (guardian.display_name ?? '보호자') : null
  const waitedMinutes =
    Math.max(0, Math.floor((now.getTime() - new Date(alert.created_at).getTime()) / 60000)) + 1

  const readings: Reading[] = [
    {
      icon: 'activity',
      color: 'var(--chart-2)',
      label: '마지막 움직임',
      value: formatRecent(household?.last_motion_at, now),
    },
    {
      icon: 'thermometer',
      color: 'var(--chart-1)',
      label: '실내 온도',
      value: formatTemp(household?.temp_c),
    },
    {
      icon: 'droplets',
      color: 'var(--chart-3)',
      label: '습도',
      value: formatHumidity(household?.humidity),
    },
    {
      icon: 'wifi',
      color: 'var(--green-600)',
      label: '마지막 수신',
      value: formatRecent(household?.last_seen_at, now),
    },
  ]

  return (
    <dialog
      ref={dialogRef}
      className="emergency-dialog"
      role="alertdialog"
      aria-labelledby="emergency-dialog-title"
      aria-describedby="emergency-dialog-description"
      onCancel={(event) => event.preventDefault()}
    >
      <div className="emergency-panel">
        <header className="emergency-panel-head">
          <span className="emergency-panel-icon">
            <Icon name="siren" size={20} />
          </span>
          <div className="emergency-panel-heading">
            <h2 id="emergency-dialog-title">
              {alert.test_mode ? '[시험] ' : ''}비상 버튼 · {alias}
            </h2>
            <p>
              {formatTime(alertTime(alert))} · {alert.device_id ?? '기기 정보 없음'} ·{' '}
              {waitedMinutes}분째 아무도 확인하지 않았어요
            </p>
          </div>
          <span className="emergency-panel-chip">
            <Icon name="bell" size={14} />
            알림음 울리는 중
          </span>
        </header>

        <div className="emergency-panel-body">
          <p id="emergency-dialog-description" className="emergency-panel-description">
            어르신이 기기의 큰 버튼을 3초 동안 눌렀어요. 비상은 30분을 기다리지 않고 보호자와
            기관에 같이 알려요.
          </p>

          <dl className="emergency-readings">
            {readings.map((reading) => (
              <div key={reading.label} className="emergency-reading">
                <dt>
                  <span style={{ color: reading.color }}>
                    <Icon name={reading.icon} size={14} />
                  </span>
                  {reading.label}
                </dt>
                <dd>{reading.value}</dd>
              </div>
            ))}
          </dl>

          <section className="emergency-steps" aria-labelledby="emergency-steps-title">
            <h3 id="emergency-steps-title">이렇게 해 주세요</h3>
            <ol>
              <li className="emergency-step emergency-step--first">
                <span className="emergency-step-number">1</span>
                위급해 보이면 먼저 119에 신고
              </li>
              <li className="emergency-step">
                <span className="emergency-step-number">2</span>
                {guardianName ?? '보호자'}에게 전화해 상황 확인
              </li>
              <li className="emergency-step">
                <span className="emergency-step-number">3</span>
                연락이 안 되면 방문 요청
              </li>
            </ol>
          </section>

          <div className="emergency-actions">
            {guardian ? (
              <button
                type="button"
                className="emergency-button"
                aria-expanded={contactShown}
                onClick={() => setContactShown((shown) => !shown)}
              >
                <Icon name="phone" size={18} />
                {contactShown ? '연락처 숨기기' : `${guardianName} 연락처 보기`}
              </button>
            ) : null}
            <button
              type="button"
              className="emergency-button"
              disabled={busy}
              onClick={() => onRespond('visit_requested')}
            >
              <Icon name="user-round" size={18} />
              방문 요청
            </button>
            <button
              ref={confirmRef}
              type="button"
              className="emergency-button emergency-button--primary"
              disabled={busy}
              onClick={() => onRespond('acknowledged')}
            >
              <Icon name="check" size={18} />
              {busy ? '보내는 중…' : '확인했어요'}
            </button>
          </div>

          {contactShown ? (
            <ul className="emergency-contacts" aria-label="보호자 연락처">
              {guardians.map((item) => (
                <li key={item.member_id}>
                  <strong>{item.display_name ?? '보호자'}</strong>
                  {item.phone ? (
                    <a href={`tel:${item.phone}`}>{formatPhone(item.phone)}</a>
                  ) : (
                    <span>연락처가 등록되지 않았어요</span>
                  )}
                </li>
              ))}
            </ul>
          ) : null}

          {error ? (
            <p className="emergency-error" role="alert">
              <Icon name="triangle-alert" size={14} />
              <span>{error}</span>
              <button type="button" onClick={onDismiss}>
                창 닫기
              </button>
            </p>
          ) : null}

          <p className="emergency-panel-footnote">
            <Icon name="info" size={14} />
            확인하면 이 창이 닫히고, 보호자 앱에 "담당자 확인"이 표시돼요.
          </p>
        </div>
      </div>

      {/* 다른 탭을 보고 있어도 알 수 있게 브라우저 알림도 같이 띄운다 (지금은 화면 안 표시만). */}
      <div className="emergency-toast" role="status">
        <span className="emergency-toast-icon">
          <Icon name="siren" size={14} />
        </span>
        <div className="emergency-toast-text">
          <strong>안부등 · 비상</strong>
          <span>{alias} 비상 버튼 · 다른 탭에서도 보여요</span>
        </div>
      </div>
    </dialog>
  )
}

export default EmergencyAlertDialog
