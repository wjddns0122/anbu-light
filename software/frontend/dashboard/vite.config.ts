import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  server: {
    // 프런트 공용 가짜 데이터(../mock/data.json)를 개발 서버에서도 읽을 수 있게 한다.
    fs: { allow: ['..'] },
  },
})
