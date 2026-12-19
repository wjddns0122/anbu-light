import { useEffect, useRef, useState } from 'react'
import { formatHumidity, formatTemp, formatTime } from '../data/format.ts'
import type { Alert, Household } from '../data/types.ts'
import Icon from './Icon.tsx'
import type { IconName } from './icons.ts'
import './EmergencyAlertDialog.css'

/** 담당자가 비상 창에서 고른 처리. */
export type EmergencyResponse = 'acknowledged' | 'visit_requested'

type EmergencyAlertDialogProps = {
  alert: Alert
  household: Household
  /** 기준 시각 ("N분째" 계산용). */
  now: Date
  /** 담당자가 "확인했어요" 또는 "방문 요청"을 눌렀을 때. */
  onRespond: (response: EmergencyResponse) => void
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
function EmergencyAlertDialog({ alert, household, now, onRespond }: EmergencyAlertDialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null)
  const [contactShown, setContactShown] = useState(false)

  useEffect(() => {
    const dialog = dialogRef.current
    if (dialog && !dialog.open) dialog.showModal()
    return () => dialog?.close()
  }, [])

  const guardian = household.guardians[0]
  const waitedMinutes =
    Math.floor((now.getTime() - new Date(alert.created_at).getTime()) / 60000) + 1

  const readings: Reading[] = [
    {
      icon: 'activity',
      color: 'var(--chart-2)',
      label: '마지막 움직임',
      value: formatTime(household.last_motion_at),
    },
    {
      icon: 'thermometer',
      color: 'var(--chart-1)',
      label: '실내 온도',
      value: formatTemp(household.env.temp_c),
    },
    {
      icon: 'droplets',
      color: 'var(--chart-3)',
      label: '습도',
      value: formatHumidity(household.env.humidity),
    },
    {
      icon: 'wifi',
      color: 'var(--green-600)',
      label: '마지막 수신',
      value: formatTime(household.last_seen_at),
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
            <h2 id="emergency-dialog-title">비상 버튼 · {household.alias}</h2>
            <p>
              {formatTime(alert.created_at)} · {household.device_id} · {waitedMinutes}분째 아무도
              확인하지 않았어요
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
                {guardian ? `${guardian.name}에게 전화해 상황 확인` : '보호자에게 전화해 상황 확인'}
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
                {contactShown ? `${guardian.name} ${guardian.phone}` : `${guardian.name} 연락처 보기`}
              </button>
            ) : null}
            <button
              type="button"
              className="emergency-button"
              onClick={() => onRespond('visit_requested')}
            >
              <Icon name="user-round" size={18} />
              방문 요청
            </button>
            <button
              type="button"
              className="emergency-button emergency-button--primary"
              onClick={() => onRespond('acknowledged')}
            >
              <Icon name="check" size={18} />
              확인했어요
            </button>
          </div>

          <p className="emergency-panel-footnote">
            <Icon name="info" size={14} />
            확인하면 알림음이 멈추고, 보호자 앱에 "담당자1 확인"이 표시돼요.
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
          <span>{household.alias} 비상 버튼 · 다른 탭에서도 보여요</span>
        </div>
      </div>
    </dialog>
  )
}

export default EmergencyAlertDialog
