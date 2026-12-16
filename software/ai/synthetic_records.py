"""시험용으로 지어낸 기록을 만든다. 실제 기록이 아니다.

시험 입력은 시험 코드 안의 값으로 만들고, 시험 자료 파일(JSON 등)은 올리지 않는다 (역할 안내 "데이터와 개인정보").
기록의 모양은 share_ai README 5·6장(수신기가 저장한 한 줄)을 따른다.
"""

from __future__ import annotations

import pandas as pd

from records import KST


def at(text: str) -> pd.Timestamp:
    """'2026-12-01 07:00' 같은 Asia/Seoul 시각."""
    return pd.Timestamp(text, tz=KST)


class Boot:
    """기기 한 대의 한 부팅에서 나온 기록. `rows()`가 시각 순서로 `seq`를 1부터 붙인다."""

    def __init__(self, device_id: str, boot_id: int, booted_at: str, *, test_mode: bool | None = False):
        self.device_id = device_id
        self.boot_id = boot_id
        self.booted_at = at(booted_at)
        self.test_mode = test_mode
        self.items: list[tuple[pd.Timestamp, dict]] = []

    def add(self, when: str | pd.Timestamp, type_: str, **fields) -> Boot:
        self.items.append((at(when) if isinstance(when, str) else when, {"type": type_, **fields}))
        return self

    def env_every_minute(self, start: str, end: str) -> Boot:
        """[start, end) 동안 1분마다 `env` (실제 모드의 측정 주기)."""
        for t in pd.date_range(at(start), at(end), freq="1min", inclusive="left"):
            self.add(t, "env", temp_c=22.0, humidity=40.0, simulated=False)
        return self

    def motion(self, when: str | pd.Timestamp, hold: str = "10s") -> Boot:
        """감지(1)와 `hold` 뒤의 해제(0)."""
        start = at(when) if isinstance(when, str) else when
        self.add(start, "motion", value=1)
        self.add(start + pd.Timedelta(hold), "motion", value=0)
        return self

    def motions_every(self, start: str, end: str, every: str = "30min", hold: str = "10s") -> Boot:
        """[start, end) 동안 `every`마다 움직임."""
        for t in pd.date_range(at(start), at(end), freq=every, inclusive="left"):
            self.motion(t, hold)
        return self

    def rows(self, *, lose: tuple[str, str] | None = None, clockless: tuple[str, str] | None = None) -> list[dict]:
        """기록 목록.

        - `lose=(시작, 끝)`: `seq`를 붙인 뒤 그 사이([시작, 끝))의 기록을 뺀다. 보냈지만 빠진 기록을 흉내 낸다.
        - `clockless=(시작, 끝)`: 그 사이 기록의 `t_ms`를 비운다. 시각을 맞추기 전의 기록을 흉내 낸다.
        """
        out = []
        for seq, (time, fields) in enumerate(sorted(self.items, key=lambda item: item[0]), start=1):
            if lose and at(lose[0]) <= time < at(lose[1]):
                continue
            no_clock = clockless and at(clockless[0]) <= time < at(clockless[1])
            out.append(
                {
                    "seq": seq,
                    "uptime_ms": int((time - self.booted_at) / pd.Timedelta(milliseconds=1)),
                    "t_ms": None if no_clock else int(time.timestamp() * 1000),
                    **fields,
                    "device_id": self.device_id,
                    "boot_id": self.boot_id,
                    "test_mode": self.test_mode,
                }
            )
        return out


def frame(*row_lists: list[dict]) -> pd.DataFrame:
    """여러 `Boot.rows()`를 한 표로 합친다."""
    return pd.DataFrame([row for rows in row_lists for row in rows])
