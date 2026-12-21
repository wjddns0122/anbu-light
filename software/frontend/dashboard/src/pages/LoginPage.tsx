import { useState, type FormEvent } from 'react'
import { Navigate } from 'react-router-dom'
import Icon from '../components/Icon.tsx'
import type { IconName } from '../components/icons.ts'
import { isMockMode } from '../data/api.ts'
import { useAuth } from '../data/auth-context.ts'
import { describeError } from '../data/errors.ts'
import './LoginPage.css'

type ExampleRow = {
  tone: 'emergency' | 'alert' | 'offline'
  icon: IconName
  badge: string
  alias: string
  note: string
  time: string
}

// 로그인 전에는 실제 가구를 보여 주지 않는다. 소개용 예시 줄이다 (별칭만).
const EXAMPLE_ROWS: ExampleRow[] = [
  {
    tone: 'emergency',
    icon: 'siren',
    badge: '비상',
    alias: '상계동 A',
    note: '비상 버튼 · 6분 전',
    time: '09:59',
  },
  {
    tone: 'alert',
    icon: 'triangle-alert',
    badge: '알림',
    alias: '중계동 B',
    note: '대답 없음 · 보호자2 확인',
    time: '09:30',
  },
  {
    tone: 'offline',
    icon: 'wifi-off',
    badge: '연결 끊김',
    alias: '월계동 C',
    note: '4시간 넘게 소식 없음',
    time: '05:40',
  },
]

/**
 * D1 로그인 (PRD F2). 담당자 계정은 운영자가 만들고, 이메일로 받은 6자리 코드로 들어온다.
 * 코드가 맞아도 담당자 계정이 아니면 들여보내지 않는다 (I3 6절).
 */
function LoginPage() {
  const { state, notice, sendCode, verifyCode } = useAuth()
  const [step, setStep] = useState<'email' | 'code'>('email')
  const [email, setEmail] = useState('')
  const [code, setCode] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [resent, setResent] = useState(false)

  if (state.status === 'staff') return <Navigate to="/" replace />

  async function requestCode() {
    setBusy(true)
    setError(null)
    try {
      await sendCode(email.trim())
      setStep('code')
      return true
    } catch (problem) {
      setError(describeError(problem))
      return false
    } finally {
      setBusy(false)
    }
  }

  function handleEmailSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setResent(false)
    void requestCode()
  }

  async function handleCodeSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setBusy(true)
    setError(null)
    try {
      // 성공하면 로그인 상태가 바뀌어 위의 Navigate가 가구 목록으로 보낸다.
      await verifyCode(email.trim(), code)
    } catch (problem) {
      setError(describeError(problem))
      setCode('')
    } finally {
      setBusy(false)
    }
  }

  function backToEmail() {
    setStep('email')
    setCode('')
    setError(null)
    setResent(false)
  }

  // 방금 한 일의 오류가 먼저, 없으면 들어오지 못한 까닭(담당자 계정이 아님 등).
  const problem = error ?? notice

  return (
    <div className="login-page">
      <section className="login-intro" aria-label="안부등 소개">
        <div className="login-brand">
          <span className="login-logo">
            <Icon name="bell" size={18} />
          </span>
          <div className="login-brand-text">
            <strong>안부등</strong>
            <span>기관 대시보드</span>
          </div>
        </div>

        <div className="login-intro-body">
          <p className="login-headline">
            움직임이 끊긴 집을
            <br />
            먼저 보여 드려요
          </p>
          <p className="login-lead">
            보호자가 30분 안에 확인하지 못한 알림만 기관 목록 위로 올라와요. 비상 버튼은
            기다리지 않고 바로 표시돼요.
          </p>

          <div className="login-example">
            <div className="login-example-head">
              <div className="login-example-title">
                <strong>지금 확인이 필요한 가구</strong>
                <span>예시 화면</span>
              </div>
              <span className="login-example-time">10:05 기준</span>
            </div>
            <ul className="login-example-rows">
              {EXAMPLE_ROWS.map((row) => (
                <li key={row.alias} className="login-example-row">
                  <span className={`login-badge login-badge--${row.tone}`}>
                    <Icon name={row.icon} size={12} />
                    {row.badge}
                  </span>
                  <strong>{row.alias}</strong>
                  <span className="login-example-note">{row.note}</span>
                  <span className="login-example-at">{row.time}</span>
                </li>
              ))}
            </ul>
          </div>
        </div>

        <p className="login-privacy">
          <Icon name="shield-check" size={14} />
          어르신은 별칭으로만 보여요. 카메라·마이크 없이 움직임 횟수와 온습도만 받아요.
        </p>
      </section>

      <main className="login-main">
        <div className="login-form-box">
          <h1 className="login-title">담당자 로그인</h1>

          {isMockMode ? (
            <p className="login-mock" role="note">
              <Icon name="info" size={14} />
              예시 화면이에요. 서버에 연결하지 않아 메일을 보내지 않으니, 아무 이메일과 6자리
              숫자로 들어갈 수 있어요.
            </p>
          ) : null}
          {problem ? (
            <p className="login-error" role="alert">
              <Icon name="triangle-alert" size={14} />
              {problem}
            </p>
          ) : null}

          {step === 'email' ? (
            <form className="login-form" onSubmit={handleEmailSubmit}>
              <p className="login-description">
                기관에서 등록한 이메일로 6자리 코드를 보내 드려요.
              </p>
              <label className="login-label" htmlFor="login-email">
                이메일
              </label>
              <div className="login-input">
                <Icon name="mail" size={18} />
                <input
                  id="login-email"
                  type="email"
                  name="email"
                  autoComplete="email"
                  placeholder="name@agency.example"
                  value={email}
                  onChange={(event) => setEmail(event.target.value)}
                  required
                  autoFocus
                />
              </div>
              <button type="submit" className="login-submit" disabled={busy}>
                {busy ? '보내는 중…' : '코드 받기'}
              </button>
            </form>
          ) : (
            // 코드 입력 단계는 Figma에 없어 같은 양식 모양으로 구성했다.
            <form className="login-form" onSubmit={(event) => void handleCodeSubmit(event)}>
              <p className="login-description">
                {email.trim()}(으)로 보낸 6자리 코드를 입력해 주세요.
                {resent ? ' 코드를 다시 보냈어요.' : ''}
              </p>
              <label className="login-label" htmlFor="login-code">
                6자리 코드
              </label>
              <div className="login-input">
                <Icon name="shield-check" size={18} />
                <input
                  id="login-code"
                  type="text"
                  name="code"
                  inputMode="numeric"
                  autoComplete="one-time-code"
                  pattern="[0-9]{6}"
                  maxLength={6}
                  placeholder="000000"
                  value={code}
                  onChange={(event) => setCode(event.target.value.replace(/\D/g, ''))}
                  required
                  autoFocus
                />
              </div>
              <button type="submit" className="login-submit" disabled={busy}>
                {busy ? '확인하는 중…' : '로그인'}
              </button>
              <div className="login-links">
                <button
                  type="button"
                  className="login-back"
                  disabled={busy}
                  onClick={() => void requestCode().then(setResent)}
                >
                  코드 다시 받기
                </button>
                <button type="button" className="login-back" disabled={busy} onClick={backToEmail}>
                  이메일 다시 입력
                </button>
              </div>
            </form>
          )}

          <div className="login-divider">
            <span>처음이신가요?</span>
          </div>
          <p className="login-help">
            계정은 운영자가 만들어요. 담당 가구도 운영자가 나눠 줘요.
          </p>

          <p className="login-notice login-notice--emergency" role="note">
            <Icon name="siren" size={16} />
            <strong>위급하면 119</strong>
            <span>응급 구조 서비스가 아닙니다.</span>
          </p>
          {/* PRD D6: 야간·휴일 대응 범위를 화면에 밝힌다. */}
          <p className="login-notice login-notice--off-hours" role="note">
            <Icon name="moon" size={16} />
            야간·휴일에는 기관이 바로 대응하지 않을 수 있어요.
          </p>
        </div>
      </main>
    </div>
  )
}

export default LoginPage
