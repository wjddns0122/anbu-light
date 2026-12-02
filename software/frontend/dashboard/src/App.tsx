import EmergencyNotice from './components/EmergencyNotice.tsx'

/** 대시보드의 틀. 가구 목록(F6)이 들어갈 자리이며 지금은 빈 틀이다. */
function App() {
  return (
    <div className="page">
      <header className="page-header">
        <h1>안부등 기관 대시보드</h1>
      </header>

      <main className="page-main">
        {/* PRD D6: 야간·휴일 대응 범위를 화면에 밝힌다. */}
        <p className="off-hours-notice" role="note">
          야간·휴일에는 기관이 바로 대응하지 않습니다. 이 시간에는 보호자 알림과
          119 안내까지만 제공합니다.
        </p>

        <section className="placeholder" aria-labelledby="households-heading">
          <h2 id="households-heading">가구 목록</h2>
          <p>화면 준비 중입니다.</p>
        </section>
      </main>

      <EmergencyNotice />
    </div>
  )
}

export default App
