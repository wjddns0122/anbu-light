"""A2 보고서 시험: 가구마다의 밤·외출·끊김, 14일 규칙, 올림과 제한, 맞춰 보기 (PRD A2). 입력은 모두 지어낸 값이다."""

import contextlib
import copy
import datetime as dt
import io
import tempfile
import unittest
from pathlib import Path

import pandas as pd

from a2_report import Home, cautions, homes_of, main, outcome, pick, render, span, trials, without_longest
from a2_threshold import choice, decide, limited
from a4_analysis import Result, analyze
from a4_load import load_tables
from a4_synthetic import Cloud, ask, home
from synthetic_records import Boot, at

DAY = "2026-12-30"
FIRST = dt.date(2026, 12, 30)
H = pd.Timedelta(hours=1)
M = pd.Timedelta(minutes=1)
S = pd.Timedelta(seconds=1)


def run(cloud: Cloud, last: str = DAY) -> Result:
    with tempfile.TemporaryDirectory() as folder:
        return analyze(load_tables(cloud.write(Path(folder)), skip_alerts=True), FIRST, dt.date.fromisoformat(last))


def one_house(*boots: Boot) -> Cloud:
    cloud = Cloud().add_household("house-a", "dev-a")
    for boot in boots:
        cloud.add_boot(boot)
    return cloud


def only(cloud: Cloud, last: str = DAY) -> Home:
    homes = homes_of(run(cloud, last))
    assert len(homes) == 1
    return homes[0]


def value(one: Home) -> pd.Timedelta:
    return choice(limited(one.runs["length"].max()))


class RoundingTest(unittest.TestCase):
    def test_rounds_up_to_a_choice(self):
        self.assertEqual(choice(limited(5 * H)), 6 * H)  # 여유를 더해 정확히 6시간
        self.assertEqual(choice(limited(5 * H + M)), 8 * H)  # 6시간 1분
        self.assertEqual(choice(limited(7 * H + S)), 12 * H)

    def test_limits(self):
        self.assertEqual((limited(1 * H), choice(limited(1 * H))), (4 * H, 4 * H))
        self.assertEqual((limited(13 * H), choice(limited(13 * H))), (12 * H, 12 * H))

    def test_seconds_over_are_shown_as_a_minute(self):
        self.assertEqual([span(6 * H), span(6 * H + S), span(30 * M), span(0 * M)], ["6시간", "6시간 1분", "30분", "0분"])

    def test_exact_lengths_from_records(self):
        for end, picked in (("14:00:10", "**6시간** (올리기 전 6시간)"), ("14:01:10", "**8시간** (올리기 전 6시간 1분)")):
            boot = home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00", [(f"{DAY} 09:00", f"{DAY} {end}")]).motion(f"{DAY} {end}")
            self.assertEqual(pick(only(one_house(boot)).runs), picked)

    def test_value_before_the_limit_is_shown(self):
        runs = pd.DataFrame({"length": [13 * H, 1 * H]})
        self.assertEqual(pick(runs), "**12시간** (올리기 전 14시간, 제한하면 12시간)")
        self.assertEqual(pick(without_longest(runs)), "**4시간** (올리기 전 2시간, 제한하면 4시간)")
        self.assertEqual(pick(without_longest(without_longest(runs))), "구간이 없어 계산할 수 없음")


class HomeTest(unittest.TestCase):
    def test_each_household_uses_its_own_night(self):
        cloud = Cloud()
        for name in ("a", "b"):  # 두 집 모두 정오에 처음 움직인다
            cloud.add_household(f"house-{name}", f"dev-{name}")
            cloud.add_boot(home(f"dev-{name}", f"{DAY} 00:00", "2026-12-31 00:00", day=("12:00", "22:00")))
        cloud.rows["settings"][-1].update(night_from="23:00:00", night_to="10:00:00")
        a, b = homes_of(run(cloud))
        self.assertEqual((a.runs["length"].max(), value(a)), (5 * H, 6 * H))  # 07:00~12:00
        self.assertEqual((b.runs["length"].max(), value(b)), (2 * H, 4 * H))  # 10:00~12:00

    def test_outing_with_and_without_the_setting(self):
        cloud = one_house(home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00", [(f"{DAY} 08:00", f"{DAY} 20:00")]))
        unset = only(cloud)
        self.assertEqual((unset.runs["length"].max(), value(unset)), (12 * H - 10 * S, 12 * H))
        self.assertEqual(value(Home("", H, None, None, {}, without_longest(unset.runs), unset.bridged)), 4 * H)
        cloud.add_settings("house-a", f"{DAY} 08:30", f"{DAY} 20:30")
        self.assertEqual(value(only(cloud)), 4 * H)

    def test_whole_day_outing_is_not_a_missing_day(self):
        cloud = one_house(home("dev-a", f"{DAY} 00:00", "2027-01-01 00:00"))
        cloud.add_settings("house-a", f"{DAY} 23:00", "2026-12-31 23:00")
        self.assertEqual(list(only(cloud, "2026-12-31").days.values()), ["full", "away"])

    def test_disconnected_days_are_not_idle(self):
        cloud = one_house(
            home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00"),
            home("dev-a", "2027-01-01 12:00", "2027-01-02 00:00", boot_id=2),
        )
        one = only(cloud, "2027-01-01")
        self.assertEqual(list(one.days.values()), ["full", "missing", "part"])
        self.assertEqual((one.data_days, value(one)), (2, 4 * H))
        text = render(run(cloud, "2027-01-01"))
        self.assertIn("빠진 날 1일 (12-31)", text)
        self.assertIn("| 빠진 날 1일. 끊긴 동안 움직임이 없었다면 12시간 |", text)
        self.assertIn("끊긴 동안에도 움직임이 없었다면 가장 긴 것이 15시간이고, 그때의 값은 12시간이다", text)

    def test_first_day_is_the_first_record_in_the_period(self):
        cloud = one_house(
            home("dev-a", "2026-12-29 13:00", "2026-12-29 20:00"),  # 기간 앞의 기록 뒤로 이틀이 끊겼다
            home("dev-a", "2027-01-01 00:00", "2027-01-02 00:00", boot_id=2),
        )
        one = only(cloud, "2027-01-01")
        self.assertEqual((one.first_day, list(one.days.values())), (dt.date(2027, 1, 1), ["full"]))
        self.assertEqual(one.bridged["length"].max(), one.runs["length"].max())  # 첫날 앞의 끊김은 세지 않는다

    def test_empty_ends_of_the_period_are_warned(self):
        cloud = one_house(home("dev-a", "2027-01-01 00:00", "2027-01-02 23:00"))
        cloud.add_household("house-b", "dev-b")  # 기록이 없는 가구는 건너뛴다
        r = run(cloud, "2027-01-05")
        front, back = (line for line in cautions(r, homes_of(r)) if line.startswith("가구") and "기간의" in line)
        self.assertRegex(front, "^가구 1은 기간의 앞 2일에 자료가 없다.*01-01부터 기록이 시작된 것이다")
        self.assertRegex(back, "^가구 1은 기간의 뒤 3일에 자료가 없거나")
        self.assertIn(f"> **먼저 확인:** {front}", render(r))
        full = run(one_house(home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00")))
        self.assertNotIn("기간의 앞", render(full))
        self.assertNotIn("기간의 뒤", render(full))

    def test_default_value_is_no_reason_to_change_the_setting(self):
        cloud = one_house(home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00"))
        self.assertNotIn("바꿀 근거가 없다", render(run(cloud)))
        cloud.rows["settings"][-1].update(idle_limit_min=360)
        self.assertRegex(render(run(cloud)), r"\| 가구 1 \| \*\*8시간\*\* \| 6시간 \| .*지금 설정을 바꿀 근거가 없다 \|")

    def test_day_in_progress_is_left_out(self):
        boot = home("dev-a", f"{DAY} 00:00", "2026-12-31 15:00", [("2026-12-31 08:00", "2026-12-31 15:00")])
        one = only(one_house(boot), "2026-12-31")
        self.assertEqual((list(one.days), value(one)), ([FIRST], 4 * H))

    def test_day_counts_once_the_night_has_begun(self):
        self.assertEqual(only(one_house(home("dev-a", f"{DAY} 00:00", f"{DAY} 22:30"))).today, dt.date(2026, 12, 31))

    def test_household_without_any_idle_run(self):
        sensor_on = home("dev-b", f"{DAY} 00:00", "2026-12-31 00:00", day=("00:00", "00:00")).add(f"{DAY} 00:00", "motion", value=1)
        cloud = one_house(home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00"))
        cloud.add_household("house-b", "dev-b").add_boot(sensor_on).add_household("house-c", "dev-c")
        r = run(cloud)
        _, b, c = homes_of(r)
        self.assertTrue(b.runs.empty)
        self.assertEqual(decide(b.runs, b.first_day, FIRST + dt.timedelta(days=14))[:2], (8 * H, "no_data"))
        self.assertEqual(decide(c.runs, c.first_day, c.today)[:2], (8 * H, "no_data"))
        text = render(r)
        self.assertIn("| 가구 2 | 1일 | - | 구간이 없어 계산할 수 없음 | - | 센서가 오래 켜진 때 1번. 1절을 먼저 본다 |", text)
        self.assertIn("| 가구 3 | **8시간** | 8시간 | 낮 무동작을 셀 수 없어 8시간을 그대로 쓴다. 까닭은 1절 |", text)

    def test_length_after_a_question_is_unknown(self):
        boot = home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00", [(f"{DAY} 08:00", f"{DAY} 16:30")])
        cloud = one_house(ask(boot, f"{DAY} 16:00:10"))
        one = only(cloud)
        self.assertEqual(one.runs["length"].max(), 8.5 * H - 10 * S)  # 답한 버튼(16:01:10)에서 끊지 않는다
        self.assertEqual([outcome(one, FIRST, x * H) for x in (4, 8, 12)], ["asked", "asked", "unknown"])
        text = render(run(cloud))
        self.assertIn("실제 질문이 나간 뒤 끝난 구간 1개는 실제 길이를 모른다", text)
        self.assertIn("| 12-30 | 08:00~16:30 | 8시간 30분 | 질문 뒤 끝나 모름 |", text)


class FourteenDaysTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        quiet = [(f"{DAY} 08:00", f"{DAY} 18:00"), ("2027-01-05 10:00", "2027-01-05 15:00")]
        cls.cloud = one_house(home("dev-a", f"{DAY} 00:00", "2027-01-14 00:00", quiet))

    def decided(self, last: str, cloud: Cloud | None = None):
        self.result = run(cloud or self.cloud, last)
        one = homes_of(self.result)[0]
        return one, decide(one.runs, one.first_day, one.today)[:3]

    def test_13_days_use_8_hours_and_show_the_early_value_apart(self):
        self.assertEqual(self.decided("2027-01-11")[1][:2], (8 * H, "first_14_days"))
        text = render(self.result)
        rule, early = text.split("### 지금까지의 자료로 미리 계산하면")
        self.assertIn("**모든 가구가 8시간이다.**", rule)
        self.assertNotIn("올리기 전", rule)
        self.assertIn("| 가구 1 | 13일 | 12-30 10시간 | **12시간** (올리기 전 11시간) | **6시간** (올리기 전 6시간) | - |", early)

    def test_outing_after_the_period_does_not_add_a_day(self):
        """자료가 자정에 끝나고 다음 날이 종일 외출이어도, 시작하지 않은 그날은 세지 않는다."""
        for last, away, reason in (("2027-01-11", "2027-01-12", "first_14_days"), ("2027-01-12", "2027-01-13", "personal")):
            cloud = copy.deepcopy(self.cloud).add_settings("house-a", f"{last} 23:00", f"{away} 23:00")
            one, decided = self.decided(last, cloud)
            self.assertEqual((decided[1], min(one.days), str(max(one.days))), (reason, FIRST, last))

    def test_14_days_use_the_personal_value(self):
        self.assertEqual(self.decided("2027-01-12")[1], (11 * H - 10 * S, "personal", 10 * H - 10 * S))
        text = render(self.result)
        self.assertIn("| 가구 1 | **12시간** | 8시간 | 최근 14일로 계산했다. 자료가 있는 날 14일 |", text)
        self.assertNotIn("미리 계산하면", text)

    def test_only_the_last_14_days_count(self):
        one, decided = self.decided("2027-01-13")
        self.assertEqual(decided, (6 * H - 10 * S, "personal", 5 * H - 10 * S))
        self.assertEqual((min(one.days), len(one.days)), (dt.date(2026, 12, 31), 14))


class TrialTest(unittest.TestCase):
    def test_value_comes_only_from_the_days_before(self):
        quiet = [(f"{DAY} 09:00", f"{DAY} 14:00"), ("2027-01-06 09:00", "2027-01-06 16:00")]
        cloud = one_house(home("dev-a", f"{DAY} 00:00", "2027-01-08 00:00", quiet))
        got = [(t.day.day, t.used_days, t.value, t.personal, t.fixed) for t in trials(only(cloud, "2027-01-07"))]
        # 1.6: 앞 7일의 가장 긴 5시간으로 6시간을 정했고 그날 7시간이 비었다. 1.7: 그 7시간까지 보고 8시간이 됐다.
        self.assertEqual(got, [(6, 7, 6 * H, "asked", "none"), (7, 8, 8 * H, "none", "none")])
        text = render(run(cloud, "2027-01-07"))
        self.assertIn("맞춰 본 날은 2일이다. 앞날로 정한 값이면 질문이 나갔을 날 1일, 모르는 날 0일이고, 고정 8시간이면 질문이 나갔을 날 0일", text)

    def test_missing_days_do_not_count_as_training_days(self):
        cloud = one_house(
            home("dev-a", f"{DAY} 00:00", "2027-01-01 00:00"),
            home("dev-a", "2027-01-02 00:00", "2027-01-08 00:00", boot_id=2),
        )
        self.assertEqual([(t.day.day, t.used_days) for t in trials(only(cloud, "2027-01-07"))], [(7, 7)])


class CommandTest(unittest.TestCase):
    def command(self, *args: str) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            return main(list(args)), out.getvalue()

    def test_demo_report(self):
        with tempfile.TemporaryDirectory() as folder:
            code, _ = self.command("--demo", "--out", folder)
            text = (Path(folder) / "A2_연습_보고서.md").read_text(encoding="utf-8")
        self.assertEqual(code, 0)
        for words in ("지어낸 자료로 만든 연습 보고서다", "학습 모델이 아니라 규칙이다", "위험을 더 빨리 찾는다는 말은 할 수 없다", "표본이 아주 작다"):
            self.assertIn(words, text)
        self.assertNotIn("demo-a", text)
        self.assertNotIn("house-a", text)

    def test_alert_files_are_not_read(self):
        with tempfile.TemporaryDirectory() as folder:
            data = one_house(home("dev-a", f"{DAY} 00:00", "2026-12-31 00:00")).write(Path(folder))
            (data / "alerts.csv").write_text("읽으면 멈추는 파일")
            (data / "alert_actions.csv").unlink()
            code, _ = self.command("--data", folder, "--out", folder, "--to", DAY)
            self.assertEqual((code, (data / "A2_보고서.md").exists()), (0, True))

    def test_input_problem_stops_without_a_report(self):
        with tempfile.TemporaryDirectory() as folder:
            code, said = self.command("--data", folder, "--out", folder)
            self.assertEqual((code, list(Path(folder).iterdir())), (1, []))
        self.assertIn("records.csv: 파일이 없습니다", said)


if __name__ == "__main__":
    unittest.main()
