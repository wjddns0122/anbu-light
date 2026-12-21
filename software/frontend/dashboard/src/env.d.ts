/// <reference types="vite/client" />

// 빌드할 때 넣는 값 (.env.example 참고). 둘 다 없으면 지어낸 예시 자료로 화면을 보여 준다.
interface ImportMetaEnv {
  /** Supabase 프로젝트 주소. */
  readonly VITE_SUPABASE_URL?: string
  /** Supabase publishable 키 (브라우저에 내보내도 되는 키). secret·service_role 키는 넣지 않는다. */
  readonly VITE_SUPABASE_PUBLISHABLE_KEY?: string
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}
