// B10 기상청 특보 조회. 예약 작업(private.request_weather_fetch)이 10분마다 pg_net으로 부른다.
// Supabase JWT 검사는 끄고(verify_jwt=false) push와 같은 비밀값 PUSH_WEBHOOK_SECRET으로 호출자를 확인한다.
// 비밀값: KMA_API_KEY(기상청 API허브 키), PUSH_WEBHOOK_SECRET. 설계는 software/backend/docs/B10_특보.md
import { createClient } from "@supabase/supabase-js";
import { handle, type WeatherDeps } from "./weather.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const deps: WeatherDeps = {
  apiKey: Deno.env.get("KMA_API_KEY"),
  fetch: (input, init) => fetch(input, init),
  async saveWarnings(warnings) {
    const { error } = await db.rpc("save_weather_warnings", { p_warnings: warnings });
    if (error) throw new Error(`save_weather_warnings: ${error.code}`);
  },
  async recordFailure(reason) {
    const { error } = await db
      .from("weather_fetch_status")
      .update({ last_attempt_at: new Date().toISOString(), last_error: reason })
      .eq("id", true);
    if (error) throw new Error(`weather_fetch_status: ${error.code}`);
  },
};

const webhookSecret = Deno.env.get("PUSH_WEBHOOK_SECRET") ?? "";

Deno.serve((req) => handle(req, deps, webhookSecret));
