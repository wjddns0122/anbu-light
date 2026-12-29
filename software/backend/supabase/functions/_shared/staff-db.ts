// 호출자의 로그인 토큰으로만 읽는 DB 연결. service_role 키는 쓰지 않는다.
import { createClient } from "npm:@supabase/supabase-js@2";
import { LoadError, loadBriefingData } from "./briefing/load.ts";
import type { StaffDb, StaffDeps } from "./staff-function.ts";

type Env = StaffDeps["env"];

/** 공개 키. 새 publishable 키를 먼저 쓰고, 없으면 예전 anon 키를 쓴다. 권한은 키가 아니라 로그인 토큰이 정한다. */
function publicKey(env: Env): string {
  try {
    const key = JSON.parse(env("SUPABASE_PUBLISHABLE_KEYS") ?? "{}")?.default;
    if (typeof key === "string" && key) return key;
  } catch {
    // 모양이 다르면 예전 키를 쓴다
  }
  return env("SUPABASE_ANON_KEY") ?? "";
}

export function connectAsCaller(env: Env, token: string, signal: AbortSignal): StaffDb {
  const db = createClient(env("SUPABASE_URL")!, publicKey(env), {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    global: {
      headers: { Authorization: `Bearer ${token}` },
      fetch: (input, init) => fetch(input, { ...init, signal: init?.signal ? AbortSignal.any([init.signal, signal]) : signal }),
    },
  });
  return {
    // 인증 서버에 물어본다. 토큰을 예전 비밀값으로 서명했든 새 비대칭 키로 서명했든 같고, 로그아웃한 토큰도 거른다.
    async userId() {
      const { data, error } = await db.auth.getUser(token);
      if (!error) return data.user.id;
      const status = error.status ?? 0;
      if (status >= 400 && status < 500 && status !== 429) return null;
      throw new LoadError("auth", String(status));
    },
    async role(userId) {
      const { data, error } = await db.from("members").select("role").eq("id", userId).maybeSingle();
      if (error) throw new LoadError("members", error.code);
      return (data?.role as string | undefined) ?? null;
    },
    load: (now) => loadBriefingData(db, now),
  };
}

export const staffDeps: StaffDeps = {
  env: (name) => Deno.env.get(name),
  connect: (token, signal) => connectAsCaller((name) => Deno.env.get(name), token, signal),
  fetch: (input, init) => fetch(input, init),
  now: () => new Date(),
  log: (line) => console.log(JSON.stringify(line)),
};
