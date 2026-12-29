"""A4 분석 시험: 입력 확인, 오탐, 미탐 의심, 기준 견주기, 보고서 (PRD A4). 입력은 모두 지어낸 값이다."""

import contextlib
import datetime as dt
import io
import tempfile
import unittest
from pathlib import Path

import pandas as pd

from a2_threshold import daytime_idle_runs
from a4_analysis import Result, alert_table, analyze
from a4_load import InputError, load_tables
from a4_report import frac, main, notices, per_day, render
from a4_synthetic import Cloud, ask, home, seq_of
from records import prepare
from synthetic_records import Boot, at, frame

DAY = "2026-12-30"
FIRST = dt.date(2026, 12, 30)


def load(cloud: Cloud, edit=None, **options):
    """CSV로 썼다가 다시 읽는다. `edit(폴더)`로 파일을 망가뜨린다."""
    with tempfile.TemporaryDirectory() as folder:
        cloud.write(Path(folder))
        if edit:
            edit(Path(folder))
        return load_tables(Path(folder), **options)


def run(cloud: Cloud, last: dt.date = FIRST, **options) -> Result:
    return analyze(load(cloud, no_alerts=not cloud.rows["alerts"], **options), FIRST, last)


def one_house(*boots: Boot) -> Cloud:
    cloud = Cloud().add_household("house-a", "dev-a")
    for boot in boots:
        cloud.add_boot(boot)
    return cloud


def spans(intervals, hours: float = 1) -> list[tuple[str, str]]:
    """`hours`시간 이상인 구간만 '시:분'으로."""
    return [(s.strftime("%d %H:%M"), e.strftime("%d %H:%M")) for s, e in intervals if e - s >= pd.Timedelta(hours=hours)]


def whats(result: Result) -> list[str]:
    return [s.what for s in result.suspects]


def counts_at(result: Result, hours: int):
    return next(x for x in result.limits if x.hours == hours)


class LoadTest(unittest.TestCase):
    def setUp(self):
        self.cloud = one_house(home("dev-a", f"{DAY} 09:00", f"{DAY} 10:00"))
        self.cloud.add_alert("house-a", "dev-a", "offline", f"{DAY} 09:30", reason="normal")

    def error(self, edit, **options) -> str:
        with self.assertRaises(InputError) as caught:
            load(self.cloud, edit, **options)
        return str(caught.exception)

    def test_reads_types(self):
        t = load(self.cloud)
        self.assertEqual(t.records["test_mode"].unique().tolist(), [False])
        self.assertEqual(str(t.alerts["occurred_at"].iloc[0]), f"{DAY} 09:30:00+09:00")
        self.assertEqual(t.settings["night_from"].iloc[0], pd.Timedelta(hours=22))

    def test_missing_folder_and_files_are_listed_together(self):
        with self.assertRaisesRegex(InputError, "폴더가 없습니다"):
            load_tables(Path("/nonexistent-a4"))

        def drop(folder):
            (folder / "alerts.csv").unlink()
            (folder / "settings.csv").unlink()

        message = self.error(drop)
        self.assertRegex(message, "alerts.csv: 파일이 없습니다.*--no-alerts")
        self.assertIn("settings.csv: 파일이 없습니다", message)

    def test_missing_column_is_named(self):
        def drop(folder):
            pd.read_csv(folder / "alerts.csv").drop(columns=["close_reason", "stage"]).to_csv(folder / "alerts.csv", index=False)

        self.assertIn("alerts.csv: 열이 빠졌습니다: stage, close_reason", self.error(drop))

    def test_truncated_file_is_found(self):
        def cut(folder):
            pd.read_csv(folder / "records.csv").head(10).to_csv(folder / "records.csv", index=False)

        self.assertIn("파일의 줄 수(10줄)가 다릅니다", self.error(cut))

    def test_records_can_be_split_and_overlap(self):
        def split(folder):
            rows = pd.read_csv(folder / "records.csv", dtype="str")
            for i, part in enumerate((rows.head(40), rows.tail(40))):
                part.assign(total_rows=len(part)).to_csv(folder / f"records_{i}.csv", index=False)
            (folder / "records.csv").unlink()

        self.assertEqual(len(load(self.cloud, split).records), len(load(self.cloud).records))

    def test_empty_tables(self):
        self.assertIn("records.csv: 줄이 없습니다", self.error(lambda f: (f / "records.csv").write_text("")))
        self.assertIn("--no-alerts", self.error(lambda f: (f / "alerts.csv").write_text("")))
        self.assertTrue(load(self.cloud, lambda f: (f / "alerts.csv").unlink(), no_alerts=True).alerts.empty)

    def test_no_alerts_option_with_alerts_stops(self):
        with self.assertRaisesRegex(InputError, "알림이 1줄 있는데 --no-alerts"):
            load(self.cloud, no_alerts=True)
        self.assertTrue(load(self.cloud, lambda f: (f / "alerts.csv").write_text(""), no_alerts=True).alerts.empty)

    def test_numbers_shortened_by_excel_stop(self):
        def excel(folder):
            rows = pd.read_csv(folder / "records.csv", dtype="str")
            rows["t_ms"] = "1.79856E+12"
            rows.to_csv(folder / "records.csv", index=False)

        self.assertRegex(self.error(excel), "`t_ms` 열에 읽을 수 없는 값이 64줄")

    def test_ai_demo_households_stop(self):
        self.cloud.add_household("a1de0000-0000-4000-8000-000000000001", "ai-demo-1")
        message = self.error(lambda f: None)
        self.assertIn("assignments.csv: AI 시연용으로 지어낸 자료가 1줄", message)
        self.assertIn("settings.csv: AI 시연용으로 지어낸 자료가 1줄", message)

    def test_closed_alerts_without_any_action_stop(self):
        self.assertIn("처리 기록이 하나도 없습니다", self.error(lambda f: (f / "alert_actions.csv").write_text("")))

    def test_time_without_zone_and_unknown_value_stop_without_showing_the_value(self):
        def spoil(folder):
            rows = pd.read_csv(folder / "alerts.csv", dtype="str")
            rows["created_at"] = "2026-12-30 09:30:00"
            rows["close_reason"] = "secret-text"
            rows.to_csv(folder / "alerts.csv", index=False)

        message = self.error(spoil)
        self.assertIn("`created_at` 열에 읽을 수 없는 값이 1줄", message)
        self.assertIn("`close_reason` 열에 읽을 수 없는 값이 1줄", message)
        self.assertNotIn("secret-text", message)

    def test_no_real_records_in_period_stops(self):
        test_mode = Boot("dev-a", 1, f"{DAY} 09:00", test_mode=True).env_every_minute(f"{DAY} 09:00", f"{DAY} 10:00")
        with self.assertRaisesRegex(InputError, "실제 모드 기록이 없습니다"):
            run(one_house(test_mode))


class FalseAlarmTest(unittest.TestCase):
    def setUp(self):
        self.cloud = one_house(home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00"))

    def table(self, last: dt.date = FIRST):
        self.result = run(self.cloud, last)
        return alert_table(self.result.alerts)

    def add(self, kind, when=f"{DAY} 10:00", **options):
        return self.cloud.add_alert("house-a", "dev-a", kind, when, **options)

    def test_test_alerts_are_left_out(self):
        self.add("emergency", reason="false_alarm", test_mode=True)
        self.add("emergency", reason="normal")
        t = self.table()["emergency"]
        self.assertEqual((t["all"], t["false_alarm"], self.result.test_alerts), (1, 0, 1))

    def test_auto_closed_alerts_are_counted_apart(self):
        self.add("temp_high", reason="normal", by="system", actions=("temp_normal",))
        self.add("temp_low", reason="normal", actions=("temp_normal", "acknowledged"))  # 돌아왔지만 사람이 닫음
        self.add("offline", reason="device_issue", by="system", actions=("reconnected",))
        self.add("offline", f"{DAY} 12:00", reason="device_issue", by="system", actions=("reconnected",), stage="agency")  # 운영자
        self.add("emergency", reason="false_alarm", by="system")  # 운영자
        t = self.table()
        self.assertEqual((t["temp_high"]["auto"], t["temp_high"]["person"]), (1, 0))
        self.assertEqual((t["temp_low"]["auto"], t["temp_low"]["person"], t["temp_low"]["person:normal"]), (0, 1, 1))
        self.assertEqual((t["offline"]["auto"], t["offline"]["operator"]), (1, 1))
        self.assertEqual((t["emergency"]["operator"], t["emergency"]["closed"]), (1, 1))

    def test_many_actions_on_one_alert_count_once(self):
        alert = self.add("no_response", reason="outing", actions=("notified_guardian", "acknowledged", "acknowledged", "check_ok_late"))
        self.cloud.add_action(alert, "system", "closed", f"{DAY} 10:31")
        self.cloud.add_action(alert, "member", "visit_result", f"{DAY} 11:00")
        t = self.table()["no_response"]
        self.assertEqual((t["all"], t["closed"], t["person"], t["person:outing"], t["auto"]), (1, 1, 1, 1, 0))

    def test_open_alerts_and_missing_reasons(self):
        self.add("no_response")
        self.add("no_response", state="acknowledged", actions=("acknowledged",))
        self.add("emergency", state="closed")
        t = self.table()
        self.assertEqual((t["no_response"]["all"], t["no_response"]["open"], t["no_response"]["closed"]), (2, 2, 0))
        self.assertEqual((t["emergency"]["none"], t["emergency"]["no_reason"], t["emergency"]["closed"]), (1, 1, 1))

    def test_period_is_korean_days(self):
        self.add("emergency", "2026-12-29 23:59")
        self.add("emergency", "2026-12-30 00:00")
        self.add("emergency", "2026-12-30 23:59")
        self.add("emergency", "2026-12-31 00:00")
        self.assertEqual(self.table()["emergency"]["all"], 2)

    def test_daily_counts_stop_at_the_end_of_the_data(self):
        self.add("emergency", reason="false_alarm")
        self.add("emergency", "2026-12-31 09:00", reason="false_alarm")
        self.table(dt.date(2026, 12, 31))
        text = render(self.result)
        self.assertIn("2/2건 (100%)", text)
        self.assertIn("| 하루 오탐 수 (오작동) | 1건 / 1.0일 = 하루 1.00건 |", text)
        self.assertIn("자료 끝 뒤에 생긴 알림 1건", text)

    def test_household_days(self):
        self.cloud.add_household("house-b", "dev-b", f"{DAY} 12:00").add_boot(home("dev-b", f"{DAY} 06:00", "2026-12-31 00:00"))
        self.table()
        self.assertAlmostEqual(self.result.household_days["가구 1"], 1, places=2)
        self.assertAlmostEqual(self.result.household_days["가구 2"], 0.5, places=2)

    def test_fractions_show_both_numbers(self):
        self.assertEqual(frac(1, 4), "1/4건 (25%)")
        self.assertEqual(frac(0, 0), "0/0건 (계산할 수 없음)")
        self.assertEqual(per_day(3, 26), "3건 / 26.0일 = 하루 0.12건")
        self.assertEqual(per_day(0, 0), "0건 / 0일 (계산할 수 없음)")


class IdleRunsTest(unittest.TestCase):
    def test_same_as_a2_with_default_settings(self):
        boot = home("dev-a", f"{DAY} 05:00", "2026-12-31 12:00", [(f"{DAY} 09:00", f"{DAY} 15:00")])
        unit = run(one_house(boot), dt.date(2026, 12, 31)).units[0]
        a2 = daytime_idle_runs(prepare(frame(boot.rows())))
        ours = [(s, e) for s, e in unit.runs if s < at("2026-12-31 11:00")]
        theirs = [(s, e) for s, e in zip(a2["start"], a2["end"]) if s < at("2026-12-31 11:00")]
        self.assertEqual(ours, theirs)

    def test_run_over_midnight_when_night_starts_late(self):
        quiet = [(f"{DAY} 19:00", "2026-12-31 12:00")]
        cloud = Cloud().add_household("house-a", "dev-a")
        cloud.rows["settings"][0].update(night_from="02:00:00", night_to="06:00:00")
        cloud.add_boot(home("dev-a", f"{DAY} 12:00", "2026-12-31 12:00", quiet, day=("00:00", "24:00")))
        result = run(cloud, dt.date(2026, 12, 31))
        self.assertEqual(spans(result.units[0].runs), [("30 19:00", "31 02:00"), ("31 06:00", "31 11:59")])
        self.assertEqual(counts_at(result, 6).runs, {"가구 1": 1})

    def test_silence_is_not_idle(self):
        """꺼져 있던 시간은 무동작이 아니다. 이어 붙이면 기준을 넘을 구간은 '모름'이다."""
        before = home("dev-a", f"{DAY} 07:00", f"{DAY} 11:00", [(f"{DAY} 08:00", f"{DAY} 12:00")])
        after = home("dev-a", f"{DAY} 14:00", f"{DAY} 20:00", [(f"{DAY} 13:00", f"{DAY} 18:00")], boot_id=2)
        cloud = one_house(before, after).add_boot(Boot("dev-a", 3, f"{DAY} 21:00").env_every_minute(f"{DAY} 21:00", f"{DAY} 21:05"))
        result = run(cloud)
        self.assertEqual(spans(result.units[0].runs, 2), [("30 08:00", "30 11:00"), ("30 14:00", "30 18:00")])
        self.assertEqual((counts_at(result, 8).runs["가구 1"], counts_at(result, 8).unknown), (0, 1))
        self.assertEqual(result.counts["idle_unknown"], 1)
        self.assertNotIn("무동작인데 확인 질문 없음", whats(result))

    def test_lost_records_are_not_idle(self):
        boot = home("dev-a", f"{DAY} 07:00", f"{DAY} 20:00", [(f"{DAY} 08:00", f"{DAY} 18:00")])
        cloud = Cloud().add_household("house-a", "dev-a").add_boot(boot, lose=(f"{DAY} 12:00", f"{DAY} 12:03"))
        result = run(cloud)
        self.assertEqual(spans(result.units[0].runs, 2), [("30 08:00", "30 11:55"), ("30 12:05", "30 18:00")])
        self.assertEqual(result.counts["idle_unknown"], 1)

    def test_away_and_changed_settings(self):
        boot = home("dev-a", f"{DAY} 07:00", f"{DAY} 22:00", [(f"{DAY} 08:00", f"{DAY} 21:30")])
        cloud = one_house(boot).add_settings("house-a", f"{DAY} 10:00", away_until=f"{DAY} 15:00")
        cloud.add_settings("house-a", f"{DAY} 14:00", night_from="20:00:00")  # 일찍 돌아오심, 밤이 20시로 바뀜
        self.assertEqual(spans(run(cloud).units[0].runs), [("30 08:00", "30 10:00"), ("30 14:00", "30 20:00")])

    def test_sensor_on_through_lost_records_until_release(self):
        def boot() -> Boot:
            b = Boot("dev-a", 1, f"{DAY} 07:00").env_every_minute(f"{DAY} 07:00", f"{DAY} 20:00").motion(f"{DAY} 08:00", "3h")
            return b.motion(f"{DAY} 16:00")

        released = Cloud().add_household("house-a", "dev-a").add_boot(boot(), lose=(f"{DAY} 09:00", f"{DAY} 09:03"))
        self.assertEqual(spans(run(released).units[0].runs), [("30 07:00", "30 08:00"), ("30 11:00", "30 16:00"), ("30 16:00", "30 19:59")])
        # 해제 기록까지 빠졌으면 언제 꺼졌는지 모르므로 빈 곳에서 끝낸다.
        lost = Cloud().add_household("house-a", "dev-a").add_boot(boot(), lose=(f"{DAY} 10:59", f"{DAY} 11:02"))
        self.assertEqual(spans(run(lost).units[0].runs)[1], ("30 11:05", "30 16:00"))

    def test_sensor_held_on_is_not_idle(self):
        boot = Boot("dev-a", 1, f"{DAY} 07:00").env_every_minute(f"{DAY} 07:00", f"{DAY} 20:00").motion(f"{DAY} 08:00", "3h")
        unit = run(one_house(boot)).units[0]
        self.assertEqual(spans(unit.runs), [("30 07:00", "30 08:00"), ("30 11:00", "30 19:59")])
        self.assertEqual(unit.stuck, 1)


class MissTest(unittest.TestCase):
    def quiet_day(self, start="08:00", end="18:00") -> Boot:
        return home("dev-a", f"{DAY} 07:00", f"{DAY} 21:00", [(f"{DAY} {start}", f"{DAY} {end}")])

    def test_long_idle_without_question_is_suspect(self):
        result = run(one_house(self.quiet_day()))
        self.assertEqual(whats(result), ["무동작인데 확인 질문 없음"])

    def test_question_clears_suspicion(self):
        result = run(one_house(ask(self.quiet_day(), f"{DAY} 16:00:10")))
        self.assertEqual((whats(result), result.counts["idle_asked"]), ([], 1))

    def test_limit_in_force_is_used(self):
        cloud = one_house(self.quiet_day("09:00", "16:00"))
        self.assertEqual(whats(run(cloud)), [])
        cloud.add_settings("house-a", f"{DAY} 12:00", idle_limit_min=360)
        self.assertEqual(whats(run(cloud)), ["무동작인데 확인 질문 없음"])

    def test_no_question_is_expected_during_an_alert(self):
        boot = self.quiet_day().add(f"{DAY} 07:45", "event", name="emergency")
        cloud = one_house(boot)
        cloud.add_alert("house-a", "dev-a", "emergency", f"{DAY} 07:45", seq=seq_of(boot, "emergency"), stage="agency")
        result = run(cloud)
        self.assertEqual((whats(result), result.counts["idle_busy"]), ([], 1))

    def test_event_without_alert(self):
        boot = home("dev-a", f"{DAY} 07:00", f"{DAY} 12:00")
        boot.add(f"{DAY} 09:00", "event", name="emergency").add(f"{DAY} 09:05", "event", name="emergency")
        cloud = one_house(boot)
        self.assertEqual(len(run(cloud).suspects), 2)
        cloud.add_alert("house-a", "dev-a", "emergency", f"{DAY} 09:00", seq=seq_of(boot, "emergency"), actions=("emergency_repeated",))
        result = run(cloud)
        self.assertEqual((whats(result), result.counts["events"], result.counts["events_merged"]), ([], 2, 1))

    def test_new_emergency_after_release_is_not_merged(self):
        boot = home("dev-a", f"{DAY} 07:00", f"{DAY} 12:00")
        for clock, name in (("09:00", "emergency"), ("09:05", "emergency"), ("09:30", "alert_closed"), ("10:00", "emergency")):
            boot.add(f"{DAY} {clock}", "event", name=name)
        cloud = one_house(boot)
        cloud.add_alert("house-a", "dev-a", "emergency", f"{DAY} 09:00", seq=seq_of(boot, "emergency"), actions=("emergency_repeated",))
        result = run(cloud)
        self.assertEqual((result.counts["events_merged"], [s.start for s in result.suspects]), (1, [at(f"{DAY} 10:00")]))

    def test_going_out_later_does_not_excuse_a_missing_offline_alert(self):
        cloud = one_house(home("dev-a", f"{DAY} 07:00", f"{DAY} 09:00"), home("dev-a", f"{DAY} 15:00", f"{DAY} 16:00", boot_id=2))
        cloud.add_settings("house-a", f"{DAY} 12:00", away_until=f"{DAY} 14:30")
        self.assertEqual(whats(run(cloud)), ["1시간 넘게 끊겼는데 끊김 알림 없음"])

    def test_state_is_carried_over_the_start_of_the_period(self):
        """기간 전날 이미 알린 고온과 비상은 자정 뒤에 다시 알리지 않는다."""
        boot = home("dev-a", "2026-12-29 20:00", f"{DAY} 18:00", [("2026-12-29 21:00", f"{DAY} 18:00")])
        for _, fields in boot.items:
            if fields["type"] == "env":
                fields["temp_c"] = 34.0
        boot.add("2026-12-29 20:30", "event", name="temp_high").add("2026-12-29 21:00", "event", name="emergency")
        result = run(one_house(boot))
        self.assertEqual((whats(result), result.counts["idle_busy"], result.counts["events"]), ([], 1, 0))
        self.assertEqual(result.units[0].start, at(f"{DAY} 00:00"))

    def test_offline_without_alert(self):
        cloud = one_house(home("dev-a", f"{DAY} 07:00", f"{DAY} 10:00"), home("dev-a", f"{DAY} 12:00", f"{DAY} 13:00", boot_id=2))
        self.assertEqual(whats(run(cloud)), ["1시간 넘게 끊겼는데 끊김 알림 없음"])
        away = one_house(home("dev-a", f"{DAY} 07:00", f"{DAY} 10:00"), home("dev-a", f"{DAY} 12:00", f"{DAY} 13:00", boot_id=2))
        away.add_settings("house-a", f"{DAY} 09:00", away_until=f"{DAY} 11:30")
        self.assertEqual((whats(run(away)), run(away).counts["offline_away"]), ([], 1))
        cloud.add_alert("house-a", "dev-a", "offline", f"{DAY} 09:59:01")  # 마지막으로 받은 시각
        self.assertEqual(whats(run(cloud)), [])

    def test_temperature_without_event(self):
        def hot(minutes: int, event: bool = False) -> Cloud:
            boot = home("dev-a", f"{DAY} 07:00", f"{DAY} 12:00")
            for time, fields in boot.items:
                if fields["type"] == "env" and at(f"{DAY} 09:00") <= time < at(f"{DAY} 09:00") + pd.Timedelta(minutes=minutes):
                    fields["temp_c"] = 33.5
            if event:
                boot.add(f"{DAY} 09:30:05", "event", name="temp_high")
                cloud = one_house(boot)
                cloud.add_alert("house-a", "dev-a", "temp_high", f"{DAY} 09:30:05", seq=seq_of(boot, "temp_high"))
                return cloud
            return one_house(boot)

        self.assertEqual(whats(run(hot(25))), [])
        self.assertEqual(whats(run(hot(60))), ["온도가 30분 넘게 벗어났는데 온도 사건 없음"])
        self.assertEqual(whats(run(hot(60, event=True))), [])


class LimitsTest(unittest.TestCase):
    def test_counts_by_limit(self):
        result = run(one_house(home("dev-a", f"{DAY} 07:00", f"{DAY} 22:00", [(f"{DAY} 08:00", f"{DAY} 17:00")])))
        self.assertEqual([(x.hours, x.runs["가구 1"], x.most) for x in result.limits], [(4, 1, 2), (6, 1, 1), (8, 1, 1), (10, 0, 0), (12, 0, 0)])

    def test_answer_to_a_question_does_not_cut_the_run(self):
        """8시간에 물어서 버튼만 누르셨다. 기준이 10시간이었으면 그 버튼은 없었다."""
        boot = ask(home("dev-a", f"{DAY} 07:00", f"{DAY} 22:00", [(f"{DAY} 08:00", f"{DAY} 19:00")]), f"{DAY} 16:00:10")
        result = run(one_house(boot))
        self.assertEqual(spans(result.units[0].runs, 2), [("30 08:00", "30 16:01"), ("30 16:01", "30 19:00")])
        self.assertEqual(spans(result.units[0].what_if, 2), [("30 08:00", "30 19:00")])
        self.assertEqual(counts_at(result, 10).runs["가구 1"], 1)

    def test_own_button_press_cuts_the_run(self):
        boot = home("dev-a", f"{DAY} 07:00", f"{DAY} 22:00", [(f"{DAY} 08:00", f"{DAY} 19:00")])
        boot.add(f"{DAY} 14:30:10", "button", value=1).add(f"{DAY} 14:30:11", "button", value=0).add(f"{DAY} 14:30:11", "event", name="button")
        result = run(one_house(boot))
        self.assertEqual((counts_at(result, 6).runs["가구 1"], counts_at(result, 8).runs["가구 1"]), (1, 0))

    def answered_late(self, reason: str, *, by: str = "member", lose=None) -> Result:
        """8시간에 물었고 무응답 뒤 버튼을 누르고 움직이셨다. 무동작은 08:00~16:05."""
        boot = ask(home("dev-a", f"{DAY} 07:00", f"{DAY} 22:00", [(f"{DAY} 08:00", f"{DAY} 17:00")]), f"{DAY} 16:00:10", "check_ok_late")
        boot.motion(f"{DAY} 16:05")
        cloud = Cloud().add_household("house-a", "dev-a").add_boot(boot, lose=lose)
        cloud.add_alert("house-a", "dev-a", "no_response", f"{DAY} 16:15:10", reason=reason, by=by, seq=seq_of(boot, "check_no_response"))
        return run(cloud)

    def test_alert_outcomes_by_limit(self):
        for reason, key in (("outing", "harmless"), ("ems", "danger")):
            result = self.answered_late(reason)
            sure = [(getattr(x, key), getattr(x, f"{key}_unknown")) for x in result.limits]
            self.assertEqual(sure, [(1, 0), (1, 0), (1, 0), (0, 1), (0, 1)])
            other = "danger" if key == "harmless" else "harmless"
            self.assertEqual({(getattr(x, other), getattr(x, f"{other}_unknown")) for x in result.limits}, {(0, 0)})
            check = result.units[0].checks[0]
            self.assertEqual((check.outcome, check.moved, check.late_ok), ("no_response", True, True))

    def test_run_that_ended_after_a_question_is_unknown_for_longer_limits(self):
        result = self.answered_late("ems")
        self.assertEqual([(x.runs["가구 1"], x.after_question) for x in result.limits], [(1, 0), (1, 0), (1, 0), (0, 1), (0, 1)])
        text = render(result)
        self.assertIn("- 10시간으로 늘리면: 1건 → 0건, 질문 뒤 끝나 모름 1건. 병원·119로 끝난 무응답 알림 1건은 모른다(늦어질 수 있음).", text)
        self.assertIn("모름 1 (늦어질 수 있음)", text)
        self.assertNotIn("병원·119로 끝난 무응답 알림이 없다", text)

    def test_danger_is_never_denied(self):
        """질문 기록이 빠지거나 운영자가 SQL로 닫아도 119 알림이 없었다고 쓰지 않는다."""
        lost = self.answered_late("ems", lose=(f"{DAY} 15:58", f"{DAY} 16:02"))
        self.assertEqual((lost.outcomes["danger"], lost.outcomes["danger_unplaced"]), (1, 1))
        self.assertIn("병원·119로 끝난 무응답 알림 1건 가운데 1건은 기록이 끊겨 기준 견주기에 넣지 못했다", render(lost))
        operator = self.answered_late("ems", by="system")
        self.assertEqual((operator.outcomes["danger"], counts_at(operator, 8).danger), (1, 1))
        for result in (lost, operator):
            self.assertNotIn("병원·119로 끝난 무응답 알림이 없다", render(result))

    def test_shorter_limits_do_not_promise_the_same_alerts(self):
        text = render(run(one_house(home("dev-a", f"{DAY} 07:00", f"{DAY} 22:00", [(f"{DAY} 08:00", f"{DAY} 13:00")]))))
        self.assertIn("4시간으로 줄이면: 1건. 늘어난 질문 1건이 무응답 알림이 됐을지는 이 자료로 알 수 없다", text)

    def test_run_during_an_open_alert_is_told(self):
        boot = ask(home("dev-a", f"{DAY} 00:00", f"{DAY} 22:00", [(f"{DAY} 09:00", f"{DAY} 18:00")]), f"{DAY} 07:50", "check_no_response")
        cloud = one_house(boot)
        cloud.add_alert("house-a", "dev-a", "no_response", f"{DAY} 08:05", seq=seq_of(boot, "check_no_response"))
        self.assertEqual(counts_at(run(cloud), 8).busy, 1)


class ReportTest(unittest.TestCase):
    def call(self, *args: str) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = main(list(args))
        return code, out.getvalue(), err.getvalue()

    def test_one_device_report_hides_ids(self):
        cloud = one_house(home("dev-a", f"{DAY} 07:00", f"{DAY} 21:00", [(f"{DAY} 08:00", f"{DAY} 18:00")]))
        cloud.add_alert("house-a", "dev-a", "emergency", f"{DAY} 07:30", reason="false_alarm")
        text = render(run(cloud))
        for hidden in ("house-a", "dev-a", "alert-1"):
            self.assertNotIn(hidden, text)
        self.assertIn("> **먼저 확인:** 가구 1곳, 기록이 있는 기기 1대다", text)
        self.assertIn("1/1건 (100%)", text)
        self.assertIn("| 가구 1 | 무동작인데 확인 질문 없음 | 12-30 08:00 | 12-30 18:00 |", text)

    def test_missing_records_file_is_told(self):
        def two_houses(*boots_a) -> Cloud:
            cloud = one_house(*boots_a).add_household("house-b", "dev-b")
            return cloud.add_boot(home("dev-b", f"{DAY} 07:00", f"{DAY} 10:00")).add_boot(home("dev-b", f"{DAY} 13:00", f"{DAY} 15:00", boot_id=2))

        whole = two_houses(home("dev-a", f"{DAY} 07:00", f"{DAY} 15:00"))
        self.assertEqual(notices(run(whole)), [])
        cut = two_houses(home("dev-a", f"{DAY} 07:00", f"{DAY} 10:00"), home("dev-a", f"{DAY} 13:00", f"{DAY} 15:00", boot_id=2))
        cut.add_alert("house-a", "dev-a", "emergency", f"{DAY} 11:00", seq=999)
        self.assertRegex("".join(notices(run(cut))), "기록이 없는 알림 1건, 모든 기기가 함께 1시간 넘게 빈 때 1번")

    def test_report_without_alerts(self):
        text = render(run(one_house(home("dev-a", f"{DAY} 07:00", f"{DAY} 12:00"))))
        self.assertIn("0/0건 (계산할 수 없음)", text)

    def test_demo_command(self):
        with tempfile.TemporaryDirectory() as folder:
            code, out, _ = self.call("--demo", "--out", folder)
            text = (Path(folder) / "A4_연습_보고서.md").read_text(encoding="utf-8")
        self.assertEqual(code, 0)
        self.assertIn("A4_연습_보고서.md", out)
        self.assertIn("지어낸 자료로 만든 연습 보고서다", text)
        self.assertIn("시험 알림 1건은 뺐다", text)

    def test_problem_is_told_without_a_traceback(self):
        with tempfile.TemporaryDirectory() as folder:
            code, _, err = self.call("--data", folder, "--out", folder)
        self.assertEqual(code, 1)
        self.assertIn("records.csv: 파일이 없습니다", err)


if __name__ == "__main__":
    unittest.main()
