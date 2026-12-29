"""A2 개인 기준값: 낮 최장 무동작으로 무동작 판정값을 정한다 (PRD 6.2 A2).

규칙 (PRD A2, 기능 목록 A2):
- 처음 14일은 고정 8시간이다.
- 그 뒤에는 최근 14일의 낮 최장 무동작 + 여유를 쓰고, 4~12시간으로 제한한다.
- 끊김(기록이 없거나 유실된 5분 칸)은 무동작으로 세지 않는다 (A1 설계 5절, 10절).

이 파일의 구간(`daytime_idle_runs`)은 기본 밤(22~07시)으로 자른다. 가구마다의 밤과 외출을 쓰는 보고서(a2_report.py)는
A4가 센 구간에 같은 규칙(`decide`)을 쓴다. 결과는 기기로 보내지 않는다. 사람이 보고 생활 시간의 "확인 시작"에서 고른다 (D23).
"""

from __future__ import annotations

import bisect
import datetime as dt
from collections.abc import Iterable

import pandas as pd

from records import KST, SLOT, known_slots

# 펌웨어는 야간(22~07시)에 무동작을 판정하지 않고, 야간이 시작하고 끝날 때 무동작 시간을 다시 센다
# (anbu_light.ino의 checkNight, checkIdle). 그래서 낮을 07:00~22:00으로 본다.
DAY_START = pd.Timedelta(hours=7)
DAY_END = pd.Timedelta(hours=22)

FIXED = pd.Timedelta(hours=8)  # 처음 14일과 자료가 없을 때. 펌웨어 IDLE_LIMIT_MS와 같다
WINDOW_DAYS = 14
LOWER = pd.Timedelta(hours=4)
UPPER = pd.Timedelta(hours=12)
# 여유: PRD에 값이 없다. 시범 운영 자료와 A4 분석으로 정하기 전까지 임시로 1시간을 둔다.
MARGIN = pd.Timedelta(hours=1)
CHOICES = tuple(pd.Timedelta(hours=h) for h in (4, 6, 8, 12))  # 생활 시간에서 고를 수 있는 확인 시작 (D23)

# 펌웨어가 무동작 시간을 다시 세는 기록: 움직임(감지·해제), 버튼, 동작 센서 예열 끝 (anbu_light.ino)
RESTART_EVENTS = ("pir_ready",)

Interval = tuple[pd.Timestamp, pd.Timestamp | None]  # 끝이 None이면 끝없이 이어진다


def daytime_idle_runs(df: pd.DataFrame) -> pd.DataFrame:
    """기기별 낮 무동작 구간 (device_id, date, start, end, length).

    `df`는 `records.prepare`를 거친 표다. 무동작 구간은 다음을 모두 뺀 시간을 무동작 시간을 다시 세는 시각에서 자른 것이다.
    - 낮(07:00~22:00)이 아닌 시간
    - 움직임을 알 수 없는 5분 칸 (`records.known_slots` 밖: 기록이 없거나 유실 칸)
    - 동작 센서가 켜져 있던 시간 (실제 모드 `motion` 감지부터 다음 `motion` 기록까지)
    시험 모드 기록은 쓰지 않는다.
    """
    known = known_slots(df)
    real = df[df["real"] & df["time"].notna()].sort_values("time", kind="stable")
    rows = []
    for device_id, slots in known.groupby("device_id", sort=True):
        dev = real[real["device_id"] == device_id]
        motion = dev[dev["type"] == "motion"]
        restarts = dev.loc[
            dev["type"].isin(["motion", "button"]) | ((dev["type"] == "event") & dev["name"].isin(RESTART_EVENTS)),
            "time",
        ].tolist()
        sensor_on = _sensor_on(motion["time"].tolist(), motion["value"].fillna(0).tolist())
        for day_part in _daytime(_merge_slots(slots["slot"])):
            for start, end in _split(_subtract(day_part, sensor_on), restarts):
                rows.append((device_id, start.date(), start, end))
    out = pd.DataFrame(rows, columns=["device_id", "date", "start", "end"])
    out["length"] = (out["end"] - out["start"]) if rows else pd.Series(dtype="timedelta64[ns]")
    return out


def daily_longest(df: pd.DataFrame) -> pd.DataFrame:
    """기기별·날짜별 낮 최장 무동작 (device_id, date, longest)."""
    runs = daytime_idle_runs(df)
    return runs.groupby(["device_id", "date"], as_index=False).agg(longest=("length", "max"))


def limited(longest: pd.Timedelta, margin: pd.Timedelta = MARGIN) -> pd.Timedelta:
    """가장 긴 무동작 + 여유를 4~12시간으로 제한한 값."""
    return min(max(longest + margin, LOWER), UPPER)


def choice(value: pd.Timedelta) -> pd.Timedelta:
    """생활 시간에서 고를 수 있는 값 가운데 `value`보다 크거나 같은 가장 가까운 값. `value`는 12시간을 넘지 않는다."""
    return next(c for c in CHOICES if c >= value)


def in_window(dates: pd.Series, today: dt.date) -> pd.Series:
    """`today` 앞의 14일인지. 진행 중인 `today`는 넣지 않는다."""
    return (dates >= today - dt.timedelta(days=WINDOW_DAYS)) & (dates < today)


def decide(
    runs: pd.DataFrame, first_day: dt.date | None, today: dt.date | None, margin: pd.Timedelta = MARGIN
) -> tuple[pd.Timedelta, str, pd.Timedelta, int]:
    """한 집의 낮 무동작 구간(`date`, `length`)에 A2 규칙을 쓴다: (값, 까닭, 가장 긴 구간, 구간이 있는 날 수).

    구간을 어떻게 냈는지는 보지 않는다. 까닭의 뜻은 `personal_thresholds`에 있다.
    """
    if first_day is None:
        return FIXED, "no_data", pd.NaT, 0
    if today < first_day + dt.timedelta(days=WINDOW_DAYS):
        return FIXED, "first_14_days", pd.NaT, 0
    mine = runs[in_window(runs["date"], today)]
    if mine.empty:
        return FIXED, "no_data", pd.NaT, 0
    longest = mine["length"].max()
    return limited(longest, margin), "personal", longest, mine["date"].nunique()


def personal_thresholds(df: pd.DataFrame, today: dt.date | str, *, margin: pd.Timedelta = MARGIN) -> pd.DataFrame:
    """기기별 무동작 판정값 (device_id, threshold, reason, longest, days_with_data, first_day).

    - `today`(Asia/Seoul 날짜)에 쓸 값을 낸다. 최근 14일은 `today` 앞의 14일이고, 진행 중인 `today`는 넣지 않는다.
    - `first_day`는 그 기기의 첫 실제 모드 기록 날짜다. `today`가 `first_day` + 14일보다 이르면 고정 8시간이다 (`first_14_days`).
    - 최근 14일에 낮 무동작 구간이 하나도 없으면 고정 8시간이다 (`no_data`). 실제 모드 기록이 없는 기기도 같다.
    - 그 밖에는 최근 14일의 낮 최장 무동작(`longest`) + `margin`을 4~12시간으로 제한한다 (`personal`).
    - `days_with_data`는 최근 14일 가운데 낮 무동작 구간이 있는 날 수다. 날이 적으면 값이 낮게 나올 수 있으므로 함께 본다.
    """
    today = pd.Timestamp(today).date()
    runs = daytime_idle_runs(df)
    first_days = df[df["real"] & df["time"].notna()].groupby("device_id")["time"].min().dt.date

    rows = []
    for device_id in sorted(df["device_id"].dropna().unique()):
        first_day = first_days.get(device_id)
        rows.append((device_id, *decide(runs[runs["device_id"] == device_id], first_day, today, margin), first_day))
    return pd.DataFrame(rows, columns=["device_id", "threshold", "reason", "longest", "days_with_data", "first_day"])


def _merge_slots(slots: Iterable[pd.Timestamp]) -> list[Interval]:
    """5분 칸 시작 시각들을 이어진 구간 [시작, 끝)으로 묶는다."""
    merged: list[list[pd.Timestamp]] = []
    for slot in sorted(set(slots)):
        if merged and merged[-1][1] == slot:
            merged[-1][1] = slot + SLOT
        else:
            merged.append([slot, slot + SLOT])
    return [(start, end) for start, end in merged]


def _daytime(intervals: list[Interval]) -> list[list[Interval]]:
    """구간을 날마다 낮(07:00~22:00)으로 자른다. 같은 날의 조각끼리 묶어 낸다."""
    by_day: dict[dt.date, list[Interval]] = {}
    for start, end in intervals:
        day = start.normalize()
        while day < end:
            lo = max(start, day + DAY_START)
            hi = min(end, day + DAY_END)
            if lo < hi:
                by_day.setdefault(day.date(), []).append((lo, hi))
            day = (day + pd.Timedelta(days=1)).normalize()
    return [by_day[d] for d in sorted(by_day)]


def _sensor_on(times: list[pd.Timestamp], values: list[float]) -> list[Interval]:
    """동작 센서가 켜져 있던 구간: 감지(`value` 1)부터 다음 `motion` 기록까지. 다음 기록이 없으면 끝없이 이어진다."""
    out: list[Interval] = []
    for i, (time, value) in enumerate(zip(times, values)):
        if value == 1:
            out.append((time, times[i + 1] if i + 1 < len(times) else None))
    return out


def _subtract(intervals: list[Interval], cuts: list[Interval]) -> list[Interval]:
    """구간들에서 잘라 낼 구간들을 뺀다."""
    out = list(intervals)
    for cut_start, cut_end in cuts:
        next_out = []
        for start, end in out:
            if (cut_end is not None and cut_end <= start) or cut_start >= end:
                next_out.append((start, end))
                continue
            if start < cut_start:
                next_out.append((start, cut_start))
            if cut_end is not None and cut_end < end:
                next_out.append((cut_end, end))
        out = next_out
    return out


def _split(intervals: list[Interval], points: list[pd.Timestamp]) -> list[Interval]:
    """구간 안쪽에 있는 시각에서 구간을 나눈다. `points`는 시각 순서다."""
    out = []
    for start, end in intervals:
        lo = bisect.bisect_right(points, start)
        hi = bisect.bisect_left(points, end)
        edges = [start, *points[lo:hi], end]
        out.extend((a, b) for a, b in zip(edges, edges[1:]) if a < b)
    return out
