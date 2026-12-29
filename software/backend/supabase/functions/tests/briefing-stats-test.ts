// 주간 알림의 정의가 대시보드의 계산(stats-view.ts, alert-view.ts)과 같은지 지어낸 자료로 견준다. 대시보드 파일은 읽기만 한다.
// 대시보드의 형은 아이콘(svg)까지 이어져 Deno가 형 검사를 하지 못하므로 --no-check로 돌린다.
// 실행 (저장소 루트): deno test --no-check software/backend/supabase/functions/tests/briefing-stats-test.ts
import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { weeklyAlertFacts } from "../_shared/briefing/facts.ts";
import type { ActionRow, AlertRow } from "../_shared/briefing/types.ts";
import { alertsInLastDays, medianGuardianAckMinutes, realAlerts } from "../../../../frontend/dashboard/src/data/alert-view.ts";
import type { AlertWithActions } from "../../../../frontend/dashboard/src/data/db.ts";
import { computeStats } from "../../../../frontend/dashboard/src/data/stats-view.ts";
import { ALL_HOMES, idOf, NOW, pick } from "./briefing-fixtures.ts";

const DATA = pick(...ALL_HOMES);

Deno.test("주간 알림 수, 종료 사유, 보호자 확인 시간이 대시보드의 계산과 같다", () => {
  const act = (type: ActionRow["type"], at: string, role: "guardian" | "staff" | null): ActionRow => ({
    actor: "member", type, created_at: at, member: role && { role },
  });
  const time = (day: number, clock: string) => `2026-12-${String(day).padStart(2, "0")}T${clock}:00+09:00`;
  const make = (id: string, kind: AlertRow["kind"], occurred: string | null, created: string, over: Partial<AlertRow> = {}): AlertRow => ({
    id, household_id: idOf("quiet"), kind, stage: "guardian", state: "closed", test_mode: false, occurred_at: occurred, created_at: created,
    close_reason: "normal", alert_actions: [], ...over,
  });
  const extra: AlertRow[] = [
    make("s1", "temp_high", time(22, "00:00"), time(22, "00:01"), { close_reason: "device_issue" }), // 기간의 첫 순간
    make("s2", "temp_low", time(21, "23:59"), time(22, "00:01")), // 받은 때는 기간 안, 일어난 때는 밖
    make("s3", "offline", null, time(22, "00:00"), { close_reason: "false_alarm" }), // 일어난 때를 모름
    make("s4", "no_response", null, time(21, "23:59")),
    make("s5", "emergency", time(27, "02:00"), time(27, "02:00"), {
      stage: "agency", close_reason: "ems", alert_actions: [act("acknowledged", time(27, "02:03"), "staff"), act("closed", time(27, "02:40"), "guardian")],
    }),
    make("s6", "no_response", time(26, "09:00"), time(26, "09:00"), {
      close_reason: "hospital", alert_actions: [act("closed", time(26, "09:31"), "guardian"), act("acknowledged", time(26, "09:07"), "guardian")],
    }),
    make("s7", "no_response", time(26, "11:00"), time(26, "11:00"), { test_mode: true, close_reason: "outing" }),
    make("s8", "no_response", time(25, "11:00"), time(25, "11:00"), { close_reason: "outing", alert_actions: [act("closed", time(25, "11:20"), null)] }),
  ];
  const data = { ...DATA, alerts: [...DATA.alerts, ...extra] };
  // 대시보드는 처리 기록을 시각 순으로 놓고 센다 (supabase-api.ts toAlert).
  const forDashboard = data.alerts.map((a) => ({
    ...a, alert_actions: a.alert_actions.slice().sort((x, y) => Date.parse(x.created_at) - Date.parse(y.created_at)),
  })) as unknown as AlertWithActions[];
  const week = alertsInLastDays(realAlerts(forDashboard), 7, NOW);
  const stats = computeStats(week, "month", NOW); // 이 주는 모두 12월이라 이번 달로 세도 같다

  const facts = weeklyAlertFacts(data, NOW, null).map((f) => f.text).join("\n");
  const number = (pattern: RegExp) => Number(pattern.exec(facts)?.[1] ?? 0);
  assertEquals(number(/알림은 (\d+)건입니다 \(/), stats.total);
  assertEquals(stats.total, 12); // 기본 자료 7건 + 더한 것 가운데 기간 안의 실제 알림 5건
  const group = /알림은 \d+건입니다 \(([^)]*)\)/.exec(facts)![1];
  for (const [text, n] of [["무응답", stats.kinds.no_response], ["연결 끊김", stats.kinds.offline], ["온도", stats.kinds.temperature], ["비상", stats.kinds.emergency]]) {
    assertEquals(Number(new RegExp(`${text} (\\d+)건`).exec(group)?.[1] ?? 0), n, String(text));
  }
  assertEquals(number(/종료된 알림은 (\d+)건입니다/), stats.closed);
  const reasons = /종료된 알림은 \d+건입니다 \(([^)]*)\)/.exec(facts)![1];
  const names = { normal: "정상", outing: "외출", hospital: "병원", ems: "119 이송", device_issue: "기기 문제", false_alarm: "오작동" } as const;
  for (const [reason, name] of Object.entries(names)) {
    assertEquals(Number(new RegExp(`${name} (\\d+)건`).exec(reasons)?.[1] ?? 0), stats.closeReasons[reason as keyof typeof names], name);
  }
  assertEquals(number(/기관 단계까지 간 것은 (\d+)건/), stats.agencyStage);
  assertEquals(number(/비상 (\d+)건 포함/), stats.agencyEmergency);
  const middle = medianGuardianAckMinutes(week)!;
  assertStringIncludes(facts, `중앙값은 ${middle}분입니다`);
});
