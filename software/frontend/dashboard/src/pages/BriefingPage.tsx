import { useState } from 'react'
import BriefingCard from '../components/BriefingCard.tsx'
import ChatCard from '../components/ChatCard.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import { AiError, isAiError, type BriefingKind } from '../data/ai.ts'
import { useBriefing, useHouseholdStatuses } from '../data/queries.ts'
import { PageHeader } from '../layouts/PageHeader.tsx'
import './BriefingPage.css'

/** 브리핑과 채팅 (software/backend/docs/AI_브리핑_채팅.md 7절). 담당자가 아니라고 하면 둘 다 숨긴다. */
function BriefingPage() {
  const [kind, setKind] = useState<BriefingKind>('daily')
  const briefing = useBriefing(kind)
  const households = useHouseholdStatuses()
  const [chatDenied, setChatDenied] = useState(false)
  const notStaff = chatDenied || isAiError(briefing.error, 'not_staff')

  return (
    <>
      <PageHeader crumbs={[{ label: '브리핑·채팅' }]} />
      <main className="page-content briefing-page">
        <EmergencyNotice />
        {notStaff ? (
          <p className="briefing-denied" role="alert">
            {new AiError('not_staff').message}
          </p>
        ) : (
          <div className="briefing-columns">
            <BriefingCard kind={kind} onKindChange={setKind} query={briefing} noHomes={households.data?.length === 0} />
            <ChatCard onNotStaff={() => setChatDenied(true)} />
          </div>
        )}
      </main>
    </>
  )
}

export default BriefingPage
