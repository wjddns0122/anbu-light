// 기기 관리 화면(D7)용 예시 데이터.
// 가구는 프런트 공용 가짜 데이터(mock.ts)를 쓰고, 기기 정보(펌웨어, 신호 세기,
// 시간별 연결 상태, 설정 반영)는 서버에 아직 없어서 아래에 "예시"로 둔다.
// 서버–앱 약속(I3)에 기기 정보가 정해지면 이 파일을 Supabase 조회로 바꾼다.
// 와이파이 이름·비밀번호, 기기 토큰 같은 값은 화면에 쓰지 않으며 여기에도 두지 않는다.
import type { LinkState } from '../components/charts/UptimeStrip.tsx'
import { households } from './mock.ts'
import type { Household } from './types.ts'

/** 지금 배포 중인 펌웨어 (예시). */
export const LATEST_FIRMWARE = '0.3.0'

/** 시범 운영 정보 (예시). */
export const pilot = {
  startedMonth: '2026-12',
  area: '노원구',
}

export type Device = {
  device_id: string
  firmware: string
  /** 기기가 마지막으로 보낸 와이파이 신호 세기(dBm). */
  rssi_dbm: number
  /**
   * 최근 24시간의 시간별 연결 상태.
   * 0번이 24시간 전(어제 10시대), 23번이 방금 지난 시간대(오늘 9시대).
   */
  hourly_link: LinkState[]
  /** 가족 음성을 받아 갔는지. */
  family_voice_applied: boolean
  /** 판정 기준을 받아 갔는지. */
  rules_applied: boolean
}

/** 24칸을 모두 "연결"로 채우고, 지정한 칸만 늦음·끊김으로 바꾼다. */
function hourlyLink(marks: { late?: number[]; down?: number[] } = {}): LinkState[] {
  const states: LinkState[] = Array.from({ length: 24 }, () => 'up')
  for (const index of marks.late ?? []) states[index] = 'late'
  for (const index of marks.down ?? []) states[index] = 'down'
  return states
}

/** 기기 5대 (예시). 월계동 C의 anbu-003은 05:40부터 끊겨 있다. */
export const devices: Device[] = [
  {
    device_id: 'anbu-001',
    firmware: '0.3.0',
    rssi_dbm: -58,
    hourly_link: hourlyLink(),
    family_voice_applied: true,
    rules_applied: true,
  },
  {
    device_id: 'anbu-002',
    firmware: '0.3.0',
    rssi_dbm: -66,
    hourly_link: hourlyLink({ late: [15] }),
    family_voice_applied: true,
    rules_applied: true,
  },
  {
    device_id: 'anbu-003',
    firmware: '0.2.1',
    rssi_dbm: -79,
    hourly_link: hourlyLink({ down: [20, 21, 22, 23] }),
    family_voice_applied: true,
    rules_applied: true,
  },
  {
    device_id: 'anbu-004',
    firmware: '0.3.0',
    rssi_dbm: -61,
    hourly_link: hourlyLink(),
    family_voice_applied: true,
    rules_applied: true,
  },
  {
    device_id: 'anbu-005',
    firmware: '0.3.0',
    rssi_dbm: -55,
    hourly_link: hourlyLink({ down: [7] }),
    family_voice_applied: true,
    rules_applied: true,
  },
]

export type DeviceRow = {
  device: Device
  household: Household
}

/** 기기와 그 기기가 놓인 가구를 묶은 것. 기기 번호 순. */
export const deviceRows: DeviceRow[] = devices
  .flatMap((device) => {
    const household = households.find((item) => item.device_id === device.device_id)
    return household ? [{ device, household }] : []
  })
  .sort((a, b) => a.device.device_id.localeCompare(b.device.device_id))
