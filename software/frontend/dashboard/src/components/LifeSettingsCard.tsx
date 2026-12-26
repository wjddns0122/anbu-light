import type { HouseholdSettingsRow, MemberRow } from '../data/db.ts'
import {
  changeNote,
  defaultSettings,
  describeIdle,
  describeNight,
  formatAwayUntil,
  isAway,
} from '../data/life-settings.ts'
import { Card, CardHeader } from './Card.tsx'
import Icon from './Icon.tsx'
import './LifeSettingsCard.css'

/** 카드가 보여 줄 상태. not_ready = 서버에 아직 생활 시간 기능(B14)이 없다. */
export type LifeSettingsState =
  | { kind: 'loading' }
  | { kind: 'error'; message: string }
  | { kind: 'not_ready' }
  | { kind: 'ready'; settings: HouseholdSettingsRow; editor: MemberRow | null }

type LifeSettingsCardProps = {
  householdId: string
  state: LifeSettingsState
  now: Date
  /** 방금 저장했는지 (저장했다는 안내를 보인다). */
  saved: boolean
  onEdit: () => void
  onRetry: () => void
}

/** 머리 줄 설명: 누가 언제 바꿨는지, 아니면 기본값·준비 중. */
function headerDescription(state: LifeSettingsState): string {
  switch (state.kind) {
    case 'loading':
      return '불러오는 중이에요…'
    case 'error':
      return '불러오지 못했어요'
    case 'not_ready':
      return '기본값 · 서버에 아직 생활 시간 기능이 없어요'
    case 'ready': {
      const note = changeNote(state.settings, state.editor)
      return note
        ? `${note} · 기기는 다음 전송 때 받아요`
        : '기본값이에요 · 아직 아무도 바꾸지 않았어요'
    }
  }
}

type ValueTileProps = {
  label: string
  value: string
  description: string
  /** 외출·부재 중이면 값을 파란 글자로 보인다. */
  highlight?: boolean
}

function ValueTile({ label, value, description, highlight = false }: ValueTileProps) {
  return (
    <div className="life-tile">
      <p className="life-tile-label">{label}</p>
      <p className={highlight ? 'life-tile-value life-tile-value--away' : 'life-tile-value'}>
        {value}
      </p>
      <p className="life-tile-description">{description}</p>
    </div>
  )
}

/**
 * D3 가구 상세의 "생활 시간" 카드 (F15): 주무시는 시간, 확인 시작, 외출·부재와 바꾼 사람·시각.
 * 서버에 아직 생활 시간 기능이 없으면 기본값을 읽기만 하고 "바꾸기"를 막는다.
 */
function LifeSettingsCard({ householdId, state, now, saved, onEdit, onRetry }: LifeSettingsCardProps) {
  const settings =
    state.kind === 'ready'
      ? state.settings
      : state.kind === 'not_ready'
        ? defaultSettings(householdId)
        : null
  const away = settings !== null && isAway(settings, now)

  return (
    <Card className="life-card" gap={12}>
      <CardHeader title="생활 시간" description={headerDescription(state)}>
        <button
          type="button"
          className="life-card-edit"
          disabled={state.kind !== 'ready'}
          onClick={onEdit}
        >
          <Icon name="square-pen" size={14} />
          바꾸기
        </button>
      </CardHeader>

      {state.kind === 'loading' ? (
        <p className="life-card-loading" role="status">
          생활 시간을 불러오는 중이에요…
        </p>
      ) : null}

      {state.kind === 'error' ? (
        <div className="life-card-error" role="alert">
          <Icon name="triangle-alert" size={14} />
          <p>{state.message}</p>
          <button type="button" className="life-card-retry" onClick={onRetry}>
            <Icon name="refresh-cw" size={14} />
            다시 시도
          </button>
        </div>
      ) : null}

      {settings ? (
        <div className="life-tiles">
          <ValueTile
            label="주무시는 시간"
            value={describeNight(settings)}
            description="이때는 확인을 쉬고 기기 불을 꺼요"
          />
          <ValueTile
            label="확인 시작"
            value={describeIdle(settings.idle_limit_min)}
            description="낮에 움직임이 이만큼 없으면 여쭤봐요"
          />
          <ValueTile
            label="외출·부재"
            value={away && settings.away_until ? formatAwayUntil(settings.away_until) : '집에 계심'}
            description={
              away
                ? '확인·끊김 알림을 쉬어요 · 비상은 그대로'
                : '부재로 두면 확인·끊김 알림을 쉬어요'
            }
            highlight={away}
          />
        </div>
      ) : null}

      {state.kind === 'not_ready' ? (
        <p className="life-card-not-ready" role="note">
          <Icon name="info" size={14} />
          아직 준비 중이에요. 서버에 생활 시간 기능이 들어오면 여기서 바꿀 수 있어요. 그때까지 기기는
          위 기본값으로 동작해요.
        </p>
      ) : null}

      {saved && state.kind === 'ready' ? (
        <p className="life-card-saved" role="status">
          생활 시간을 저장했어요. 기기는 다음 전송 때 받아요.
        </p>
      ) : null}
    </Card>
  )
}

export default LifeSettingsCard
