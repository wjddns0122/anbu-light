"""A4 입력: 클라우드에서 내보낸 CSV를 읽고 모양을 확인한다.

내보내는 SQL과 파일 이름은 docs/A4_시범운영_분석.md 2절에 있다. 표마다 `total_rows`(내보내야 할 줄 수)를 함께 받아,
화면의 줄 수 제한 때문에 잘린 파일을 찾아낸다. 문제가 있으면 모아서 `InputError` 하나로 알린다.
오류 문장에는 열 이름과 줄 수만 쓰고, 값은 쓰지 않는다 (역할 안내 "데이터와 개인정보").
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

import pandas as pd

from records import KEY, KST

ALERT_KINDS = ("no_response", "offline", "temp_high", "temp_low", "emergency")
CLOSE_REASONS = ("normal", "outing", "hospital", "ems", "device_issue", "false_alarm")
# AI 시연용으로 클라우드에 넣는 지어낸 자료 (software/backend/docs/AI_시연_준비.md)
DEMO_IDS = {"device_id": "ai-demo-", "household_id": "a1de0000-"}
STATES = ("open", "acknowledged", "visit_requested", "closed")


class InputError(Exception):
    """사용자가 고칠 수 있는 입력 문제."""


@dataclass
class Tables:
    records: pd.DataFrame
    assignments: pd.DataFrame
    settings: pd.DataFrame
    alerts: pd.DataFrame
    actions: pd.DataFrame


def _text(s: pd.Series) -> pd.Series:
    return s.astype(object).where(s.notna(), None)


def _number(s: pd.Series) -> pd.Series:
    return pd.to_numeric(s, errors="coerce").astype("Float64")


def _integer(s: pd.Series) -> pd.Series:
    # 글자 모양을 먼저 본다. 엑셀이 줄인 1.79856E+12는 자릿수를 잃은 값이라 받지 않는다.
    return pd.to_numeric(s.where(s.str.fullmatch(r"-?\d+", na=False)), errors="coerce").astype("Int64")


def _flag(s: pd.Series) -> pd.Series:
    return s.str.strip().str.lower().map({"true": True, "t": True, "false": False, "f": False}).astype(object)


def _time(s: pd.Series) -> pd.Series:
    # 시간대가 없는 값은 받지 않는다. 9시간 어긋난 채로 계산하는 일을 막는다.
    zoned = s.where(s.str.contains(r"(?:Z|[+-]\d{2}(?::?\d{2})?)$", na=False))
    return pd.to_datetime(zoned, utc=True, errors="coerce", format="ISO8601").dt.tz_convert(KST).astype(f"datetime64[us, {KST}]")


def _clock(s: pd.Series) -> pd.Series:
    """'22:00:00' → 0시부터의 시간."""
    ok = s.where(s.str.fullmatch(r"([01]\d|2[0-3]):[0-5]\d(:[0-5]\d(\.\d+)?)?", na=False))
    return pd.to_timedelta(ok.where(ok.isna() | (ok.str.count(":") == 2), ok + ":00"), errors="coerce")


def _one_of(*values: str) -> Callable[[pd.Series], pd.Series]:
    return lambda s: _text(s.where(s.isin(values)))


# 열: (바꾸는 함수, 비어도 되는지)
Column = tuple[Callable[[pd.Series], pd.Series], bool]
SCHEMA: dict[str, dict[str, Column]] = {
    "records": {
        "device_id": (_text, False),
        "boot_id": (_integer, False),
        "seq": (_integer, False),
        "type": (_text, False),
        "name": (_text, True),
        "value": (_integer, True),
        "temp_c": (_number, True),
        "simulated": (_flag, True),
        "uptime_ms": (_integer, True),
        "t_ms": (_integer, True),
        "test_mode": (_flag, False),
        "received_at": (_time, False),
    },
    "assignments": {
        "device_id": (_text, False),
        "household_id": (_text, False),
        "valid_from": (_time, False),
        "valid_to": (_time, True),
    },
    "settings": {
        "household_id": (_text, False),
        "valid_from": (_time, True),
        "night_from": (_clock, False),
        "night_to": (_clock, False),
        "idle_limit_min": (_integer, False),
        "away_until": (_time, True),
    },
    "alerts": {
        "id": (_text, False),
        "household_id": (_text, False),
        "device_id": (_text, True),
        "boot_id": (_integer, True),
        "seq": (_integer, True),
        "kind": (_one_of(*ALERT_KINDS), False),
        "stage": (_one_of("guardian", "agency"), False),
        "state": (_one_of(*STATES), False),
        "test_mode": (_flag, False),
        "occurred_at": (_time, True),
        "created_at": (_time, False),
        "closed_at": (_time, True),
        "close_reason": (_one_of(*CLOSE_REASONS), True),
    },
    "alert_actions": {
        "id": (_text, False),
        "alert_id": (_text, False),
        "actor": (_one_of("member", "system"), False),
        "type": (_text, False),
        "created_at": (_time, False),
    },
}


def _convert(table: str, raw: pd.DataFrame, label: str, problems: list[str]) -> pd.DataFrame:
    out = pd.DataFrame(index=raw.index)
    for column, (convert, nullable) in SCHEMA[table].items():
        values = raw[column].astype("str")
        out[column] = convert(values)
        wrong = int((values.notna() & out[column].isna()).sum())
        if wrong:
            problems.append(f"{label}: `{column}` 열에 읽을 수 없는 값이 {wrong}줄 있습니다. SQL을 바꾸지 않았는지 보고 다시 내보내세요.")
        empty = int(values.isna().sum())
        if empty and not nullable:
            problems.append(f"{label}: `{column}` 열이 {empty}줄 비어 있습니다. 비면 안 되는 열입니다.")
    return out


def _read_file(table: str, path: Path, problems: list[str]) -> pd.DataFrame | None:
    """한 파일. 문제가 있으면 `problems`에 적고 None, 0줄이면 빈 표를 낸다."""
    try:
        raw = pd.read_csv(path, dtype="str", encoding="utf-8-sig")
    except pd.errors.EmptyDataError:
        return pd.DataFrame()
    except (pd.errors.ParserError, UnicodeDecodeError):
        problems.append(f"{path.name}: CSV로 읽을 수 없습니다. 엑셀로 열어 저장했다면 다시 내보낸 원본을 쓰세요.")
        return None
    missing = [c for c in (*SCHEMA[table], "total_rows") if c not in raw.columns]
    if missing:
        problems.append(f"{path.name}: 열이 빠졌습니다: {', '.join(missing)}. 문서 2절의 SQL을 그대로 쓰세요.")
        return None
    if raw.empty:
        return raw
    if raw["total_rows"].nunique() != 1 or str(len(raw)) != raw["total_rows"].iloc[0]:
        problems.append(
            f"{path.name}: 내보내야 할 줄 수(total_rows)와 파일의 줄 수({len(raw)}줄)가 다릅니다. "
            "화면의 줄 수 제한(예: 100줄)에 잘렸거나 파일을 이어 붙였습니다. 제한을 풀고 다시 내보내세요."
        )
        return None
    return _convert(table, raw, path.name, problems)


def load_tables(folder: Path, *, no_alerts: bool = False, skip_alerts: bool = False) -> Tables:
    """`folder`의 CSV를 읽는다. `records`만 여러 파일(`records*.csv`)로 나눌 수 있다.

    `no_alerts`: 알림이 정말 한 건도 없었을 때. 알림 두 파일을 읽지 않는다.
    `skip_alerts`: 알림을 쓰지 않는 계산(A2)일 때. 알림 두 파일이 있든 없든 열지 않는다.
    """
    if not folder.is_dir():
        raise InputError(f"자료 폴더가 없습니다: {folder}\n폴더를 만들고 내보낸 CSV를 넣으세요.")
    problems: list[str] = []
    out: dict[str, pd.DataFrame] = {}
    for table in SCHEMA:
        if (no_alerts or skip_alerts) and table in ("alerts", "alert_actions"):
            path = folder / f"{table}.csv"
            if not skip_alerts and table == "alerts" and path.exists() and (rows := _read_file(table, path, problems)) is not None and len(rows):
                problems.append(f"alerts.csv: 알림이 {len(rows)}줄 있는데 --no-alerts를 붙였습니다. 이 옵션을 빼고 다시 돌리세요.")
            out[table] = _convert(table, pd.DataFrame(columns=list(SCHEMA[table]), dtype="str"), table, problems)
            continue
        paths = sorted(folder.glob("records*.csv")) if table == "records" else [folder / f"{table}.csv"]
        if not paths or not paths[0].exists():
            hint = " 기간 안에 알림이 정말 한 건도 없었으면 명령 끝에 --no-alerts를 붙이세요." if table == "alerts" else ""
            problems.append(f"{table}.csv: 파일이 없습니다.{hint}")
            continue
        frames = [_read_file(table, path, problems) for path in paths]
        if any(f is None for f in frames):
            continue
        filled = [f for f in frames if not f.empty]
        if filled:
            out[table] = pd.concat(filled, ignore_index=True)
        elif table == "alert_actions":
            out[table] = _convert(table, pd.DataFrame(columns=list(SCHEMA[table]), dtype="str"), table, problems)
        elif table == "alerts":
            problems.append("alerts.csv: 줄이 없습니다. 기간 안에 알림이 정말 한 건도 없었으면 명령 끝에 --no-alerts를 붙이세요.")
        else:
            problems.append(f"{table}.csv: 줄이 없습니다. 기간과 기기 등록(가구 배정)을 확인하고 다시 내보내세요.")
    for table, rows in out.items():
        marks = [rows[c].str.startswith(prefix, na=False) for c, prefix in DEMO_IDS.items() if c in rows]
        if n := (int(pd.concat(marks, axis=1).any(axis=1).sum()) if marks and len(rows) else 0):
            problems.append(f"{table}.csv: AI 시연용으로 지어낸 자료가 {n}줄 섞여 있습니다. 문서 2절의 지금 SQL로 다시 내보내세요.")
    if not problems:
        _check_links(out, problems)
    if problems:
        raise InputError("입력에 문제가 있어 멈췄습니다.\n" + "\n".join(f"- {p}" for p in problems))
    return Tables(out["records"], out["assignments"], out["settings"], out["alerts"], out["alert_actions"])


def _check_links(t: dict[str, pd.DataFrame], problems: list[str]) -> None:
    """표끼리 이어지는지. 서로 다른 때 내보냈거나 표 하나가 빠진 것을 찾는다."""
    t["records"] = t["records"].drop_duplicates(KEY).reset_index(drop=True)
    t["alerts"] = t["alerts"].drop_duplicates("id").reset_index(drop=True)
    t["alert_actions"] = t["alert_actions"].drop_duplicates("id").reset_index(drop=True)
    households = set(t["assignments"]["household_id"])
    lacking = len(households - set(t["settings"]["household_id"]))
    if lacking:
        problems.append(f"settings.csv: 배정된 가구 가운데 {lacking}가구의 생활 시간이 없습니다. 다시 내보내세요.")
    if not set(t["assignments"]["device_id"]) & set(t["records"]["device_id"]):
        problems.append("records.csv와 assignments.csv에 함께 있는 기기가 없습니다. 같은 프로젝트에서 내보냈는지 보세요.")
    handled = t["alerts"][t["alerts"]["state"] != "open"]
    orphan = int((~handled["id"].isin(t["alert_actions"]["alert_id"])).sum())
    if len(handled) and orphan == len(handled):
        problems.append(f"alert_actions.csv: 처리된 알림 {orphan}건의 처리 기록이 하나도 없습니다. 다시 내보내세요.")
