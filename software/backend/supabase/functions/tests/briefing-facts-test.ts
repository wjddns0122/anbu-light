// AI 브리핑의 사실 문장과 이름 가리기 단위 시험.
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/briefing-facts-test.ts
import { assert, assertEquals, assertFalse, assertStringIncludes } from "jsr:@std/assert@1";
import { bannedWord } from "../_shared/briefing/check.ts";
import { activityFact, briefingFacts, guardianAckMinutes, visitPendingFacts, weeklyAlertFacts } from "../_shared/briefing/facts.ts";
import { createMask, letters, maskPhones } from "../_shared/briefing/mask.ts";
import type { BriefingData } from "../_shared/briefing/types.ts";
import { ALL_HOMES, dataOf, HOMES, idOf, idsOf, manyHomes, NOW, pick, shortRecord } from "./briefing-fixtures.ts";

const texts = (kind: "daily" | "weekly", data: BriefingData, allowed = idsOf(data)) =>
  briefingFacts(kind, data, NOW, allowed).map((f) => f.text);

Deno.test("오늘 브리핑: 센 문장이 먼저, 가구는 status_rank와 기관 단계 알림 수의 순서", () => {
  const data = pick("quiet", "visitPending", "offline", "noResponse", "emergency");
  assertEquals(texts("daily", data), [
    "12월 28일 14시 30분 기준, 맡은 가구 5곳 가운데 지금 확인이 필요한 집은 3곳입니다. 방문을 요청했고 방문 결과가 아직 없는 집은 1곳입니다.",
    "12월 27일 0시부터 지금까지 알림은 3건입니다 (무응답 1건, 연결 끊김 1건, 비상 1건).",
    "이 가운데 종료된 알림은 아직 없습니다. 종료되지 않은 알림은 3건입니다.",
    "중계 2호: 12월 28일 13시 52분에 생긴 비상 알림이 기관 단계이고, 담당자가 확인했고 아직 종료되지 않았습니다.",
    "상계 1호: 12월 28일 5시 40분에 생긴 무응답 알림이 기관 단계이고, 아직 아무도 확인하지 않았습니다.",
    "공릉 4호: 마지막 수신 12월 28일 7시 50분 뒤에 생긴 연결 끊김 알림이 기관 단계이고, 아직 아무도 확인하지 않았습니다.",
    "공릉 4호: 기기 연결이 끊겨 있습니다. 마지막 수신은 12월 28일 7시 50분이고 6시간 40분 지났습니다.",
    "하계 3호: 12월 26일 10시 5분에 생긴 무응답 알림이 외출로 종료되었습니다. 보호자가 확인하기까지 20분 걸렸습니다. 방문을 요청했고 방문 결과는 아직 없습니다.",
  ]);
  // 같은 순위에서는 기관 단계 알림이 많은 가구가 먼저다.
  const same = pick("quiet", "visitPending");
  same.households[1].agency_alert_count = 2;
  const first = briefingFacts("daily", same, NOW, idsOf(same)).find((f) => f.householdId !== null);
  assertEquals(first?.householdId, idOf("visitPending"));
});

Deno.test("주간 브리핑: 7일의 알림, 종료 사유, 보호자 확인 시간의 중앙값, 움직임", () => {
  const data = pick("handled", "visitPending");
  // 6일 전 0시(한국 시간)는 들어가고 그 1분 전은 빠진다.
  const base = data.alerts[0];
  data.alerts.push({ ...base, id: "in", occurred_at: "2026-12-21T15:00:00Z", alert_actions: [], close_reason: "false_alarm" });
  data.alerts.push({ ...base, id: "out", occurred_at: "2026-12-21T14:59:00Z", alert_actions: [] });
  const list = texts("weekly", data);
  assertEquals(list.slice(1, 4), [
    "최근 7일(12월 22일부터 12월 28일까지) 알림은 5건입니다 (무응답 4건, 온도 1건).",
    "이 가운데 종료된 알림은 5건입니다 (정상 2건, 외출 2건, 오작동 1건).",
    "보호자가 확인한 알림은 3건이고, 확인하기까지 걸린 시간의 중앙값은 20분입니다.",
  ]);
  assert(list.includes("하계 8호: 최근 7일 움직임은 하루 평균 120회로, 그 전 7일의 하루 평균 72회보다 많습니다. 기록이 있는 시간은 최근 7일 100%, 그 전 7일 100%입니다."));
  assert(list.includes("하계 3호: 최근 7일 움직임은 하루 평균 72회로, 그 전 7일의 하루 평균 72회와 같습니다. 기록이 있는 시간은 최근 7일 100%, 그 전 7일 100%입니다."));
});

Deno.test("보호자 확인 시간: created_at부터 보호자의 첫 기록까지. 담당자와 시스템은 넣지 않는다", () => {
  const alert = structuredClone(HOMES.handled.alerts[0]);
  alert.occurred_at = "2026-12-23T08:00:00+09:00";
  assertEquals(guardianAckMinutes(alert), 12);
  alert.alert_actions.reverse(); // 순서가 뒤바뀌어 와도 같다
  assertEquals(guardianAckMinutes(alert), 12);
  alert.alert_actions.forEach((a) => a.member = { role: "staff" });
  assertEquals(guardianAckMinutes(alert), null);
  assertEquals(guardianAckMinutes(HOMES.handled.alerts[1]), null);
});

Deno.test("시험 알림은 통계에서 빼고, 지금 상태에는 시험이라고 쓴다", () => {
  const data = pick("test", "quiet");
  for (const kind of ["daily", "weekly"] as const) {
    const list = texts(kind, data);
    assertStringIncludes(list[1], "알림이 없었습니다. 시험 알림 1건은 세지 않았습니다.");
    assert(list.includes("월계 5호: 12월 28일 11시에 생긴 시험 비상 알림이 기관 단계이고, 아직 아무도 확인하지 않았습니다."));
  }
  assert(texts("weekly", data).includes("월계 5호: 최근 7일은 시험 모드라 통계에 쓸 움직임 기록이 없습니다."));
});

Deno.test("기록 없음을 움직임 없음이나 0으로 쓰지 않고, 부족하면 견주지 않는다", () => {
  const none = texts("weekly", pick("noRecord")).join("\n");
  assertStringIncludes(none, "중계 7호: 기기가 아직 한 번도 기록을 보내지 않았습니다.");
  assertStringIncludes(none, "중계 7호: 최근 7일 움직임 기록이 없어 활동을 알 수 없습니다.");
  assertFalse(/움직임이? 없|0회/.test(none));

  const short = dataOf([shortRecord()]);
  assertEquals(
    activityFact(short.households[0], short, NOW).text,
    "공릉 9호: 최근 7일은 기록이 부족해 그 전 7일과 견주지 않았습니다. 기록이 있는 시간은 30%이고, 그동안 움직임 감지는 144회입니다.",
  );
  // 지난주에 설치했으면 그 전 7일이 부족하다.
  const fresh = pick("quiet");
  fresh.assignments[0].valid_from = "2026-12-20T10:00:00+09:00";
  fresh.activity = fresh.activity.filter((r) => new Date(r.hour) >= new Date(fresh.assignments[0].valid_from));
  assertStringIncludes(activityFact(fresh.households[0], fresh, NOW).text, "그 전 7일은 기록이 부족해 견주지 않았습니다.");
  // 기록이 있는데 움직임이 없는 것은 0회다.
  const still = pick("quiet");
  still.activity.forEach((r) => r.motion = 0);
  assertStringIncludes(activityFact(still.households[0], still, NOW).text, "하루 평균 0회");
});

Deno.test("다시 연결된 끊김, 기기 없음, 센서 오류, 갱신 지연, 어긋난 조회", () => {
  const data = pick("offline", "quiet", "visitPending", "handled");
  data.alerts[0].alert_actions.push({ actor: "system", type: "reconnected", created_at: "2026-12-28T14:00:00+09:00", member: null });
  Object.assign(data.households[0], { last_seen_at: "2026-12-28T14:29:00+09:00", status: "normal", status_rank: 5 });
  Object.assign(data.households[1], { has_device: false, last_seen_at: null });
  Object.assign(data.households[2], { sensor_error_at: "2026-12-28T10:00:00+09:00", status_at: "2026-12-28T14:20:00+09:00" });
  data.households[3].agency_alert_count = 1; // 상태에는 있는데 알림 조회에는 아직 없다
  const facts = briefingFacts("daily", data, NOW, idsOf(data));
  const joined = facts.map((f) => f.text).join("\n");
  assertStringIncludes(joined, "기기는 다시 연결되었습니다.");
  assertFalse(joined.includes("공릉 4호: 기기 연결이 끊겨"));
  assertStringIncludes(joined, "상계 11호: 등록된 기기가 없습니다.");
  assertStringIncludes(joined, "하계 3호: 온습도 센서를 점검해야 합니다.");
  assertStringIncludes(joined, "하계 3호: 서버 갱신이 늦어져 지금 상태와 다를 수 있습니다.");
  assert(facts.some((f) => f.todo && f.text === "하계 8호: 기관 단계 알림 1건이 열려 있습니다."));
});

Deno.test("방문 결과가 있으면 기다리는 집에서 빠진다", () => {
  const data = pick("visitPending");
  assertEquals(visitPendingFacts(data, null).map((f) => f.text), [
    "방문 결과가 아직 없는 집은 1곳입니다.",
    "하계 3호: 12월 26일 10시 25분에 방문을 요청했고 방문 결과는 아직 없습니다 (무응답 알림).",
  ]);
  data.visitResults.push({ alert_id: data.alerts[0].id });
  assertEquals(visitPendingFacts(data, null).map((f) => f.text), ["방문을 요청하고 방문 결과를 기다리는 알림은 없습니다."]);
});

Deno.test("설정에 없는 가구가 섞이면 모두를 센 문장도 보내지 않고, 보낼 가구만 센 문장을 따로 둔다", () => {
  const data = pick("noResponse", "emergency", "quiet");
  const facts = briefingFacts("weekly", data, NOW, new Set([idOf("noResponse"), idOf("quiet")]));
  const sent = facts.filter((f) => f.sendable).map((f) => f.text);
  assertEquals(sent[0], "12월 28일 14시 30분 기준, 요약 대상 가구 2곳 가운데 지금 확인이 필요한 집은 1곳입니다.");
  assertStringIncludes(sent[1], "요약 대상 가구만 세면, 최근 7일(12월 22일부터 12월 28일까지) 알림은 1건입니다");
  assertFalse(sent.join("\n").includes("중계 2호"));
  assert(facts.some((f) => !f.sendable && f.text.startsWith("중계 2호:")));
  assertEquals(facts.map((f) => f.id), facts.map((_, i) => i + 1));
});

Deno.test("서버 문장에는 검사에서 막는 낱말이 없다", () => {
  const data = pick(...ALL_HOMES);
  const list = [...texts("daily", data), ...texts("weekly", data), ...weeklyAlertFacts(data, NOW, null).map((f) => f.text)];
  assertEquals(list.filter((text) => bannedWord(text) !== null), []);
});

// ---------- 이름 가리기 ----------

Deno.test("가린 이름은 26곳을 넘어도 겹치지 않고 되돌아온다", () => {
  assertEquals([0, 25, 26, 27, 51, 52, 701, 702].map(letters), ["A", "Z", "AA", "AB", "AZ", "BA", "ZZ", "AAA"]);
  const { households } = dataOf(manyHomes(60));
  const mask = createMask(households);
  assertEquals(new Set(households.map((h) => mask.label(h.household_id))).size, 60);
  for (const h of households) assertEquals(mask.unmask(`${mask.label(h.household_id)}: 정상`), `${h.alias}: 정상`);
});

Deno.test("되돌릴 때 조사를 별칭에 맞춘다", () => {
  const { households } = pick("noResponse", "emergency");
  households[1].alias = "상계동 3";
  const mask = createMask(households);
  assertEquals(mask.unmask("가구 A는 열려 있고 가구 B는 종료, 가구 A와 가구 B가"), "상계 1호는 열려 있고 상계동 3은 종료, 상계 1호와 상계동 3이");
  assertEquals(mask.unmask("가구 B에는, 가구 C는"), "상계동 3에는, 가구 C는");
});

Deno.test("질문의 별칭은 띄어쓰기와 대소문자가 달라도 가리고, 비슷한 별칭과 섞지 않는다", () => {
  const { households } = pick("noResponse", "quiet", "emergency");
  households[2].alias = "공릉동 B";
  const mask = createMask(households);
  assertEquals(mask.question("상계1호랑 상계  11호 어때?").text, "가구 A랑 가구 B 어때?");
  assertEquals(mask.question("공릉동b 는?"), { text: "가구 C 는?", householdIds: [idOf("emergency")] });
  assertEquals(mask.question("상계 111호는?").householdIds, []);
  // 직접 쓴 "가구 B"가 다른 집으로 읽히지 않는다.
  assertEquals(mask.question("가구 B는 어때?"), { text: "어느 집는 어때?", householdIds: [] });
});

Deno.test("전화번호 모양을 가린다", () => {
  for (const phone of ["010-0000-0001", "01000000001", "010 0000 0001", "+82 10-0000-0001", "02)000-0001", "000-0001", "０１０-００００-０００１", "공일공 공공공공 공공공일"]) {
    const { text } = createMask([]).question(`번호 ${phone} 맞아?`);
    assertFalse(/\d{3}|공공/.test(text), text);
  }
  assertEquals(maskPhones("12월 28일 9시 5분 알림 3건"), "12월 28일 9시 5분 알림 3건");
});
