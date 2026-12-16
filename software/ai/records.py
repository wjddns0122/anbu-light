"""원본 기록(records) 읽기와 전처리, 5분 칸 계산.

- 발생 시각은 share_ai README 6장의 전처리 방식으로 정한다 (A1 설계 10절).
- 거르기, 5분 칸, 유실 칸은 A1 설계 5절을 따른다.
- 실제 기록은 software/ai/data/에 두고, 값을 화면이나 로그에 출력하지 않는다 (역할 안내 "데이터와 개인정보").
"""

from __future__ import annotations

import json
from collections.abc import Iterable
from pathlib import Path

import pandas as pd

KST = "Asia/Seoul"
SLOT = pd.Timedelta(minutes=5)
KEY = ["device_id", "boot_id", "seq"]
UPTIME_MAX = 2**32 - 1  # 펌웨어 millis()는 uint32_t다 (uplink.h)


def load_jsonl(paths: Iterable[str | Path]) -> pd.DataFrame:
    """수신기가 저장한 JSON Lines 파일들을 한 표로 읽는다 (share_ai README 6장 저장 형식)."""
    rows = []
    for path in paths:
        for line in Path(path).read_text(encoding="utf-8").splitlines():
            if line.strip():
                rows.append(json.loads(line))
    return pd.DataFrame(rows)


def prepare(df: pd.DataFrame) -> pd.DataFrame:
    """중복을 빼고 발생 시각 `time`(Asia/Seoul)과 실제 모드 표시 `real`을 붙인다.

    - 같은 (device_id, boot_id, seq)는 한 번만 남긴다.
    - `t_ms`가 없는 기록은 같은 부팅의 (`t_ms` − `uptime_ms`) 중앙값으로 채운다 (share_ai README 6장).
      `uptime_ms`가 0~2³²−1 밖이면 채우지 않는다 (A1 설계 5.2절).
    - 시각을 정할 수 없는 기록은 `time`이 비어 있다. 유실 칸은 부팅 안의 `seq` 이웃으로 찾으므로 빼지 않는다.
    - `test_mode`가 `False`인 기록만 실제 모드다. 표시가 없으면 시험으로 본다 (수신 함수와 같다, A1 설계 5.1절).
    """
    out = df.drop_duplicates(KEY).copy()
    for col in ("t_ms", "uptime_ms", "value"):
        if col not in out:
            out[col] = pd.NA
        out[col] = pd.to_numeric(out[col], errors="coerce").astype("Float64")
    for col in ("name", "test_mode"):
        if col not in out:
            out[col] = pd.NA

    uptime_ok = out["uptime_ms"].between(0, UPTIME_MAX)
    uptime = out["uptime_ms"].where(uptime_ok)
    offset = (out["t_ms"] - uptime).groupby([out["device_id"], out["boot_id"]]).transform("median")
    t_ms = out["t_ms"].fillna(uptime + offset)
    out["time"] = pd.to_datetime(t_ms.astype("float64"), unit="ms", utc=True, errors="coerce").dt.tz_convert(KST)
    out["uptime_ms"] = uptime
    out["real"] = out["test_mode"].map(lambda v: pd.api.types.is_bool(v) and not v).astype(bool)
    return out.sort_values(KEY, kind="stable").reset_index(drop=True)


def alive_slots(df: pd.DataFrame) -> pd.DataFrame:
    """기기가 살아 있었다는 기록이 있는 5분 칸 (device_id, slot).

    실제 모드의 `env`, `motion`, `event` `sht31_error`만 센다 (A1 설계 5.1절).
    """
    is_alive = df["type"].isin(["env", "motion"]) | ((df["type"] == "event") & (df["name"] == "sht31_error"))
    rows = df[df["real"] & is_alive & df["time"].notna()]
    return (
        pd.DataFrame({"device_id": rows["device_id"], "slot": rows["time"].dt.floor(SLOT)})
        .drop_duplicates()
        .reset_index(drop=True)
    )


def lost_intervals(df: pd.DataFrame) -> pd.DataFrame:
    """한 부팅 안의 `seq` 빈 번호로 기록이 빠졌을 수 있는 구간 (device_id, start, end). 양 끝을 포함한다.

    A1 설계 5.2절의 표를 따른다.
    - 앞 기록 P와 뒤 기록 N 사이에 빈 번호가 있으면 [P 시각, N 시각].
    - 부팅의 첫 기록 N의 `seq`가 1보다 크면 [N 시각 − N.uptime_ms, N 시각].
    - N의 시각이 없거나, 계산할 값이 없거나, 시작이 끝보다 늦으면 구간을 만들지 않는다.
    - A1의 "P의 발생 시각이 없다" 경우(N 시각 − 두 `uptime_ms`의 차이)는 `prepare`가 P의 시각을 같은 부팅의
      시각 차이로 채우므로 따로 두지 않는다. 채우지 못한 P는 그 부팅에 쓸 시각이 없거나 `uptime_ms`가 맞지 않은 것이라
      A1 방식으로도 구간을 정할 수 없다.
    """
    d = df.sort_values(KEY, kind="stable")
    g = d.groupby(["device_id", "boot_id"], sort=False)
    prev_seq = g["seq"].shift()
    end = d["time"]
    first = prev_seq.isna()
    start_first = end - pd.to_timedelta(d["uptime_ms"].astype("float64"), unit="ms")
    start = start_first.where(first, g["time"].shift())

    has_gap = (first & (d["seq"] > 1)) | (~first & (d["seq"] > prev_seq + 1))
    keep = has_gap & end.notna() & start.notna() & (start <= end)
    return pd.DataFrame(
        {"device_id": d.loc[keep, "device_id"], "start": start[keep], "end": end[keep]}
    ).reset_index(drop=True)


def lost_slots(df: pd.DataFrame) -> pd.DataFrame:
    """유실 구간과 겹치는 5분 칸 (device_id, slot). 양 끝 칸도 넣는다 (A1 설계 5.2절)."""
    parts = [
        pd.DataFrame({"device_id": row.device_id, "slot": pd.date_range(row.start.floor(SLOT), row.end.floor(SLOT), freq=SLOT)})
        for row in lost_intervals(df).itertuples(index=False)
    ]
    if not parts:
        return pd.DataFrame({"device_id": pd.Series(dtype=object), "slot": pd.Series(dtype=f"datetime64[ns, {KST}]")})
    return pd.concat(parts, ignore_index=True).drop_duplicates().reset_index(drop=True)


def known_slots(df: pd.DataFrame) -> pd.DataFrame:
    """움직임이 없었는지 알 수 있는 5분 칸 (device_id, slot): 살아 있는 칸에서 유실 칸을 뺀 것.

    나머지 칸은 끊김이므로 "움직임 없음"으로 세지 않는다 (A1 설계 5절, 기능 목록 A2).
    """
    alive = alive_slots(df)
    lost = lost_slots(df)
    merged = alive.merge(lost, on=["device_id", "slot"], how="left", indicator=True)
    return merged.loc[merged["_merge"] == "left_only", ["device_id", "slot"]].reset_index(drop=True)
