import type { Note } from '../data/household-view.ts'
import './NoteTags.css'

/** 상태 옆에 붙이는 작은 표시 줄 (시험, 확인 중 끊김, 센서 점검 필요 등). 글자로 뜻을 전한다. */
function NoteTags({ notes }: { notes: Note[] }) {
  if (notes.length === 0) return null
  return (
    <span className="note-tags">
      {notes.map((note) => (
        <span key={note.label} className={`note-tag note-tag--${note.tone}`}>
          {note.label}
        </span>
      ))}
    </span>
  )
}

export default NoteTags
