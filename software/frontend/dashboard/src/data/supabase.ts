// Supabase 연결. 주소와 publishable 키는 빌드할 때 환경 변수로 넣는다 (.env.example).
// 값이 없으면 연결하지 않고, 화면은 지어낸 예시 자료를 쓴다 (data/api.ts).
import { createClient, type SupabaseClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL?.trim() ?? ''
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY?.trim() ?? ''

/** 브라우저에 넣으면 안 되는 키인지 (secret 키, service_role 키). */
function isSecretKey(value: string): boolean {
  if (value.startsWith('sb_secret_')) return true
  const payload = value.split('.')[1]
  if (!payload) return false
  try {
    return atob(payload.replace(/-/g, '+').replace(/_/g, '/')).includes('service_role')
  } catch {
    return false
  }
}

if (isSecretKey(key)) {
  // 키 값은 내보이지 않는다.
  throw new Error(
    'VITE_SUPABASE_PUBLISHABLE_KEY에 secret·service_role 키가 들어 있습니다. publishable 키로 바꿔 주세요.',
  )
}

/** 서버 주소와 키가 모두 있으면 만든다. 없으면 null. */
export const supabase: SupabaseClient | null = url && key ? createClient(url, key) : null
