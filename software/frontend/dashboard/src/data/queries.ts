// 화면에서 쓰는 조회·처리 훅. 서버 값은 1분마다 다시 읽는다 (I3 1절 4번: 실시간 구독은 쓰지 않는다).
import { QueryClient, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import type { BriefingKind } from './ai.ts'
import { data } from './api.ts'
import type { HouseholdSettingsInput, VisitResultInput } from './db.ts'
import { startOfKstHour } from './format.ts'
import type { CloseReason } from './types.ts'

const MINUTE_MS = 60 * 1000
const HOUR_MS = 60 * MINUTE_MS
const DAY_MS = 24 * HOUR_MS

export const REFRESH_MS = MINUTE_MS

/** 알림을 읽어 오는 기간(일). 3개월 추이와 지난달 비교까지 덮는다. */
export const ALERT_HISTORY_DAYS = 100

export const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      refetchInterval: REFRESH_MS,
      // 다른 탭을 보고 있어도 계속 읽는다 (비상 알림을 놓치지 않게).
      refetchIntervalInBackground: true,
      staleTime: REFRESH_MS / 2,
      retry: 1,
    },
  },
})

/** 가구 상태 (위험한 가구부터). */
export function useHouseholdStatuses() {
  return useQuery({ queryKey: ['household-status'], queryFn: () => data.householdStatuses() })
}

/** 최근 100일의 알림과 아직 열린 알림 (최신 순, 시험 알림 포함). */
export function useAlerts() {
  return useQuery({
    queryKey: ['alerts'],
    queryFn: () =>
      data.alerts(new Date(Date.now() - ALERT_HISTORY_DAYS * DAY_MS).toISOString()),
  })
}

/** 가구의 보호자와 연락처. 가구가 정해지기 전에는 읽지 않는다. */
export function useGuardians(householdId: string | null | undefined) {
  return useQuery({
    queryKey: ['guardians', householdId],
    queryFn: () => data.guardians(householdId as string),
    enabled: Boolean(householdId),
    // 연락처는 자주 바뀌지 않는다.
    refetchInterval: false,
    staleTime: 10 * MINUTE_MS,
  })
}

/**
 * 최근 `hours`시간(지금 시간 포함)의 시간대별 활동.
 * 가구를 주지 않으면 볼 수 있는 모든 가구의 것을 읽는다.
 */
export function useHourlyActivity(hours: number, householdId?: string) {
  return useQuery({
    queryKey: ['hourly-activity', hours, householdId ?? 'all'],
    queryFn: () =>
      data.hourlyActivity(
        new Date(startOfKstHour(new Date()).getTime() - (hours - 1) * HOUR_MS).toISOString(),
        householdId,
      ),
  })
}

export function useDeviceAssignments() {
  return useQuery({ queryKey: ['device-assignments'], queryFn: () => data.deviceAssignments() })
}

export function useDevices() {
  return useQuery({ queryKey: ['devices'], queryFn: () => data.devices() })
}

export function useDeviceStatuses() {
  return useQuery({ queryKey: ['device-status'], queryFn: () => data.deviceStatuses() })
}

/** 최근 `days`일의 끊김 기록 (아직 끊겨 있는 것 포함). */
export function useOfflineSpans(days: number) {
  return useQuery({
    queryKey: ['offline-spans', days],
    queryFn: () => data.offlineSpans(new Date(Date.now() - days * DAY_MS).toISOString()),
  })
}

export function useVisitResults() {
  return useQuery({ queryKey: ['visit-results'], queryFn: () => data.visitResults() })
}

/** 가구의 생활 시간 (F15). 보호자도 앱에서 바꾸므로 다른 값처럼 1분마다 다시 읽는다. */
export function useHouseholdSettings(householdId: string) {
  return useQuery({
    queryKey: ['household-settings', householdId],
    queryFn: () => data.householdSettings(householdId),
  })
}

/** 생활 시간 저장. 끝나면 그 가구의 생활 시간을 다시 읽는다. */
export function useUpdateHouseholdSettings() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (input: HouseholdSettingsInput) => data.updateHouseholdSettings(input),
    onSuccess: (_result, input) =>
      client.invalidateQueries({ queryKey: ['household-settings', input.householdId] }),
  })
}

/**
 * 오늘·주간 브리핑. 부를 때마다 AI를 쓸 수 있으므로 화면을 열 때와 사람이 새로 고칠 때(refetch)만 읽는다.
 * 오늘과 주간을 오갈 때는 읽어 둔 것을 보인다.
 */
export function useBriefing(kind: BriefingKind) {
  return useQuery({
    queryKey: ['briefing', kind],
    queryFn: () => data.briefing(kind),
    refetchInterval: false,
    refetchOnWindowFocus: false,
    refetchOnReconnect: false,
    refetchOnMount: 'always',
    staleTime: Infinity,
    retry: false,
    // 기본값은 오프라인이면 부르지 않고 멈춰 둔다. 오류가 나지 않아 다시 시도를 보일 수 없으므로 끈다.
    networkMode: 'always',
  })
}

/** 질문 하나를 묻는다. 저절로 다시 묻지 않고, 화면을 떠나면 질문과 답을 남기지 않는다. */
export function useAskQuestion() {
  return useMutation({
    mutationFn: (question: string) => data.chat(question),
    retry: false,
    // 오프라인에서 멈춰 두면 연결이 돌아왔을 때 질문이 저절로 나간다.
    networkMode: 'always',
    gcTime: 0,
  })
}

/** 알림 처리(확인, 방문 요청, 종료, 방문 결과). 끝나면 알림과 가구 상태를 다시 읽는다. */
export function useAlertMutations() {
  const client = useQueryClient()
  const refresh = () =>
    Promise.all(
      ['alerts', 'household-status', 'visit-results'].map((key) =>
        client.invalidateQueries({ queryKey: [key] }),
      ),
    )

  return {
    ack: useMutation({ mutationFn: (alertId: string) => data.ackAlert(alertId), onSuccess: refresh }),
    requestVisit: useMutation({
      mutationFn: (alertId: string) => data.requestVisit(alertId),
      onSuccess: refresh,
    }),
    close: useMutation({
      mutationFn: (input: { alertId: string; reason: CloseReason }) =>
        data.closeAlert(input.alertId, input.reason),
      onSuccess: refresh,
    }),
    submitVisitResult: useMutation({
      mutationFn: (input: VisitResultInput) => data.submitVisitResult(input),
      onSuccess: refresh,
    }),
  }
}
