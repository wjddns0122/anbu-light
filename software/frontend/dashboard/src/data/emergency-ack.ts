// 비상 창에서 담당자가 이미 처리를 고른 알림. 서버가 붙기 전까지는
// 메모리에만 둔다 (새로 고침하면 다시 뜬다). 서버가 붙으면 알림 상태로 바꾼다.
const respondedAlertIds = new Set<string>()

export function hasResponded(alertId: string): boolean {
  return respondedAlertIds.has(alertId)
}

export function markResponded(alertId: string): void {
  respondedAlertIds.add(alertId)
}
