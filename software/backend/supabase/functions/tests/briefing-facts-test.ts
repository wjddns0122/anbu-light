// AI 브리핑의 사실 문장과 이름 가리기 단위 시험.
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/briefing-facts-test.ts
import { assert, assertEquals, assertFalse, assertStringIncludes } from "jsr:@std/assert@1";
import { bannedWord } from "../_shared/briefing/check.ts";
import { activityFact, attentionFacts, briefingFacts, guardianAckMinutes, visitPendingFacts, weeklyAlertFacts } from "../_shared/briefing/facts.ts";
import { createMask, letters, maskPhones } from "../_shared/briefing/mask.ts";
import type { ActionRow, BriefingData } from "../_shared/briefing/types.ts";
import { ALL_HOMES, dataOf, HOMES, idOf, idsOf, manyHomes, NOW, pick, shortRecord } from "./briefing-fixtures.ts";

const texts = (kind: "daily" | "weekly", data: BriefingData, allowed = idsOf(data)) =>
  briefingFacts(kind, data, NOW, allowed).map((f) => f.text);

Deno.test("오늘 브리핑: 센 문장이 먼저, 가구는 status_rank와 기관 단계 알림 수의 순서", () => {
  const data = pick("quiet", "visitPending", "offline", "noResponse", "emergency");
  assertEquals(texts("daily", data), [
    "12월 28일 14시 30분 기준, 맡은 가구 5곳 가운데 지금 확인이 필요한 집은 3곳입니다. 방문을 요청했고 방문 결과가 아직 없는 집은 1곳입니다.",
    "기기에서 지금 기록이 오지 않는 집은 1곳입니다: 공릉 4호.",
    "12월 27일 0시부터 지금까지 알림은 3건입니다 (무응답 1건, 연결 끊김 1건, 비상 1건).",
    "이 가운데 종료된 알림은 아직 없습니다. 종료되지 않은 알림은 3건입니다.",
    "이 기간의 알림 3건 가운데 기관 단계까지 간 것은 3건입니다 (비상 1건 포함).",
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
  assertEquals(list.slice(1, 5), [
    "최근 7일(12월 22일부터 12월 28일까지) 알림은 5건입니다 (무응답 4건, 온도 1건).",
    "이 가운데 종료된 알림은 5건입니다 (정상 2건, 외출 2건, 오작동 1건).",
    "이 기간의 알림 5건 가운데 기관 단계까지 간 것은 1건입니다.",
    "보호자가 확인한 알림은 3건이고, 확인하기까지 걸린 시간의 중앙값은 20분입니다.",
  ]);
  assert(list.includes("하계 8호: 최근 7일 움직임은 하루 평균 120회이고, 기록이 있는 시간은 100%입니다. 두 주에 모두 기록이 있는 158시간끼리 견주면 최근 7일은 790회로, 그 전 7일의 474회보다 많습니다."));
  assert(list.includes("하계 3호: 최근 7일 움직임은 하루 평균 72회이고, 기록이 있는 시간은 100%입니다. 두 주에 모두 기록이 있는 158시간끼리 견주면 최근 7일은 474회로, 그 전 7일의 474회와 같습니다."));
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
    "공릉 9호: 최근 7일은 기록이 부족합니다. 기록이 있는 시간은 48시간이고, 그동안 움직임 감지는 144회입니다. 그 전 7일과 견주지 않았습니다.",
  );
  // 지난주에 설치했으면 그 전 7일이 부족하다.
  const fresh = pick("quiet");
  fresh.assignments[0].valid_from = "2026-12-20T10:00:00+09:00";
  fresh.activity = fresh.activity.filter((r) => new Date(r.hour) >= new Date(fresh.assignments[0].valid_from));
  assertStringIncludes(activityFact(fresh.households[0], fresh, NOW).text, "12월 20일 10시에 기기를 놓아 그 전 7일과 견주지 않았습니다.");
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

Deno.test("센 문장은 보내지 않고, 설정에 적힌 가구 가운데 할 일이 남은 집의 알림과 기기 문장만 보낸다", () => {
  const data = pick("noResponse", "emergency", "quiet", "offline");
  const facts = briefingFacts("weekly", data, NOW, new Set(["noResponse", "quiet", "offline"].map((n) => idOf(n as "quiet"))));
  const sent = facts.filter((f) => f.sendable).map((f) => f.text);
  assertEquals(sent.length, 3);
  assert(sent.every((text) => /^(?:상계 1호|공릉 4호): /.test(text)));
  // 요약 첫머리의 센 문장은 설정과 상관없이 모든 가구를 센다.
  const headlines = facts.filter((f) => f.headline).map((f) => f.text);
  assertStringIncludes(headlines[0], "맡은 가구 4곳 가운데 지금 확인이 필요한 집은 3곳입니다.");
  assertEquals(headlines[1], "기기에서 지금 기록이 오지 않는 집은 1곳입니다: 공릉 4호.");
  assertStringIncludes(headlines[2], "알림은 3건입니다");
  assertEquals(facts.map((f) => f.id), facts.map((_, i) => i + 1));
});

// ---------- 검토에서 나온 입력 (2026-12-28) ----------

const act = (type: ActionRow["type"], time: string, member: ActionRow["member"] = null): ActionRow => ({
  actor: member ? "member" : "system",
  type,
  created_at: `2026-12-28T${time}:00+09:00`,
  member,
});

Deno.test("다시 연결된 뒤 또 끊겼으면 다시 연결되었다고만 쓰지 않는다", () => {
  const data = pick("offline");
  data.alerts[0].occurred_at = "2026-12-28T01:00:00+09:00";
  data.alerts[0].alert_actions.push(act("reconnected", "09:30"));
  data.households[0].last_seen_at = "2026-12-28T10:00:00+09:00";
  data.alerts.push({ ...data.alerts[0], id: "second", stage: "guardian", occurred_at: "2026-12-28T10:00:00+09:00", created_at: "2026-12-28T11:00:00+09:00", alert_actions: [] });
  const list = attentionFacts(data, NOW).map((f) => f.text);
  assertStringIncludes(list[1], "기기는 12월 28일 9시 30분에 다시 연결되었다가 또 끊겼고, 마지막 수신은 12월 28일 10시입니다.");
  assertFalse(list.join().includes("기기는 다시 연결되었습니다"));
  assertStringIncludes(list[3], "기기 연결이 끊겨 있습니다. 마지막 수신은 12월 28일 10시이고 4시간 30분 지났습니다.");
});

Deno.test("어제 설치한 집은 설치한 때와 기록된 시간을 쓴다", () => {
  const data = pick("quiet");
  data.assignments[0].valid_from = "2026-12-27T10:00:00+09:00";
  data.activity = data.activity.filter((r) => new Date(r.hour) >= new Date(data.assignments[0].valid_from));
  const text = activityFact(data.households[0], data, NOW).text;
  assertStringIncludes(text, "12월 27일 10시에 기기를 놓았습니다. 그 뒤 기록이 있는 시간은 28시간이고, 그동안 움직임 감지는 56회입니다.");
  assertFalse(/부족|100%/.test(text));
});

Deno.test("기관 단계 알림의 수를 0건까지 쓰고, 시험 알림은 뺀다", () => {
  const line = (data: BriefingData) => weeklyAlertFacts(data, NOW, null).find((f) => f.text.includes("기관 단계"))?.text;
  assertEquals(line(pick("handled")), "이 기간의 알림 3건 가운데 기관 단계까지 간 것은 없습니다.");
  assertEquals(line(pick("handled", "emergency", "noResponse", "test")), "이 기간의 알림 5건 가운데 기관 단계까지 간 것은 2건입니다 (비상 1건 포함).");
});

Deno.test("다시 누른 비상, 늦은 대답, 돌아온 온도를 시각과 함께 쓴다", () => {
  const data = pick("emergency", "noResponse", "handled");
  data.alerts[0].alert_actions.push(act("emergency_repeated", "14:20"));
  data.alerts[1].alert_actions.push(act("check_ok_late", "06:40"));
  Object.assign(data.alerts[3], { state: "acknowledged", close_reason: null, alert_actions: [act("temp_normal", "04:00")] });
  const joined = texts("daily", data).join("\n");
  assertStringIncludes(joined, "12월 28일 14시 20분에 비상 버튼을 다시 눌렀습니다.");
  assertStringIncludes(joined, "12월 28일 6시 40분에 늦게 버튼을 눌러 대답했습니다.");
  assertStringIncludes(joined, "12월 28일 4시에 온도가 정상으로 돌아왔습니다.");
});

Deno.test("두 주에 모두 기록이 있는 시간끼리만 견준다", () => {
  const data = pick("quiet");
  const thisWeek = new Date("2026-12-22T00:00:00+09:00");
  const hourOf = (r: { hour: string }) => (new Date(r.hour).getUTCHours() + 9) % 24;
  // 두 주 모두 밤에는 0회, 낮에는 4회와 3회. 이번 주는 0시부터 4시까지 기록이 없다.
  data.activity.forEach((r) => r.motion = hourOf(r) < 6 ? 0 : new Date(r.hour) >= thisWeek ? 3 : 4);
  data.activity = data.activity.filter((r) => new Date(r.hour) < thisWeek || hourOf(r) >= 4);
  const fact = activityFact(data.households[0], data, NOW);
  assertStringIncludes(fact.text, "130시간끼리 견주면");
  assert(fact.tags.includes("motion_down"), fact.text);
  // 함께 기록된 시간이 80%보다 적으면 견주지 않는다.
  data.activity = data.activity.filter((r) => new Date(r.hour) >= thisWeek || hourOf(r) >= 8);
  assertStringIncludes(activityFact(data.households[0], data, NOW).text, "두 주에 모두 기록이 있는 시간이 부족해 그 전 7일과 견주지 않았습니다.");
});

Deno.test("시험 모드 한 시간 때문에 한 주를 시험 모드라고 쓰지 않는다", () => {
  const data = pick("quiet");
  data.activity = [{ ...data.activity[0], hour: "2026-12-21T15:00:00Z", motion: 0, covered_min: 0, test_n: 3 }];
  assertStringIncludes(activityFact(data.households[0], data, NOW).text, "기록 없는 시간은 157시간, 시험 모드는 1시간입니다.");
});

Deno.test("상태에 아직 없는 기관 단계 알림도 확인이 필요한 집으로 세고 앞에 둔다", () => {
  const data = pick("noResponse", "emergency");
  Object.assign(data.households[1], { status: "normal", status_rank: 5, agency_alert_count: 0 });
  const list = attentionFacts(data, NOW).map((f) => f.text);
  assertEquals(list[0], "지금 확인이 필요한 집은 2곳입니다.");
  assertStringIncludes(list[1], "중계 2호: ");
  assertStringIncludes(texts("daily", data)[0], "지금 확인이 필요한 집은 2곳입니다.");
});

Deno.test("누가 확인했는지 알 수 없으면 보호자가 확인하지 않았다고 잘라 말하지 않는다", () => {
  const data = pick("handled");
  data.alerts.forEach((a) => a.alert_actions.forEach((x) => x.member = null));
  const joined = texts("weekly", data).join("\n");
  assertStringIncludes(joined, "보호자가 확인한 것으로 남은 알림은 없습니다. 누가 확인했는지 알 수 없는 알림은 2건입니다.");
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
  assertEquals(mask.question("공릉동b 는?"), { text: "가구 C 는?", householdIds: [idOf("emergency")], unknownNames: [], unclear: [] });
  assertEquals(mask.question("상계 111호는?").householdIds, []);
  // 직접 쓴 "가구 B"가 다른 집으로 읽히지 않는다.
  assertEquals(mask.question("가구 B는 어때?"), { text: "어느 집는 어때?", householdIds: [], unknownNames: ["가구 B"], unclear: [] });
});

Deno.test("전화번호 모양을 가린다", () => {
  for (const phone of ["010-0000-0001", "01000000001", "010 0000 0001", "+82 10-0000-0001", "02)000-0001", "000-0001", "０１０-００００-０００１", "공일공 공공공공 공공공일", ..."ㅡ‐‑−/,_·~:\u200b".split("").map((c) => `010${c}0000${c}0001`)]) {
    const { text } = createMask([]).question(`번호 ${phone} 맞아?`);
    assertFalse(/\d{3}|공공/.test(text), text);
  }
  assertEquals(maskPhones("12월 28일 9시 5분 알림 3건"), "12월 28일 9시 5분 알림 3건");
});

Deno.test("별칭은 다른 낱말 속에서 찾지 않고, 띄어쓰기와 부호가 달라도 찾는다", () => {
  const ask = (alias: string, text: string) => {
    const { households } = pick("quiet");
    households[0].alias = alias;
    return createMask(households).question(text);
  };
  for (const [alias, text] of [
    ["상계동 가", "상계동 가구 중 확인이 필요한 집은?"],
    ["은지", "확인이 필요한 집은 지금 몇 곳이야?"],
    ["은지", "쓰러진 집은 지금 어디야?"],
  ]) {
    const { unclear, ...found } = ask(alias, text);
    assertEquals(found, { text, householdIds: [], unknownNames: [] });
    assertEquals(unclear.length, 1); // 집은 고르지 않지만, 별칭일 수도 있어 밖으로 보내지 않는다
  }
  for (const [alias, text] of [
    ["상계동 가", "상계동 가는 어때?"],
    ["은지", "은지네 어때?"],
    ["노원-101", "노원 101 어때?"],
    ["노원 101", "노원-101 어때?"],
    ["노원 101", "노원101은 어때?"],
    ["상계 1호", "상계 1호어때?"],
  ]) assertEquals(ask(alias, text).householdIds.length, 1, `${alias} / ${text}`);
  // 숫자뿐인 별칭이 전화번호를 쪼개지 않는다.
  assertEquals(ask("0000", "010-0000-0001 이 번호 누구 거야"), { text: "(번호) 이 번호 누구 거야", householdIds: [], unknownNames: [], unclear: [] });
});

Deno.test("같은 이름의 집은 모두 찾고, 등록되지 않은 이름은 따로 돌려준다", () => {
  const { households } = pick("quiet", "noResponse");
  households.forEach((h) => h.alias = "상계동 A");
  assertEquals(createMask(households).question("상계동 a 어때?").householdIds, [idOf("quiet"), idOf("noResponse")]);
  const mask = createMask(pick("noResponse").households);
  assertEquals(mask.question("상계 1호랑 상계 9호 활동은?"), { text: "가구 A랑 어느 집 활동은?", householdIds: [idOf("noResponse")], unknownNames: ["상계 9호"], unclear: [] });
  assertEquals(mask.question("상계9 어때?").unknownNames, ["상계9"]);
  assertEquals(mask.question("상계 3건, 최근 7일 알림 2건").unknownNames, []);
});

// ---------- 두 번째 검토에서 나온 입력 (2026-12-28) ----------

Deno.test("확인이 필요한 집은 열린 알림을 모두 적고, 늦은 대답이 새 알림을 가리지 않는다", () => {
  const data = pick("noResponse");
  data.alerts[0].alert_actions.push(act("check_ok_late", "06:40"));
  data.alerts.push({ ...data.alerts[0], id: "new", stage: "guardian", occurred_at: "2026-12-28T14:10:00+09:00", created_at: "2026-12-28T14:10:00+09:00", alert_actions: [] });
  const list = attentionFacts(data, NOW).map((f) => f.text);
  assertStringIncludes(list[1], "5시 40분에 생긴 무응답 알림이 기관 단계");
  assertStringIncludes(list[2], "14시 10분에 생긴 무응답 알림이 보호자 단계이고, 아직 아무도 확인하지 않았습니다.");
  assertFalse(list.join().includes("대답했습니다"));

  const cold = pick("noResponse");
  Object.assign(cold.alerts[0], { kind: "temp_low", occurred_at: "2026-12-28T02:00:00+09:00", state: "acknowledged", alert_actions: [act("acknowledged", "02:30", { role: "staff" }), act("temp_normal", "06:00")] });
  cold.alerts.push({ ...cold.alerts[0], id: "again", stage: "guardian", state: "open", occurred_at: "2026-12-28T12:00:00+09:00", alert_actions: [] });
  const again = attentionFacts(cold, NOW).map((f) => f.text).join("\n");
  assertStringIncludes(again, "12시에 생긴 온도 낮음 알림이 보호자 단계");
  assertFalse(again.includes("정상으로 돌아왔습니다"));
});

Deno.test("방금 설치한 집을 기기가 없는 집이라고 쓰지 않는다", () => {
  const data = pick("quiet");
  data.assignments[0].valid_from = "2026-12-28T14:05:00+09:00";
  data.activity = [];
  assertEquals(activityFact(data.households[0], data, NOW).text, "상계 11호: 12월 28일 14시 5분에 기기를 놓아 아직 한 시간 단위의 움직임 기록이 없습니다.");
});

Deno.test("기록이 오지 않는 집을 요약 첫머리에 적는다", () => {
  const data = pick("noRecord", "offlineEarly", "quiet");
  const headlines = briefingFacts("daily", data, NOW, idsOf(data)).filter((f) => f.headline).map((f) => f.text);
  assertStringIncludes(headlines[0], "지금 확인이 필요한 집은 없습니다.");
  assertEquals(headlines[1], "기기에서 지금 기록이 오지 않는 집은 2곳입니다: 중계 7호, 하계 13호.");
});

Deno.test("별칭 뒤에 흔한 말이 붙어도 찾고, 정하지 못하면 분명하지 않다고 알린다", () => {
  const ask = (alias: string, text: string) => {
    const { households } = pick("quiet", "noResponse");
    households[0].alias = alias;
    return createMask(households).question(text);
  };
  for (const [alias, text] of [
    ["어머니 댁", "어머니 댁엔 별일 없지?"], ["어머니 댁", "어머니 댁에선?"], ["영숙", "영숙이네는 지금 어때?"], ["영숙", "영숙씨 온도는?"], ["영숙", "영숙이네집은?"],
    ["상계동 가", "상계동 가엔 별문제 있나"], ["101-1204", "101-1204 지금 어때?"], ["상계 11호", "상계11호상계1호 둘 다 괜찮은 거지?"],
  ]) {
    const found = ask(alias, text);
    assert(found.householdIds.includes(idOf("quiet")), text);
    assertEquals(found.unclear, [], text);
  }
  assertEquals(ask("상계 11호", "상계11호상계1호 둘 다 괜찮은 거지?").householdIds.length, 2);
  for (const [alias, text, likely] of [["영숙", "영숙할매 어때", true], ["행복빌라", "행복 빌라 어때", false], ["은지", "집은 지금 어때", false], ["영숙", "우리영숙이 어때", true]] as const) {
    const found = ask(alias, text);
    assertEquals([found.householdIds, found.unclear], [[], [{ alias, ids: [idOf("quiet")], likely }]], text);
  }
  assertEquals(ask("101-1204", "010-101-1204 누구야").text, "(번호) 누구야");
});

// ---------- PR #100 검토에서 나온 입력 (2026-12-29) ----------

Deno.test("확인이 필요한 집이 없어도 기록이 오지 않는 집과 보호자 단계 알림을 함께 준다", () => {
  const data = pick("quiet", "noRecord", "offlineEarly");
  assertEquals(attentionFacts(data, NOW).map((f) => f.text), [
    "기관 단계 알림이 열린 집은 없습니다.",
    "기기에서 지금 기록이 오지 않는 집은 2곳입니다: 중계 7호, 하계 13호.",
    "보호자 단계 알림이 열린 집은 1곳입니다.",
    "하계 13호: 마지막 수신 12월 28일 8시 40분 뒤에 생긴 연결 끊김 알림이 보호자 단계이고, 아직 아무도 확인하지 않았습니다.",
  ]);
  assertEquals(attentionFacts(pick("quiet"), NOW).map((f) => f.text), ["기관 단계 알림이 열린 집은 없습니다."]);
  // 확인이 필요한 집이 있을 때도 기록이 오지 않는 다른 집을 빠뜨리지 않는다.
  const some = attentionFacts(pick("noResponse", "noRecord"), NOW).map((f) => f.text);
  assertEquals([some[0], some.at(-1)], ["지금 확인이 필요한 집은 1곳입니다.", "기기에서 지금 기록이 오지 않는 집은 1곳입니다: 중계 7호."]);
});

Deno.test("최근 7일 알림이 0건이면 기록이 오지 않는 집을 함께 준다", () => {
  const data = pick("quiet", "noRecord");
  const week = "최근 7일(12월 22일부터 12월 28일까지) 알림이 없었습니다.";
  const lines = (only: BriefingData["households"][number] | null) => weeklyAlertFacts(data, NOW, only).map((f) => f.text);
  assertEquals(lines(null), [week, "기기에서 지금 기록이 오지 않는 집은 1곳입니다: 중계 7호."]);
  assertEquals(lines(data.households[0]), [`상계 11호: ${week}`]);
  assertEquals(lines(data.households[1]), [`중계 7호: ${week}`, "중계 7호: 기기가 아직 한 번도 기록을 보내지 않았습니다."]);
  data.households[0].last_seen_at = "2026-12-28T09:30:00+09:00";
  assertStringIncludes(lines(data.households[0])[1], "상계 11호: 기기 연결이 끊겨 있습니다.");
  data.households[0].has_device = false;
  assertEquals(lines(data.households[0])[1], "상계 11호: 등록된 기기가 없습니다.");
});

Deno.test("보이지 않는 글자가 끼어도 별칭을 가린다", () => {
  const mask = createMask(pick("noResponse").households);
  for (const hidden of ["\u200b", "\u00ad", "\u2060", "\ufeff", "\u3164"]) {
    assertEquals(mask.question(`상${hidden}계${hidden}1${hidden}호 어때?`).text, "가구 A 어때?", hidden.codePointAt(0)!.toString(16));
  }
});

Deno.test("확인이 필요한 집이 있어도 그 밖에 보호자 단계 알림이 열린 집의 이름을 적는다", () => {
  const list = attentionFacts(pick("noResponse", "offlineEarly", "quiet"), NOW).map((f) => f.text);
  assertEquals([list[0], ...list.slice(-2)], [
    "지금 확인이 필요한 집은 1곳입니다.",
    "그 밖에 보호자 단계 알림이 열린 집은 1곳입니다: 하계 13호.",
    "기기에서 지금 기록이 오지 않는 집은 1곳입니다: 하계 13호.",
  ]);
  assertFalse(list.join().includes("하계 13호: "));
  // 확인이 필요한 집의 보호자 단계 알림은 그 집의 문장에 이미 있다.
  const data = pick("noResponse");
  data.alerts.push({ ...data.alerts[0], id: "early", stage: "guardian" });
  assertFalse(attentionFacts(data, NOW).some((f) => f.text.startsWith("그 밖에")));
});
