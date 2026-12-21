import { useEffect, useState } from 'react'

/** 지금 시각. `intervalMs`마다 새로 준다 ("N분째", "서버 갱신 지연" 같은 표시용). */
export function useNow(intervalMs: number = 30_000): Date {
  const [now, setNow] = useState(() => new Date())
  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), intervalMs)
    return () => clearInterval(timer)
  }, [intervalMs])
  return now
}
