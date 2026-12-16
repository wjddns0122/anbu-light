"""a2_threshold.py 시험: 낮 무동작 구간과 개인 기준값 (PRD A2). 입력은 지어낸 값이다."""

import datetime as dt
import unittest
from pathlib import Path

import pandas as pd

from a2_threshold import FIXED, daily_longest, daytime_idle_runs, personal_thresholds
from records import load_jsonl, prepare
from synthetic_records import Boot, at, frame

SAMPLE = Path(__file__).resolve().parents[2] / "hardware" / "share_ai" / "sample_records.jsonl"
H = pd.Timedelta(hours=1)
S = pd.Timedelta(seconds=1)


def runs_of(df: pd.DataFrame) -> list[tuple[str, str]]:
    runs = daytime_idle_runs(prepare(df))
    return [(r.start.strftime("%m-%d %H:%M:%S"), r.end.strftime("%m-%d %H:%M:%S")) for r in runs.itertuples()]


def history(device_id: str, first_day: str, days: int, quiet: dict[str, tuple[str, str]] | None = None) -> pd.DataFrame:
    """`first_day`부터 `days`일 동안 1분마다 `env`, 낮(07:00~22:00)에는 30분마다 움직임.

    `quiet`의 날짜에는 (시작, 끝) 사이에 움직임이 없다.
    """
    boot = Boot(device_id, 1, f"{first_day} 00:00")
    for i in range(days):
        day = (pd.Timestamp(first_day) + pd.Timedelta(days=i)).strftime("%Y-%m-%d")
        boot.env_every_minute(f"{day} 00:00", f"{day} 23:59:59")
        for t in pd.date_range(at(f"{day} 07:00"), at(f"{day} 22:00"), freq="30min", inclusive="left"):
            span = (quiet or {}).get(day)
            if span and at(f"{day} {span[0]}") < t < at(f"{day} {span[1]}"):
                continue
            boot.motion(t)
    return frame(boot.rows())


class DaytimeIdleRunsTest(unittest.TestCase):
    def test_night_is_not_counted(self):
        boot = (
            Boot("dev", 1, "2026-12-01 00:00")
            .env_every_minute("2026-12-01 20:00", "2026-12-02 09:00")
            .motion("2026-12-01 21:00")
            .motion("2026-12-02 08:00")
        )
        self.assertEqual(
            runs_of(frame(boot.rows())),
            [("12-01 20:00:00", "12-01 21:00:00"), ("12-01 21:00:10", "12-01 22:00:00"), ("12-02 07:00:00", "12-02 08:00:00"), ("12-02 08:00:10", "12-02 09:00:00")],
        )

    def test_power_off_is_not_counted(self):
        before = Boot("dev", 1, "2026-12-01 06:00").env_every_minute("2026-12-01 07:00", "2026-12-01 10:00").motion("2026-12-01 07:30")
        after = Boot("dev", 2, "2026-12-01 13:00").env_every_minute("2026-12-01 13:00", "2026-12-01 16:00").motion("2026-12-01 15:00")
        self.assertEqual(
            runs_of(frame(before.rows(), after.rows())),
            [("12-01 07:00:00", "12-01 07:30:00"), ("12-01 07:30:10", "12-01 10:00:00"), ("12-01 13:00:00", "12-01 15:00:00"), ("12-01 15:00:10", "12-01 16:00:00")],
        )

    def test_lost_records_are_not_counted(self):
        boot = Boot("dev", 1, "2026-12-01 06:00").env_every_minute("2026-12-01 09:00", "2026-12-01 18:00").motion("2026-12-01 09:00")
        rows = boot.rows(lose=("2026-12-01 12:00", "2026-12-01 14:00"))  # 11:59 기록과 14:00 기록 사이가 빠짐
        self.assertEqual(
            runs_of(frame(rows)),
            [("12-01 09:00:10", "12-01 11:55:00"), ("12-01 14:05:00", "12-01 18:00:00")],
        )

    def test_test_mode_records_are_not_used(self):
        real = Boot("dev", 1, "2026-12-01 06:00").env_every_minute("2026-12-01 09:00", "2026-12-01 12:00")
        test = Boot("dev-test", 1, "2026-12-01 06:00", test_mode=True).env_every_minute("2026-12-01 09:00", "2026-12-01 12:00")
        df = frame(real.rows(), test.rows())
        df.loc[(df["device_id"] == "dev") & df["seq"].between(61, 65), "test_mode"] = True  # 10:00~10:04 기록만 시험 모드
        runs = daytime_idle_runs(prepare(df))
        self.assertEqual(runs["device_id"].unique().tolist(), ["dev"])
        self.assertEqual(runs["length"].tolist(), [pd.Timedelta(minutes=60), pd.Timedelta(minutes=115)])

    def test_test_mode_motion_does_not_break_idle(self):
        real = Boot("dev", 1, "2026-12-01 06:00").env_every_minute("2026-12-01 09:00", "2026-12-01 12:00")
        rows = real.rows()
        test_motion = Boot("dev", 2, "2026-12-01 06:00", test_mode=True).motion("2026-12-01 10:30").rows()
        self.assertEqual(runs_of(frame(rows, test_motion)), [("12-01 09:00:00", "12-01 12:00:00")])

    def test_sensor_on_time_is_not_idle(self):
        boot = (
            Boot("dev", 1, "2026-12-01 06:00")
            .env_every_minute("2026-12-01 08:00", "2026-12-01 18:00")
            .add("2026-12-01 09:00", "motion", value=1)
            .add("2026-12-01 15:00", "motion", value=0)
        )
        self.assertEqual(
            runs_of(frame(boot.rows())),
            [("12-01 08:00:00", "12-01 09:00:00"), ("12-01 15:00:00", "12-01 18:00:00")],
        )

    def test_sensor_left_on_until_end_is_not_idle(self):
        boot = Boot("dev", 1, "2026-12-01 06:00").env_every_minute("2026-12-01 08:00", "2026-12-01 12:00").add("2026-12-01 09:00", "motion", value=1)
        self.assertEqual(runs_of(frame(boot.rows())), [("12-01 08:00:00", "12-01 09:00:00")])

    def test_button_and_pir_ready_restart_the_count(self):
        boot = (
            Boot("dev", 1, "2026-12-01 06:00")
            .env_every_minute("2026-12-01 08:00", "2026-12-01 12:00")
            .add("2026-12-01 09:00", "button", value=1)
            .add("2026-12-01 10:00", "event", name="pir_ready", value=0)
            .add("2026-12-01 11:00", "event", name="night", value=0)
        )
        self.assertEqual(
            runs_of(frame(boot.rows())),
            [("12-01 08:00:00", "12-01 09:00:00"), ("12-01 09:00:00", "12-01 10:00:00"), ("12-01 10:00:00", "12-01 12:00:00")],
        )

    def test_daily_longest(self):
        df = prepare(history("dev", "2026-12-01", 2, quiet={"2026-12-02": ("10:00", "15:00")}))
        longest = daily_longest(df)
        self.assertEqual(longest["date"].tolist(), [dt.date(2026, 12, 1), dt.date(2026, 12, 2)])
        self.assertEqual(longest["longest"].tolist(), [30 * pd.Timedelta(minutes=1) - 10 * S, 5 * H - 10 * S])


class PersonalThresholdTest(unittest.TestCase):
    def threshold(self, df: pd.DataFrame, today: str, **kwargs) -> dict:
        result = personal_thresholds(prepare(df), today, **kwargs)
        self.assertEqual(len(result), 1)
        return result.iloc[0].to_dict()

    def test_first_14_days_use_fixed_8_hours(self):
        df = history("dev", "2026-12-30", 13, quiet={"2027-01-05": ("10:00", "15:00")})
        got = self.threshold(df, "2027-01-12")
        self.assertEqual((got["threshold"], got["reason"]), (FIXED, "first_14_days"))

    def test_after_14_days_use_longest_plus_margin(self):
        df = history("dev", "2026-12-30", 14, quiet={"2027-01-05": ("10:00", "15:00")})
        got = self.threshold(df, "2027-01-13")
        self.assertEqual(got["reason"], "personal")
        self.assertEqual(got["longest"], 5 * H - 10 * S)
        self.assertEqual(got["threshold"], 6 * H - 10 * S)
        self.assertEqual(got["days_with_data"], 14)

    def test_margin_can_be_changed(self):
        df = history("dev", "2026-12-30", 14, quiet={"2027-01-05": ("10:00", "15:00")})
        self.assertEqual(self.threshold(df, "2027-01-13", margin=2 * H)["threshold"], 7 * H - 10 * S)

    def test_only_the_14_days_before_today_count(self):
        quiet = {"2026-12-30": ("08:00", "16:00"), "2027-01-14": ("08:00", "16:00"), "2027-01-10": ("10:00", "14:00")}
        df = history("dev", "2026-12-30", 16, quiet=quiet)
        got = self.threshold(df, "2027-01-14")  # 12.31~1.13. 12.30(지난 날)과 1.14(오늘)는 넣지 않는다
        self.assertEqual(got["longest"], 4 * H - 10 * S)
        self.assertEqual(got["threshold"], 5 * H - 10 * S)

    def test_threshold_is_at_least_4_hours(self):
        got = self.threshold(history("dev", "2026-12-30", 14), "2027-01-13")
        self.assertEqual(got["longest"], 30 * pd.Timedelta(minutes=1) - 10 * S)
        self.assertEqual(got["threshold"], 4 * H)

    def test_threshold_is_at_most_12_hours(self):
        df = history("dev", "2026-12-30", 14, quiet={"2027-01-05": ("07:00", "21:30")})
        got = self.threshold(df, "2027-01-13")
        self.assertEqual(got["longest"], 14 * H + 30 * pd.Timedelta(minutes=1) - 10 * S)
        self.assertEqual(got["threshold"], 12 * H)

    def test_first_day_counts_real_mode_records_only(self):
        tried = Boot("dev", 9, "2026-12-20 09:00", test_mode=True).env_every_minute("2026-12-20 09:00", "2026-12-20 10:00")
        df = pd.concat([frame(tried.rows()), history("dev", "2026-12-30", 14)], ignore_index=True)
        got = self.threshold(df, "2027-01-12")
        self.assertEqual((got["reason"], got["first_day"]), ("first_14_days", dt.date(2026, 12, 30)))

    def test_no_daytime_data_in_window_uses_fixed_8_hours(self):
        df = history("dev", "2026-12-15", 3)
        got = self.threshold(df, "2027-01-13")
        self.assertEqual((got["threshold"], got["reason"], got["first_day"]), (FIXED, "no_data", dt.date(2026, 12, 15)))

    def test_devices_are_separate(self):
        df = pd.concat(
            [history("dev-a", "2026-12-30", 14, quiet={"2027-01-05": ("10:00", "15:00")}), history("dev-b", "2027-01-05", 8)],
            ignore_index=True,
        )
        result = personal_thresholds(prepare(df), "2027-01-13").set_index("device_id")
        self.assertEqual(result.loc["dev-a", "threshold"], 6 * H - 10 * S)
        self.assertEqual(result.loc["dev-b", "reason"], "first_14_days")

    def test_sample_records_are_test_mode_only(self):
        result = personal_thresholds(prepare(load_jsonl([SAMPLE])), dt.date(2026, 12, 17))
        self.assertEqual(result[["device_id", "threshold", "reason"]].values.tolist(), [["sample-000", FIXED, "no_data"]])


if __name__ == "__main__":
    unittest.main()
