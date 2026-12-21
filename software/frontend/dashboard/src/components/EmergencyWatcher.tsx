import { useState } from 'react'
import { describeError } from '../data/errors.ts'
import { useNow } from '../data/now.ts'
import {
  useAlertMutations,
  useAlerts,
  useGuardians,
  useHouseholdStatuses,
} from '../data/queries.ts'
import EmergencyAlertDialog from './EmergencyAlertDialog.tsx'

/**
 * 아직 아무도 확인하지 않은 비상 알림이 있으면 비상 창(D8)을 띄운다.
 * 누군가(보호자든 담당자든) 확인하면 서버의 알림 상태가 바뀌어 창이 사라진다.
 */
function EmergencyWatcher() {
  const now = useNow(10_000)
  const alerts = useAlerts().data ?? []
  const households = useHouseholdStatuses().data ?? []
  const { ack, requestVisit } = useAlertMutations()
  // 처리에 실패했을 때만 창을 닫을 수 있다. 닫은 알림은 이 화면에서 다시 띄우지 않는다.
  const [dismissed, setDismissed] = useState<string[]>([])

  // 가장 먼저 생긴 것부터 처리한다.
  const alert = alerts
    .filter((item) => item.kind === 'emergency' && item.state === 'open')
    .filter((item) => !dismissed.includes(item.id))
    .at(-1)
  const guardians = useGuardians(alert?.household_id).data ?? []

  if (!alert) return null

  const failure = ack.error ?? requestVisit.error

  return (
    <EmergencyAlertDialog
      key={alert.id}
      alert={alert}
      household={households.find((row) => row.household_id === alert.household_id) ?? null}
      guardians={guardians}
      now={now}
      busy={ack.isPending || requestVisit.isPending}
      error={failure ? describeError(failure) : null}
      onRespond={(response) => {
        ack.reset()
        requestVisit.reset()
        if (response === 'acknowledged') ack.mutate(alert.id)
        else requestVisit.mutate(alert.id)
      }}
      onDismiss={() => {
        ack.reset()
        requestVisit.reset()
        setDismissed((list) => [...list, alert.id])
      }}
    />
  )
}

export default EmergencyWatcher
