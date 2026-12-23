// B10 특보 조회의 처리 부분. 외부 연결(DB, fetch)은 WeatherDeps로 받아 단위 시험에서 흉내 낸다.
// 설계: software/backend/docs/B10_특보.md
import { bearerMatches } from "../push/push.ts";
import { fetchWarnings, type Warning, WarningSourceError } from "./kma.ts";

export type WeatherDeps = {
  // 기상청 API허브 키 (KMA_API_KEY). 없으면 기상청을 부르지 않는다.
  apiKey: string | undefined;
  fetch: typeof fetch;
  // 저장된 특보를 통째로 바꾸고 성공 시각을 적는다. 정상 응답일 때만 부른다.
  saveWarnings(warnings: Warning[]): Promise<void>;
  // 실패 이유만 적는다. 저장된 특보와 마지막 성공 시각은 그대로 둔다.
  recordFailure(reason: string): Promise<void>;
};

const reply = (status: number, body: unknown) => Response.json(body, { status });

export async function handle(req: Request, deps: WeatherDeps, webhookSecret: string): Promise<Response> {
  if (req.method !== "POST") return reply(405, { error: "method" });
  if (!bearerMatches(req.headers.get("Authorization"), webhookSecret)) return reply(401, { error: "unauthorized" });

  const apiKey = deps.apiKey?.trim();
  if (!apiKey) return await fail(deps, 200, "키 없음");

  let warnings: Warning[];
  try {
    warnings = await fetchWarnings(deps.fetch, apiKey);
  } catch (e) {
    // 정해 둔 문구만 남긴다. 다른 오류의 메시지에는 주소(키)가 들어 있을 수 있다.
    return await fail(deps, 502, e instanceof WarningSourceError ? e.message : "알 수 없는 오류");
  }
  try {
    await deps.saveWarnings(warnings);
  } catch {
    return await fail(deps, 500, "DB 저장 실패");
  }
  return reply(200, { saved: warnings.length });
}

async function fail(deps: WeatherDeps, status: number, reason: string): Promise<Response> {
  console.error("weather fetch failed:", reason);
  try {
    await deps.recordFailure(reason);
  } catch {
    console.error("weather_fetch_status update failed");
    return reply(500, { error: reason });
  }
  return reply(status, { error: reason });
}
