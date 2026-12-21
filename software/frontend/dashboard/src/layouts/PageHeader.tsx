import { Fragment, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import Icon from '../components/Icon.tsx'
import { formatTime } from '../data/format.ts'

export type Crumb = {
  label: string
  /** 있으면 링크로 만든다 (마지막 칸은 링크로 만들지 않는다). */
  to?: string
}

type PageHeaderProps = {
  /** 현재 위치. 마지막 칸이 굵게 보인다 (예: 가구 목록 > 5곳). */
  crumbs: Crumb[]
  /** 오른쪽에 두는 것 (기준 시각, 기간 선택, 버튼 등). */
  children?: ReactNode
}

/** 본문 맨 위 56px 머리 줄. 각 화면이 자기 내용 위에 둔다. */
export function PageHeader({ crumbs, children }: PageHeaderProps) {
  return (
    <header className="page-header">
      <h1 className="page-crumbs">
        {crumbs.map((crumb, index) => {
          const isLast = index === crumbs.length - 1
          return (
            <Fragment key={crumb.label}>
              {index > 0 ? <Icon name="chevron-right" size={14} /> : null}
              {isLast ? (
                <span className="page-crumb-current">{crumb.label}</span>
              ) : crumb.to ? (
                <Link to={crumb.to}>{crumb.label}</Link>
              ) : (
                <span>{crumb.label}</span>
              )}
            </Fragment>
          )
        })}
      </h1>
      <div className="page-header-spacer" />
      {children}
    </header>
  )
}

type RefreshNoteProps = {
  /**
   * 값의 기준 시각. 가구 상태는 서버가 마지막으로 계산한 시각(`status_at`)을,
   * 그 밖의 화면은 마지막으로 읽어 온 시각을 넘긴다. 없으면 "기준"을 보이지 않는다.
   */
  at?: string | Date | number | null
  /** 서버가 값을 다시 계산하지 못하고 있다 (I3 3절 "서버 갱신 지연"). */
  delayed?: boolean
  /** 방금 새로 고침에 실패해 이전 값을 보이고 있다. */
  failed?: boolean
}

/** "10:05:00 기준 · 1분마다 새로 고침". 최근 수신이 있을 때만 "정상"이라는 것을 시각으로 보여 준다. */
export function RefreshNote({ at, delayed, failed }: RefreshNoteProps) {
  return (
    <p className="refresh-note">
      <Icon name="clock" size={14} />
      {at ? <span>{formatTime(new Date(at))} 기준</span> : null}
      <span>{at ? '· ' : ''}1분마다 새로 고침</span>
      {delayed ? <strong className="refresh-note-warning">· 서버 갱신 지연</strong> : null}
      {failed ? <strong className="refresh-note-warning">· 새로 고침 실패</strong> : null}
    </p>
  )
}
