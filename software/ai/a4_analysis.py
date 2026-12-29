"""A4 계산: 오탐, 미탐 의심, 무동작 기준 견주기 (PRD A4). 정의와 까닭은 docs/A4_시범운영_분석.md 4절에 있다.

무동작은 펌웨어(anbu_light.ino)와 같은 방식으로 센다. 움직임이 끝난 때부터 세고, 버튼·예열 끝·밤의 시작과 끝·
외출의 끝·알림 해제에서 다시 센다. 기록이 끊긴 5분 칸은 무동작으로 세지 않는다 (records.known_slots).
"""

from __future__ import annotations

import datetime as dt
from collections import Counter
from dataclasses import dataclass, field

import pandas as pd

from a4_load import ALERT_KINDS, InputError, Tables
from records import KST, SLOT, known_slots, prepare

Interval = tuple[pd.Timestamp, pd.Timestamp]

# 시범 운영 기간 (PRD 9장 D6, 대시보드 stats-view.ts의 PILOT과 같다. 한국 시간, 양 끝 날 포함)
PILOT = (dt.date(2026, 12, 30), dt.date(2027, 1, 11))
LIMITS_H = (4, 6, 8, 10, 12)
GRACE = pd.Timedelta(minutes=2)  # 설정이 기기에 닿는 시간(약 10초)과 1분 예약 작업의 늦음을 봐준다
OFFLINE_AFTER = pd.Timedelta(hours=1)  # B5 보호자 알림
TEMP_HOLD = pd.Timedelta(minutes=30)
STUCK = pd.Timedelta(hours=1)
LONG_AGO = pd.Timestamp("2000-01-01", tz=KST)

ALERT_EVENTS = ("emergency", "check_no_response", "temp_high", "temp_low")
# 상태를 바꾸는 사건 → 그 뒤의 기기 상태 (B3 마이그레이션의 상태 기록과 같은 목록)
STATE_AFTER = {
    "check_started": "checking", "check_no_response": "no_response", "emergency": "emergency",
    "check_ok": "normal", "check_ok_late": "normal", "button": "normal", "alert_closed": "normal",
}
RESTART_EVENTS = ("pir_ready", "night", "away", "check_ok", "check_ok_late", "button", "alert_closed")

DANGER = ("hospital", "ems")
HARMLESS = ("normal", "outing", "device_issue", "false_alarm")


@dataclass
class Check:
    """확인 질문 한 번 (check_started부터 끝까지)."""

    start: pd.Timestamp
    outcome: str = "unknown"  # ok, no_response, unknown(재부팅·비상·유실로 끝을 모름)
    moved: bool = False  # 질문이 시작되고 끝나기 전에 움직임 감지가 있었는지
    late_ok: bool = False
    alert_key: tuple | None = None


@dataclass
class Unit:
    """한 기기가 한 가구에 배정돼 있던 관찰 구간."""

    household: str
    device_id: str
    start: pd.Timestamp
    end: pd.Timestamp
    known: list[Interval] = field(default_factory=list)
    away: list[Interval] = field(default_factory=list)
    runs: list[Interval] = field(default_factory=list)  # 펌웨어가 센 무동작
    runs_bridged: list[Interval] = field(default_factory=list)  # 끊긴 시간도 무동작이었다고 치면
    what_if: list[Interval] = field(default_factory=list)  # 질문에 답한 버튼이 없었다면
    what_if_bridged: list[Interval] = field(default_factory=list)
    checks: list[Check] = field(default_factory=list)
    states: list[tuple[pd.Timestamp, str]] = field(default_factory=list)
    boots: int = 0
    stuck: int = 0


@dataclass
class Suspect:
    household: str
    what: str
    start: pd.Timestamp
    end: pd.Timestamp


@dataclass
class LimitRow:
    hours: int
    runs: dict[str, int]  # 가구별 질문이 나갔을 무동작 구간 수
    most: int  # 물을 때마다 버튼만 누르고 계속 움직이지 않았을 때의 질문 횟수
    unknown: int  # 기록이 끊겨 모름
    after_question: int  # 실제 질문이 나간 뒤 기준에 못 미치고 끝나 모름
    busy: int  # runs 가운데 앞 알림이 닫히지 않아 기기가 묻지 않을 때인 것
    # 실제 무응답 알림 가운데 이 기준에서도 질문이 나갔을 것과 알 수 없는 것
    harmless: int = 0
    harmless_unknown: int = 0
    danger: int = 0
    danger_unknown: int = 0


@dataclass
class Result:
    first_day: dt.date
    last_day: dt.date
    data_end: pd.Timestamp
    households: list[str]
    units: list[Unit]
    silent: list[str]  # 배정됐지만 실제 모드 기록이 없는 가구
    household_days: dict[str, float]
    known_hours: dict[str, float]
    settings: pd.DataFrame
    test_alerts: int
    alerts: pd.DataFrame  # 기간 안의 실제 알림. household(가구 1…), closer, moment 열이 붙는다
    suspects: list[Suspect]
    counts: Counter  # 미탐 표의 분모와 나머지
    limits: list[LimitRow]
    outcomes: Counter  # 무응답 알림의 결말(harmless, danger)과 견주기에 못 넣은 수(…_unplaced)
    devices: int  # 실제 모드 기록이 있는 기기 수
    lost_sources: int  # 알림을 만든 기록이 records에 없는 알림
    shared_gaps: int  # 모든 기기가 함께 1시간 넘게 빈 때


# ---- 구간 계산 ----


def gaps(busy: list[Interval], start: pd.Timestamp, end: pd.Timestamp) -> list[Interval]:
    """[start, end)에서 `busy` 구간들을 뺀 나머지. 길이 0인 구간은 그 시각에서 나누기만 한다."""
    out, cur = [], start
    for lo, hi in sorted(busy):
        if lo >= end:
            break
        if lo > cur:
            out.append((cur, lo))
        cur = max(cur, hi)
    if cur < end:
        out.append((cur, end))
    return out


def total(intervals: list[Interval]) -> pd.Timedelta:
    return sum((e - s for s, e in intervals), pd.Timedelta(0))


def clip(intervals: list[Interval], start: pd.Timestamp, end: pd.Timestamp) -> list[Interval]:
    return [(max(s, start), min(e, end)) for s, e in intervals if max(s, start) < min(e, end)]


def settings_periods(settings: pd.DataFrame) -> list[tuple[pd.Timestamp, pd.Timestamp, pd.Series]]:
    """한 가구의 설정이 적용된 구간들. 첫 줄(`valid_from`이 빈 줄)은 바뀌기 전 값이다."""
    rows = settings.assign(valid_from=settings["valid_from"].fillna(LONG_AGO)).sort_values("valid_from", kind="stable")
    starts = rows["valid_from"].tolist()
    ends = [*starts[1:], pd.Timestamp("2100-01-01", tz=KST)]
    return [(s, e, row) for s, e, (_, row) in zip(starts, ends, rows.iterrows()) if s < e]


def night_and_away(periods, start: pd.Timestamp, end: pd.Timestamp) -> tuple[list[Interval], list[Interval]]:
    nights, away = [], []
    for lo, hi, row in periods:
        if pd.notna(row["away_until"]):
            away += clip([(lo, min(hi, max(lo, row["away_until"])))], start, end)
        lo, hi = max(lo, start), min(hi, end)
        if lo >= hi:
            continue
        for day in pd.date_range(lo.normalize() - pd.Timedelta(days=1), hi.normalize(), freq="D"):
            night_end = row["night_to"] + (pd.Timedelta(days=1) if row["night_to"] <= row["night_from"] else pd.Timedelta(0))
            nights += clip([(day + row["night_from"], day + night_end)], lo, hi)
    return nights, away


def sensor_on(dev: pd.DataFrame, end: pd.Timestamp) -> list[Interval]:
    """동작 센서가 켜져 있던 구간: 감지부터 같은 부팅의 다음 `motion`까지.

    그 사이에 번호가 비면 다음 `motion`이 해제(0)일 때만 거기까지로 보고, 아니면 빈 곳에서 끝낸다. 부팅이 바뀌어도 끝낸다.
    """
    out = []
    for _, boot in dev.groupby("boot_id", sort=False):
        seqs, times = boot["seq"].tolist(), boot["time"].tolist()
        types, values = boot["type"].tolist(), boot["value"].fillna(0).tolist()
        on = lost = None
        for i, time in enumerate(times):
            if on is not None and lost is None and seqs[i] != seqs[i - 1] + 1:
                lost = time
            if types[i] == "motion":
                if on is not None:
                    out.append((on, max(on, time if values[i] == 0 or lost is None else lost)))
                on, lost = (time if values[i] == 1 else None), None
        if on is not None:
            out.append((on, max(on, min(times[-1] if lost is None else lost, end))))
    return out


# ---- 기기 한 대 ----


def observe(dev: pd.DataFrame, known: list[Interval], periods, unit: Unit) -> Unit:
    """`dev`: 그 기기의 실제 모드이고 시각이 있는 기록 (시각 순).

    관찰 구간 앞의 기록도 받는다. 기간이 시작할 때의 기기 상태(확인 중, 알림 중)를 알기 위해서고, 결과는 구간 안의 것만 낸다.
    """
    start, end = unit.start, unit.end
    unit.known = clip(known, start, end)
    nights, unit.away = night_and_away(periods, start, end)
    on = sensor_on(dev, end)
    unit.stuck = sum(e - s > STUCK for s, e in on if e > start)
    unit.boots = dev.loc[dev["time"] >= start, "boot_id"].nunique()

    restarts: list[pd.Timestamp] = []
    responses: list[pd.Timestamp] = []  # 확인 질문 때문에 생긴 다시 세기
    emergencies: list[Interval] = []  # 비상 중에는 확인 질문을 하지 않는다
    for boot_id, boot in dev.groupby("boot_id", sort=False):
        state, since, check = "normal", boot["time"].iloc[0], None
        unit.states.append((since, state))
        presses: list[pd.Timestamp] = []  # 확인 중·무응답 중의 버튼 눌림과 뗌. 뒤따르는 사건을 봐야 답인지 안다
        for seq, type_, name, value, time in zip(boot["seq"], boot["type"], boot["name"], boot["value"], boot["time"]):
            if type_ == "motion" and state == "checking" and value == 1:
                check.moved = True
            elif type_ == "button":
                (presses if state in ("checking", "no_response") else restarts).append(time)
            elif type_ == "event" and name == "check_no_response":
                if check and state == "checking":
                    check.outcome, check.alert_key = "no_response", (unit.device_id, boot_id, seq)
                state = "no_response"
                unit.states.append((time, state))
            elif type_ == "event" and name in STATE_AFTER:
                answered = state in ("checking", "no_response") and name in ("check_ok", "check_ok_late", "alert_closed")
                (responses if answered else restarts).extend(presses)
                presses = []
                if name in RESTART_EVENTS:
                    (responses if answered else restarts).append(time)
                if name == "check_started":
                    check = Check(time)
                    unit.checks.append(check)
                elif name == "check_ok" and state == "checking":
                    check.outcome = "ok"
                elif name == "check_ok_late" and state == "no_response" and check:
                    check.late_ok = True
                if state == "emergency" and name != "emergency":
                    emergencies.append((since, time))
                if name != "emergency" or state != "emergency":
                    since = time
                state = STATE_AFTER[name]
                unit.states.append((time, state))
            elif type_ == "event" and name in RESTART_EVENTS:
                restarts.append(time)
        restarts.extend(presses)
        if state == "emergency":
            emergencies.append((since, boot["time"].iloc[-1]))
    unit.states.sort(key=lambda item: item[0])
    unit.checks = [c for c in unit.checks if c.start >= start]

    unknown = gaps(unit.known, start, end)
    base = [*on, *nights, *unit.away, *((t, t) for t in restarts)]
    answers = [(t, t) for t in responses]
    unit.what_if = gaps([*base, *emergencies, *unknown], start, end)
    unit.what_if_bridged = gaps([*base, *emergencies], start, end)
    unit.runs = gaps([*base, *answers, *unknown], start, end)
    unit.runs_bridged = gaps([*base, *answers], start, end)
    return unit


def fire_time(run: Interval, periods) -> pd.Timestamp | None:
    """그 무동작 구간에서 확인 질문이 나갔어야 할 시각. 구간이 끝나기 2분 전까지 차지 않으면 None."""
    for lo, hi, row in periods:
        at = max(lo, run[0] + pd.Timedelta(minutes=int(row["idle_limit_min"])))
        if at < hi and at + GRACE <= run[1]:
            return at
    return None


def _inside(inner: Interval, outer: Interval) -> bool:
    return outer[0] <= inner[0] and inner[1] <= outer[1]


def state_at(unit: Unit, at: pd.Timestamp) -> str:
    return next((s for t, s in reversed(unit.states) if t <= at), "normal")


def idle_misses(unit: Unit, periods, suspects: list[Suspect], counts: Counter) -> None:
    """기준을 넘긴 무동작인데 확인 질문 기록이 없는 구간."""
    for bridged in unit.runs_bridged:
        # 끊김 바로 뒤의 구간은 끊긴 사이에 이미 질문했을 수 있으므로, 끊김을 이은 구간 전체에서 질문을 찾는다.
        if any(bridged[0] <= c.start <= bridged[1] for c in unit.checks):
            counts["idle_asked"] += 1
            continue
        if fire_time(bridged, periods) is None:
            continue
        full = [r for r in unit.runs if _inside(r, bridged) and fire_time(r, periods) is not None]
        if not full:
            counts["idle_unknown"] += 1
        else:
            at = fire_time(full[0], periods)
            if state_at(unit, at) != "normal":
                counts["idle_busy"] += 1
            else:
                suspects.append(Suspect(unit.household, "무동작인데 확인 질문 없음", *full[0]))


def temperature_misses(dev: pd.DataFrame, unit: Unit, suspects: list[Suspect], counts: Counter) -> None:
    """33℃ 이상·15℃ 이하가 30분 이어졌는데 temp_high·temp_low 기록이 없는 구간. 상태는 실제 사건 기록을 따른다."""
    is_env = (dev["type"] == "env") & dev["temp_c"].notna() & (dev["simulated"] != True)  # noqa: E712
    rows = dev[is_env | dev["name"].isin(["temp_high", "temp_low", "temp_normal"])]
    for _, boot in rows.groupby("boot_id", sort=False):
        state, since, target, last = "ok", None, "ok", None
        for type_, name, temp, time in zip(boot["type"], boot["name"], boot["temp_c"], boot["time"]):
            if type_ == "event":
                state = {"temp_high": "hot", "temp_low": "cold"}.get(name, "ok")
                counts["temp_events"] += state != "ok" and time >= unit.start
                since = None
                continue
            now = "hot" if temp >= 33 else "cold" if temp <= 15 else "ok"
            if now == "ok" or now == state:
                since = None
            elif since is None or now != target or time - last > SLOT:
                since, target = time, now
            elif time - since >= TEMP_HOLD + GRACE:
                if time >= unit.start:
                    suspects.append(Suspect(unit.household, "온도가 30분 넘게 벗어났는데 온도 사건 없음", since, time))
                state, since = now, None
            last = time


def event_misses(dev: pd.DataFrame, unit: Unit, t: Tables, suspects: list[Suspect], counts: Counter) -> None:
    """알림이 필요한 사건 기록인데 서버 알림이 없는 것 (B3)."""
    made = t.alerts[(t.alerts["device_id"] == unit.device_id) & t.alerts["seq"].notna()]
    keys = set(zip(made["boot_id"], made["seq"]))
    repeated = set(t.actions.loc[t.actions["type"] == "emergency_repeated", "alert_id"])
    emergencies = made[made["kind"] == "emergency"].sort_values("seq")
    released = dev[(dev["type"] == "event") & (dev["name"] == "alert_closed")]

    def merged(row) -> bool:
        """B3와 같이, 같은 부팅의 바로 앞 비상 알림이 아직 이어지고 있을 때만 합쳐진 것이다."""
        before = emergencies[(emergencies["boot_id"] == row.boot_id) & (emergencies["seq"] < row.seq)]
        if before.empty:
            return False
        last = before.iloc[-1]
        between = (released["boot_id"] == row.boot_id) & released["seq"].between(last["seq"], row.seq)
        still_open = pd.isna(last["closed_at"]) or row.received_at < last["closed_at"]
        return last["id"] in repeated and still_open and not between.any()

    for row in dev[(dev["type"] == "event") & dev["name"].isin(ALERT_EVENTS) & (dev["time"] >= unit.start)].itertuples():
        counts["events"] += 1
        if (row.boot_id, row.seq) in keys:
            continue
        if row.name == "emergency" and merged(row):
            counts["events_merged"] += 1
            continue
        suspects.append(Suspect(unit.household, "알림이 필요한 사건인데 알림 없음", row.time, row.time))


def offline_misses(
    received: list[pd.Timestamp], unit: Unit, periods, t: Tables, suspects: list[Suspect], counts: Counter
) -> None:
    """1시간 넘게 받은 기록이 없는데 끊김 알림이 없는 구간 (B5). 받은 시각으로 본다.

    외출 중에는 알림이 없고, 외출이 끝나면 그때부터 다시 1시간을 센다 (B14). 외출 앞에 이미 1시간이 찼으면 알림이 있어야 한다.
    알림이 나갔어야 할 때가 관찰 구간 앞이면 세지 않는다.
    """
    offline = t.alerts[(t.alerts["kind"] == "offline") & (t.alerts["device_id"] == unit.device_id)]
    wait = OFFLINE_AFTER + GRACE
    for lo, hi in zip(received, [*received[1:], unit.end]):
        if hi - lo <= wait or hi <= unit.start:
            continue
        due = [s + wait for s, e in gaps(night_and_away(periods, lo, hi)[1], lo, hi) if e - s > wait]
        if due and due[0] < unit.start:
            continue
        counts["offline"] += 1
        if not due:
            counts["offline_away"] += 1
        elif not ((offline["occurred_at"] - lo).abs() < pd.Timedelta(seconds=1)).any():
            suspects.append(Suspect(unit.household, "1시간 넘게 끊겼는데 끊김 알림 없음", lo, hi))


# ---- 알림 ----


def closer_of(alert, actions: pd.DataFrame) -> str:
    """닫은 쪽: person, auto(서버), operator(운영자 SQL), none(종료 기록 없음), 닫히지 않았으면 open.

    서버는 temp_normal을 받은 온도 알림(사유 normal)과 다시 연결된 보호자 단계 끊김 알림(사유 device_issue)만 닫는다
    (B3, B5). 사람의 종료 기록이 하나라도 있으면 사람이 닫은 것이다.
    """
    if alert.state != "closed":
        return "open"
    actors = set(actions.loc[actions["type"] == "closed", "actor"])
    if "member" in actors:
        return "person"
    if not actors:
        return "none"
    types = set(actions["type"])
    temp = alert.kind in ("temp_high", "temp_low") and alert.close_reason == "normal" and "temp_normal" in types
    offline = (
        alert.kind == "offline" and alert.stage == "guardian" and alert.close_reason == "device_issue" and "reconnected" in types
    )
    return "auto" if temp or offline else "operator"


def label_alerts(t: Tables, start: pd.Timestamp, end: pd.Timestamp, labels: dict[str, str]) -> tuple[pd.DataFrame, int]:
    """기간 안의 실제 알림과, 뺀 시험 알림 수. 알림 시각은 발생 시각, 없으면 받은 시각이다 (I3 5절)."""
    a = t.alerts.assign(moment=t.alerts["occurred_at"].fillna(t.alerts["created_at"]))
    a = a[(a["moment"] >= start) & (a["moment"] < end)]
    real = a[~a["test_mode"].astype(bool)].copy()
    by_alert = dict(list(t.actions.groupby("alert_id")))
    none = t.actions.iloc[:0]
    real["closer"] = [closer_of(row, by_alert.get(row.id, none)) for row in real.itertuples()]
    real["household"] = real["household_id"].map(labels)
    return real.reset_index(drop=True), len(a) - len(real)


# ---- 무동작 기준 견주기 ----


def compare_limits(units: list[Unit], alerts: pd.DataFrame, households: list[str]) -> tuple[list[LimitRow], Counter]:
    """기준마다 질문이 나갔을 무동작 구간과, 실제 무응답 알림에 질문이 나갔을지.

    실제 질문이 나간 뒤 기준에 못 미치고 끝난 구간은 "안 나갔을 것"이 아니라 모르는 것이다. 질문을 듣고 버튼으로 가거나,
    누가 찾아와 움직여서 끝났을 수 있다.
    """
    # 닫은 쪽과 상관없이 사유가 있는 무응답 알림을 모두 본다. 결말 → 질문이 있던 (기기 구간, 무동작 구간)들
    placed: dict[str, list[Interval]] = {"harmless": [], "danger": []}
    totals: Counter = Counter()
    asked = {c.alert_key: (u, c) for u in units for c in u.checks if c.alert_key}
    for r in alerts[(alerts["kind"] == "no_response") & alerts["close_reason"].notna()].itertuples():
        outcome = "danger" if r.close_reason in DANGER else "harmless"
        totals[outcome] += 1
        unit, check = asked.get((r.device_id, r.boot_id, r.seq), (None, None))
        run = next((x for x in unit.what_if if x[0] <= check.start <= x[1]), None) if check else None
        # 고를 수 있는 가장 짧은 기준은 4시간이다. 그보다 짧게 남은 구간은 끊김으로 앞이 잘린 것이다.
        if run and check.start - run[0] >= pd.Timedelta(hours=LIMITS_H[0]) - GRACE:
            placed[outcome].append(run)
        else:
            totals[f"{outcome}_unplaced"] += 1

    out = []
    for hours in LIMITS_H:
        limit = pd.Timedelta(hours=hours)
        row = LimitRow(hours, dict.fromkeys(households, 0), 0, 0, 0, 0)
        for u in units:
            long = [r for r in u.what_if if r[1] - r[0] >= limit]
            row.runs[u.household] += len(long)
            row.most += sum((e - s) // limit for s, e in long)
            row.busy += sum(state_at(u, s + limit) == "no_response" and not any(s <= c.start <= e for c in u.checks) for s, e in long)
            starts = [c.start for c in u.checks]
            for s, e in u.what_if_bridged:
                over, question = e - s >= limit, any(s <= t <= e for t in starts)
                if (over or question) and not any(_inside(r, (s, e)) for r in long):
                    row.unknown += over
                    row.after_question += not over
        for outcome, runs in placed.items():
            sure = sum(e - s >= limit for s, e in runs)
            setattr(row, outcome, sure)
            setattr(row, f"{outcome}_unknown", len(runs) - sure)
        out.append(row)
    return out, totals


def missing_records(t: Tables, units: list[Unit], start: pd.Timestamp, end: pd.Timestamp) -> tuple[int, int]:
    """나눠 받은 기록 파일이 빠졌는지 볼 단서: 원본 기록이 없는 알림 수, 모든 기기가 함께 1시간 넘게 빈 때의 수."""
    made = t.alerts[t.alerts["seq"].notna()]
    have = set(zip(t.records["device_id"], t.records["boot_id"], t.records["seq"]))
    lost = sum(key not in have for key in zip(made["device_id"], made["boot_id"], made["seq"]))
    received = t.records.loc[t.records["device_id"].isin({u.device_id for u in units}), "received_at"]
    times = received[(received >= start) & (received <= end)].sort_values()
    return lost, int((times.diff() > OFFLINE_AFTER).sum())


# ---- 전체 ----


def analyze(t: Tables, first_day: dt.date = PILOT[0], last_day: dt.date = PILOT[1]) -> Result:
    start = pd.Timestamp(first_day, tz=KST)
    limit_end = pd.Timestamp(last_day, tz=KST) + pd.Timedelta(days=1)
    data_end = t.records["received_at"].max()
    end = min(limit_end, data_end)

    # 발생 시각이 받은 시각 − 72시간 ~ + 5분 밖이면 쓰지 않는다 (서버의 private.record_event_at과 같다).
    raw = t.records.copy()
    lag = raw["received_at"] - pd.to_datetime(raw["t_ms"].astype("float64"), unit="ms", utc=True, errors="coerce")
    raw["t_ms"] = raw["t_ms"].where(lag.between(pd.Timedelta(minutes=-5), pd.Timedelta(hours=72)))
    records = prepare(raw)
    slots = {d: g["slot"].sort_values().tolist() for d, g in known_slots(records).groupby("device_id")}
    usable = records[records["real"] & records["time"].notna()].sort_values(["device_id", "time", "boot_id", "seq"], kind="stable")

    order = t.assignments.sort_values(["valid_from", "household_id"], kind="stable")["household_id"].drop_duplicates().tolist()
    order += sorted(set(t.alerts["household_id"]) - set(order))
    labels = {h: f"가구 {i}" for i, h in enumerate(order, start=1)}
    alerts, test_alerts = label_alerts(t, start, limit_end, labels)

    units, suspects, counts, seen, in_period = [], [], Counter(), set(), False
    for a in t.assignments.sort_values("valid_from", kind="stable").itertuples():
        lo = max(start, a.valid_from)
        hi = end if pd.isna(a.valid_to) else min(end, a.valid_to)
        # 기간 앞의 기록은 기기 상태를 이어받는 데만 쓴다.
        dev = usable[(usable["device_id"] == a.device_id) & (usable["time"] >= a.valid_from) & (usable["time"] < hi)]
        if lo >= hi:
            continue
        seen.add(labels[a.household_id])
        if dev.empty:
            continue
        in_period |= bool((dev["time"] >= lo).any())
        periods = settings_periods(t.settings[t.settings["household_id"] == a.household_id])
        unit = Unit(labels[a.household_id], a.device_id, max(lo, dev["time"].min()), hi)
        known = [(s, s + SLOT) for s in slots.get(a.device_id, [])]
        units.append(observe(dev, known, periods, unit))
        received = t.records.loc[t.records["device_id"] == a.device_id, "received_at"]
        received = received[(received >= max(a.valid_from, dev["time"].min())) & (received < hi)]
        idle_misses(unit, periods, suspects, counts)
        temperature_misses(dev, unit, suspects, counts)
        event_misses(dev, unit, t, suspects, counts)
        offline_misses(sorted(received.unique()), unit, periods, t, suspects, counts)
    if not in_period:
        raise InputError(
            f"{first_day}~{last_day}에 가구에 배정된 기기의 실제 모드 기록이 없습니다.\n"
            "- 기간(--from, --to), 기기의 시험 모드, 기기 등록(가구 배정) 시각을 확인하세요."
        )

    households = [labels[h] for h in order if labels[h] in seen or (alerts["household"] == labels[h]).any()]
    by_household = {h: [u for u in units if u.household == h] for h in households}
    # 한 가구에 기기가 겹쳐 있어도 하루는 하루로 센다.
    days = {h: total(_union([(u.start, u.end) for u in us])) / pd.Timedelta(days=1) for h, us in by_household.items()}
    hours = {h: total(_union([k for u in us for k in u.known])) / pd.Timedelta(hours=1) for h, us in by_household.items()}
    limits, outcomes = compare_limits(units, alerts, households)
    lost_sources, shared_gaps = missing_records(t, units, start, end)
    return Result(
        first_day, last_day, end, households, units, [h for h in households if not by_household[h]], days, hours,
        t.settings.assign(household=t.settings["household_id"].map(labels)), test_alerts, alerts, suspects, counts,
        limits, outcomes, len({u.device_id for u in units if u.boots}), lost_sources, shared_gaps,
    )


def _union(intervals: list[Interval]) -> list[Interval]:
    if not intervals:
        return []
    lo, hi = min(s for s, _ in intervals), max(e for _, e in intervals)
    return gaps(gaps(intervals, lo, hi), lo, hi)


def alert_table(alerts: pd.DataFrame) -> dict[str, Counter]:
    """종류별로 닫은 쪽과 사유를 센다. 닫혔는데 사유가 없으면 `no_reason`."""
    out = {kind: Counter() for kind in ALERT_KINDS}
    for r in alerts.itertuples():
        c = out[r.kind]
        c["all"] += 1
        c[r.closer] += 1
        if r.closer != "open":
            c["closed"] += 1
            c["no_reason" if pd.isna(r.close_reason) else r.close_reason] += 1
            if r.closer == "person" and pd.notna(r.close_reason):
                c[f"person:{r.close_reason}"] += 1
    return out
