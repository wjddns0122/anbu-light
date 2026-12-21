"""records.py 시험: 전처리(share_ai README 6장)와 5분 칸·유실 칸(A1 설계 5절). 입력은 지어낸 값이다."""

import unittest

import pandas as pd

from records import alive_slots, known_slots, lost_intervals, lost_slots, prepare
from synthetic_records import Boot, at, frame


def slots(df: pd.DataFrame) -> list[str]:
    return [t.strftime("%H:%M") for t in sorted(df["slot"])]


class PrepareTest(unittest.TestCase):
    def test_duplicate_records_are_kept_once(self):
        rows = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:00", "2026-12-01 10:03").rows()
        df = prepare(frame(rows, rows[:2]))
        self.assertEqual(df["seq"].tolist(), [1, 2, 3])

    def test_missing_t_ms_is_filled_from_same_boot(self):
        boot = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:00", "2026-12-01 10:05")
        df = prepare(frame(boot.rows(clockless=("2026-12-01 10:00", "2026-12-01 10:02"))))
        self.assertEqual(df["time"].tolist(), list(pd.date_range(at("2026-12-01 10:00"), periods=5, freq="1min")))

    def test_uptime_out_of_range_is_not_used(self):
        rows = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:00", "2026-12-01 10:03").rows(
            clockless=("2026-12-01 10:00", "2026-12-01 10:01")
        )
        rows[0]["uptime_ms"] = 2**32  # millis()는 uint32_t라 이 값이 나올 수 없다
        df = prepare(frame(rows))
        self.assertTrue(pd.isna(df.loc[0, "time"]))
        self.assertEqual(df["time"].notna().sum(), 2)

    def test_only_test_mode_false_is_real(self):
        rows = []
        for boot_id, test_mode in enumerate([False, True, None], start=1):
            rows += Boot("dev", boot_id, "2026-12-01 09:00", test_mode=test_mode).env_every_minute(
                "2026-12-01 10:00", "2026-12-01 10:01"
            ).rows()
        missing = Boot("dev", 4, "2026-12-01 09:00").env_every_minute("2026-12-01 10:00", "2026-12-01 10:01").rows()
        del missing[0]["test_mode"]  # 표시가 없는 묶음은 수신 함수도 시험으로 본다
        df = prepare(frame(rows, missing))
        self.assertEqual(df["real"].tolist(), [True, False, False, False])


class SlotTest(unittest.TestCase):
    def test_alive_slots_come_from_real_env_motion_and_sht31_error(self):
        real = (
            Boot("dev", 1, "2026-12-01 09:00")
            .add("2026-12-01 10:01", "env", temp_c=22.0, humidity=40.0, simulated=False)
            .add("2026-12-01 10:06", "motion", value=0)
            .add("2026-12-01 10:11", "event", name="sht31_error", value=0)
            .add("2026-12-01 10:16", "button", value=1)
            .add("2026-12-01 10:21", "event", name="night", value=0)
        )
        test = Boot("dev", 2, "2026-12-01 10:24", test_mode=True).add("2026-12-01 10:26", "motion", value=1)
        df = prepare(frame(real.rows(), test.rows()))
        self.assertEqual(slots(alive_slots(df)), ["10:00", "10:05", "10:10"])

    def test_seq_gap_marks_slots_from_previous_to_next_record(self):
        boot = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:02", "2026-12-01 10:18")
        df = prepare(frame(boot.rows(lose=("2026-12-01 10:03", "2026-12-01 10:17"))))
        self.assertEqual(slots(lost_slots(df)), ["10:00", "10:05", "10:10", "10:15"])

    def test_one_missing_record_is_a_gap(self):
        boot = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:02", "2026-12-01 10:08")
        df = prepare(frame(boot.rows(lose=("2026-12-01 10:03", "2026-12-01 10:04"))))
        self.assertEqual(lost_intervals(df)[["start", "end"]].values.tolist(), [[at("2026-12-01 10:02"), at("2026-12-01 10:04")]])

    def test_missing_only_seq_1_marks_back_to_boot(self):
        boot = Boot("dev", 1, "2026-12-01 09:58").env_every_minute("2026-12-01 10:03", "2026-12-01 10:06")
        df = prepare(frame(boot.rows(lose=("2026-12-01 10:03", "2026-12-01 10:04"))))
        self.assertEqual(lost_intervals(df)[["start", "end"]].values.tolist(), [[at("2026-12-01 09:58"), at("2026-12-01 10:04")]])
        self.assertEqual(slots(lost_slots(df)), ["09:55", "10:00"])

    def test_missing_first_records_mark_slots_back_to_boot(self):
        boot = Boot("dev", 1, "2026-12-01 10:02").env_every_minute("2026-12-01 10:02", "2026-12-01 10:13")
        df = prepare(frame(boot.rows(lose=("2026-12-01 10:02", "2026-12-01 10:12"))))
        self.assertEqual(slots(lost_slots(df)), ["10:00", "10:05", "10:10"])

    def test_previous_record_without_t_ms_gets_time_from_same_boot(self):
        boot = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:02", "2026-12-01 10:18")
        df = prepare(frame(boot.rows(lose=("2026-12-01 10:03", "2026-12-01 10:17"), clockless=("2026-12-01 10:02", "2026-12-01 10:03"))))
        intervals = lost_intervals(df)
        self.assertEqual(
            intervals[["start", "end"]].values.tolist(), [[at("2026-12-01 10:02"), at("2026-12-01 10:17")]]
        )

    def test_no_lost_slots_when_next_record_has_no_time(self):
        rows = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:02", "2026-12-01 10:18").rows(
            lose=("2026-12-01 10:03", "2026-12-01 10:17")
        )
        rows[1]["t_ms"] = None
        rows[1]["uptime_ms"] = None
        self.assertTrue(lost_slots(prepare(frame(rows))).empty)

    def test_no_lost_slots_when_start_would_be_after_end(self):
        rows = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:20", "2026-12-01 10:24").rows(
            lose=("2026-12-01 10:21", "2026-12-01 10:23")
        )
        # P(10:20)가 N(10:23)보다 늦은 10:24에 발생했다고 적힘. 둘이 같은 5분 칸이라 조건이 없으면 그 칸이 켜진다
        rows[0]["t_ms"] = int(at("2026-12-01 10:24").timestamp() * 1000)
        self.assertTrue(lost_slots(prepare(frame(rows))).empty)

    def test_no_lost_slots_across_boots(self):
        first = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:00", "2026-12-01 10:03")
        second = Boot("dev", 2, "2026-12-01 10:30").env_every_minute("2026-12-01 10:30", "2026-12-01 10:33")
        self.assertTrue(lost_slots(prepare(frame(first.rows(), second.rows()))).empty)

    def test_known_slots_are_alive_slots_without_lost_slots(self):
        boot = Boot("dev", 1, "2026-12-01 09:00").env_every_minute("2026-12-01 10:00", "2026-12-01 10:30")
        df = prepare(frame(boot.rows(lose=("2026-12-01 10:11", "2026-12-01 10:14"))))
        self.assertEqual(slots(known_slots(df)), ["10:00", "10:05", "10:15", "10:20", "10:25"])


if __name__ == "__main__":
    unittest.main()
