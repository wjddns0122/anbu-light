"""A4 시험과 연습용으로 지어낸 자료. 실제 기록이 아니다.

클라우드에서 내보낸 CSV와 같은 모양의 표를 만든다. 값은 모두 글자이고, 빈 값은 비워 둔다.
"""

from __future__ import annotations

import datetime as dt
from pathlib import Path

import pandas as pd

from a4_load import SCHEMA
from synthetic_records import Boot, at

DEFAULTS = {"night_from": "22:00:00", "night_to": "07:00:00", "idle_limit_min": 480}


def stamp(when: str | pd.Timestamp | None) -> str | None:
    """PostgreSQL이 내는 UTC 시각 글자 (예: 2026-12-30 01:00:00+00)."""
    if when is None:
        return None
    t = at(when) if isinstance(when, str) else when
    return t.tz_convert("UTC").strftime("%Y-%m-%d %H:%M:%S.%f+00")


class Cloud:
    """클라우드에 쌓인 표들. `add_*`로 채우고 `write`로 CSV를 만든다."""

    def __init__(self) -> None:
        self.rows: dict[str, list[dict]] = {table: [] for table in SCHEMA}

    def add_household(self, household: str, device_id: str, since: str = "2026-12-29 12:00", until: str | None = None) -> Cloud:
        self.rows["assignments"].append(
            {"device_id": device_id, "household_id": household, "valid_from": stamp(since), "valid_to": stamp(until)}
        )
        return self.add_settings(household, None)

    def add_settings(self, household: str, since: str | None, away_until: str | None = None, **changes) -> Cloud:
        self.rows["settings"].append(
            {"household_id": household, "valid_from": stamp(since), **DEFAULTS, **changes, "away_until": stamp(away_until)}
        )
        return self

    def add_boot(self, boot: Boot, **options) -> Cloud:
        """기기는 발생하고 1초 뒤에 서버에 닿는다고 본다. `options`는 `Boot.rows`의 것이다."""
        booted = boot.booted_at.timestamp()
        for row in boot.rows(**options):
            received = dt.datetime.fromtimestamp(booted + row["uptime_ms"] / 1000 + 1, dt.UTC)
            self.rows["records"].append({**row, "received_at": received.isoformat(" ")})
        return self

    def add_alert(
        self, household: str, device_id: str, kind: str, when: str, *, reason: str | None = None, by: str | None = "member",
        actions: tuple[str, ...] = (), seq: int | None = None, boot_id: int = 1, stage: str = "guardian",
        state: str | None = None, test_mode: bool = False,
    ) -> str:
        """알림 한 건. `reason`이 있으면 30분 뒤 `by`가 닫는다. `actions`는 그 앞의 처리 기록이다."""
        alert_id = f"alert-{len(self.rows['alerts']) + 1}"
        self.rows["alerts"].append(
            {
                "id": alert_id, "household_id": household, "device_id": device_id, "kind": kind, "stage": stage,
                "boot_id": boot_id if seq else None, "seq": seq, "test_mode": test_mode,
                "state": state or ("closed" if reason else "open"), "occurred_at": stamp(when), "created_at": stamp(when),
                "closed_at": stamp(at(when) + pd.Timedelta(minutes=30)) if reason else None, "close_reason": reason,
            }
        )
        for type_ in actions:
            person = type_ in ("acknowledged", "visit_requested", "visit_result")
            self.add_action(alert_id, "member" if person else "system", type_, when)
        if reason and by:
            self.add_action(alert_id, by, "closed", when)
        return alert_id

    def add_action(self, alert_id: str, actor: str, type_: str, when: str) -> None:
        self.rows["alert_actions"].append(
            {"id": f"action-{len(self.rows['alert_actions']) + 1}", "alert_id": alert_id, "actor": actor, "type": type_, "created_at": stamp(when)}
        )

    def write(self, folder: Path) -> Path:
        for table, rows in self.rows.items():
            out = pd.DataFrame(rows, columns=list(SCHEMA[table])).astype(object)
            for column in out:
                if column in ("test_mode", "simulated"):
                    out[column] = out[column].map({True: "true", False: "false"})
            for column in ("t_ms", "value", "boot_id", "seq", "uptime_ms"):
                if column in out:
                    out[column] = pd.to_numeric(out[column]).astype("Int64")
            out["total_rows"] = len(out)
            out.to_csv(folder / f"{table}.csv", index=False)
        return folder


def home(device_id: str, start: str, end: str, quiet: list[tuple[str, str]] = (), *, boot_id: int = 1, day=("07:00", "22:00")) -> Boot:
    """[start, end) 동안 1분마다 `env`, 낮에는 30분마다 움직임. `quiet`의 (시작, 끝) 사이에는 움직임이 없다."""
    boot = Boot(device_id, boot_id, start).env_every_minute(start, end)
    for t in pd.date_range(at(start).ceil("30min"), at(end), freq="30min", inclusive="left"):
        if day[0] <= t.strftime("%H:%M") < day[1] and not any(at(a) < t < at(b) for a, b in quiet):
            boot.motion(t)
    return boot


def ask(boot: Boot, when: str, answer: str = "check_ok") -> Boot:
    """확인 질문. `answer`는 check_ok(1분 뒤 버튼), check_no_response(15분 뒤), check_ok_late(무응답 5분 뒤 버튼)."""
    start = at(when)
    boot.add(start, "event", name="check_started")
    end = start + pd.Timedelta(minutes=1)
    if answer != "check_ok":
        end = start + pd.Timedelta(minutes=15)
        boot.add(end, "event", name="check_no_response")
        end += pd.Timedelta(minutes=5)
    if answer != "check_no_response":
        boot.add(end, "button", value=1)
        boot.add(end + pd.Timedelta(milliseconds=300), "button", value=0)
        boot.add(end + pd.Timedelta(milliseconds=301), "event", name=answer)
    return boot


def seq_of(boot: Boot, name: str) -> int:
    """그 부팅에서 처음 나온 사건의 `seq`."""
    return next(r["seq"] for r in boot.rows() if r.get("name") == name)


def demo(first_day: dt.date = dt.date(2026, 12, 30)) -> Cloud:
    """13일, 2가구의 연습 자료. 보고서의 칸이 고루 채워지게 지었다."""

    def on(day: int, clock: str) -> str:
        return f"{first_day + dt.timedelta(days=day)} {clock}"

    end = on(12, "23:50")
    cloud = Cloud().add_household("house-a", "demo-a").add_household("house-b", "demo-b", on(-1, "13:00"))

    a = home("demo-a", on(0, "00:00"), end, [(on(1, "09:00"), on(1, "18:30")), (on(4, "08:00"), on(4, "19:00")), (on(8, "10:00"), on(8, "15:00")), (on(10, "08:00"), on(10, "17:00"))])
    ask(a, on(1, "17:00:10"))
    ask(a, on(4, "16:00:10"), "check_no_response")
    a.add(on(4, "17:00"), "event", name="alert_closed")
    a.add(on(6, "14:00"), "event", name="emergency").add(on(6, "14:20"), "event", name="alert_closed")
    cloud.add_boot(a)
    cloud.add_alert("house-a", "demo-a", "no_response", on(4, "16:15:10"), reason="outing", seq=seq_of(a, "check_no_response"), actions=("notified_guardian", "acknowledged"))
    cloud.add_alert("house-a", "demo-a", "emergency", on(6, "14:00"), reason="false_alarm", seq=seq_of(a, "emergency"), stage="agency", actions=("notified_agency", "acknowledged"))

    b1 = home("demo-b", on(0, "09:00"), on(5, "11:00"), [(on(2, "07:30"), on(2, "17:30"))])
    ask(b1, on(2, "15:30:10"), "check_ok_late")
    b1.add(on(3, "13:00"), "event", name="temp_low").add(on(3, "15:00"), "event", name="temp_normal")
    b2 = home("demo-b", on(5, "14:00"), end, [(on(9, "08:00"), on(9, "13:00"))], boot_id=2)
    b2.add(on(5, "14:01"), "event", name="pir_ready")
    cloud.add_boot(b1).add_boot(b2)
    cloud.add_alert("house-b", "demo-b", "no_response", on(2, "15:45:10"), reason="normal", seq=seq_of(b1, "check_no_response"), actions=("notified_guardian", "check_ok_late"))
    cloud.add_alert("house-b", "demo-b", "temp_low", on(3, "13:00"), reason="normal", by="system", seq=seq_of(b1, "temp_low"), actions=("notified_guardian", "temp_normal"))
    cloud.add_alert("house-b", "demo-b", "offline", on(5, "10:59:01"), reason="device_issue", by="system", actions=("notified_guardian", "reconnected"))
    cloud.add_alert("house-b", "demo-b", "emergency", on(0, "08:00"), reason="false_alarm", test_mode=True)
    cloud.add_settings("house-b", on(7, "20:00"), night_from="23:00:00", night_to="06:00:00", idle_limit_min=360)
    cloud.add_settings("house-b", on(10, "09:00"), on(10, "20:00"), night_from="23:00:00", night_to="06:00:00", idle_limit_min=360)
    return cloud
