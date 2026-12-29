"""A2 개인 기준값 보고서를 만든다. 가구마다 생활 시간의 "확인 시작"으로 고를 값을 제안한다.

    software/ai/.venv/bin/python software/ai/a2_report.py          실제 자료 (software/ai/data/ → software/ai/out/)
    software/ai/.venv/bin/python software/ai/a2_report.py --demo   지어낸 자료로 연습

입력은 A4와 같은 폴더의 같은 CSV다. 알림 파일은 읽지 않는다. 무동작 구간은 A4가 센 것(`Unit.what_if`)을 그대로 쓰고,
여기서는 규칙(a2_threshold.py)을 써서 견주기만 한다. 읽는 법과 정의는 docs/A2_개인_기준값.md에 있다.
"""

from __future__ import annotations

import argparse
import bisect
import datetime as dt
import math
import sys
import tempfile
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

import pandas as pd

from a2_threshold import FIXED, MARGIN, WINDOW_DAYS, choice, decide, in_window, limited
from a4_analysis import PILOT, Result, Unit, analyze, gaps, night_and_away, settings_periods, total
from a4_load import InputError, load_tables
from a4_report import notices, table

HERE = Path(__file__).resolve().parent
MARGINS = (pd.Timedelta(minutes=30), pd.Timedelta(hours=1), pd.Timedelta(hours=2))
TRAIN_DAYS = 7  # 맞춰 보기에서 값을 정하는 데 필요한, 자료가 있는 날 수
DAY = pd.Timedelta(days=1)
PART = pd.Timedelta(hours=1)  # 낮의 기록이 이보다 많이 비면 "일부 빠진 날"로 적는다


@dataclass
class Trial:
    """앞날로 정한 값을 그날에 맞춰 본 것. 결과는 asked(질문이 나갔을 날), unknown, none."""

    day: dt.date
    used_days: int
    value: pd.Timedelta
    longest: pd.Timedelta | None
    personal: str
    fixed: str


@dataclass
class Home:
    name: str
    now: pd.Timedelta  # 지금 설정된 확인 시작
    first_day: dt.date | None  # 기간 안의 첫 실제 모드 기록 날짜. 기록이 없는 가구는 None
    today: dt.date | None  # 값을 쓸 날. 낮이 끝난 마지막 날의 다음 날이다
    days: dict[dt.date, str]  # 최근 14일의 날마다 full, part, missing, away
    runs: pd.DataFrame  # 최근 14일의 무동작 구간 (date, start, end, length, asked, cut)
    bridged: pd.DataFrame  # 끊긴 동안에도 움직임이 없었다고 치고 이은 구간 (date, length, asked)
    stuck: int = 0

    @property
    def data_days(self) -> int:
        return sum(kind in ("full", "part") for kind in self.days.values())


# ---- 계산 ----


def runs_of(units: list[Unit]) -> tuple[pd.DataFrame, pd.DataFrame]:
    """A4가 센 무동작 구간을 날짜와 함께 표로. 자정을 넘는 구간은 시작한 날의 것이다."""
    runs, bridged = [], []
    for u in units:
        starts = [lo for lo, _ in u.what_if]
        for s, e in u.what_if_bridged:
            asked = any(s <= c.start <= e for c in u.checks)
            bridged.append((s.date(), e - s, asked))
            for lo, hi in u.what_if[bisect.bisect_left(starts, s) : bisect.bisect_right(starts, e)]:
                if s <= lo and hi <= e:
                    cut = (lo, hi) != (s, e) or lo == u.start or hi == u.end
                    runs.append((lo.date(), lo, hi, hi - lo, asked, cut))
    return (
        pd.DataFrame(runs, columns=["date", "start", "end", "length", "asked", "cut"]),
        pd.DataFrame(bridged, columns=["date", "length", "asked"]),
    )


def day_kind(day: dt.date, units: list[Unit], periods) -> str:
    """그날의 낮(밤과 외출을 뺀 시간)에 기록이 얼마나 있는지."""
    lo = pd.Timestamp(day, tz=units[0].start.tz)
    hi = lo + DAY
    nights, away = night_and_away(periods, lo, hi)
    awake = gaps([*nights, *away], lo, hi)
    if not awake:
        return "away"
    unknown = gaps([*nights, *away, *(k for u in units for k in u.known)], lo, hi)
    if total(unknown) >= total(awake):
        return "missing"
    return "part" if total(unknown) > PART else "full"


def homes_of(r: Result) -> list[Home]:
    out = []
    for name in r.households:
        periods = settings_periods(r.settings[r.settings["household"] == name])
        now = pd.Timedelta(minutes=int(periods[-1][2]["idle_limit_min"]))
        units = [u for u in r.units if u.household == name]
        runs, bridged = runs_of(units)
        known = [start for u in units for start, _ in u.known]
        if not known:
            out.append(Home(name, now, None, None, {}, runs, bridged))
            continue
        # 관찰 구간의 시작이 아니라 실제 기록으로 정한다. 기간 앞에 기록이 있고 기간의 처음이 끊겼으면 둘이 다르다.
        first_day = min(known).date()
        runs, bridged = (x[x["date"] >= first_day] for x in (runs, bridged))
        # 자료가 끝난 날은 낮이 다 지났을 때만 쓴다. 덜 지난 날의 가장 긴 구간은 더 길어질 수 있다.
        end = max(u.end for u in units)
        midnight = end.ceil("D")  # 자정에 끝났으면 그 자정이다. 시작하지 않은 날을 세지 않는다
        nights, away = night_and_away(periods, end, midnight)
        today = (end if gaps([*nights, *away], end, midnight) else midnight).date()
        start = max(first_day, today - dt.timedelta(days=WINDOW_DAYS))
        dates = [start + dt.timedelta(days=i) for i in range((today - start).days)]
        out.append(Home(
            name, now, first_day, today, {d: day_kind(d, units, periods) for d in dates},
            runs[in_window(runs["date"], today)], bridged[in_window(bridged["date"], today)], sum(u.stuck for u in units),
        ))
    return out


def outcome(home: Home, day: dt.date, limit: pd.Timedelta) -> str:
    """그날 확인 시작이 `limit`이었으면 질문이 나갔을지. 모르는 까닭은 A4의 기준 견주기와 같다."""
    if (home.runs.loc[home.runs["date"] == day, "length"] >= limit).any():
        return "asked"
    maybe = home.bridged[home.bridged["date"] == day]
    return "unknown" if ((maybe["length"] >= limit) | maybe["asked"].astype(bool)).any() else "none"


def trials(home: Home) -> list[Trial]:
    """자료가 있는 날 7일 이상으로 값을 정하고, 정하는 데 쓰지 않은 바로 다음 날에 맞춰 본다."""
    out = []
    used = 0
    for day, kind in home.days.items():
        if kind not in ("full", "part"):
            continue
        train = home.runs[home.runs["date"] < day]
        if used >= TRAIN_DAYS and not train.empty:
            value = choice(limited(train["length"].max()))
            lengths = home.runs.loc[home.runs["date"] == day, "length"]
            longest = None if lengths.empty else lengths.max()
            out.append(Trial(day, used, value, longest, outcome(home, day, value), outcome(home, day, FIXED)))
        used += 1
    return out


# ---- 글 ----


def span(value: pd.Timedelta) -> str:
    """'6시간 1분'. 초는 올린다. 6시간을 1초라도 넘으면 8시간을 고르게 되므로 '6시간'으로 보이지 않게 한다."""
    hours, minutes = divmod(math.ceil(value / pd.Timedelta(minutes=1)), 60)
    if not hours:
        return f"{minutes}분"
    return f"{hours}시간 {minutes}분" if minutes else f"{hours}시간"


def without_longest(runs: pd.DataFrame) -> pd.DataFrame:
    return runs.drop(index=runs["length"].idxmax())


def pick(runs: pd.DataFrame, margin: pd.Timedelta = MARGIN) -> str:
    """고를 값과 올리기 전 값. 4~12시간 제한에 걸리면 제한 앞뒤를 함께 쓴다."""
    if runs.empty:
        return "구간이 없어 계산할 수 없음"
    longest = runs["length"].max()
    raw, value = longest + margin, limited(longest, margin)
    before = span(raw) if raw == value else f"{span(raw)}, 제한하면 {span(value)}"
    return f"**{span(choice(value))}** (올리기 전 {before})"


def day_list(home: Home, kind: str) -> str:
    dates = [f"{d:%m-%d}" for d, k in home.days.items() if k == kind]
    return f"{len(dates)}일" + (f" ({', '.join(dates)})" if dates else "")


def bridged_value(home: Home) -> pd.Timedelta | None:
    """끊긴 동안에도 움직임이 없었다고 쳤을 때의 값. 계산한 값보다 클 때만 낸다."""
    if home.bridged.empty:
        return None
    value = choice(limited(home.bridged["length"].max()))
    return value if home.runs.empty or value > choice(limited(home.runs["length"].max())) else None


def look_also(home: Home) -> str:
    """계산한 값을 그대로 믿으면 안 되는 까닭. 해당할 때만 쓴다."""
    out = []
    if value := bridged_value(home):
        missing = sum(kind == "missing" for kind in home.days.values())
        out.append((f"빠진 날 {missing}일. " if missing else "") + f"끊긴 동안 움직임이 없었다면 {span(value)}")
    if home.stuck:
        out.append(f"센서가 오래 켜진 때 {home.stuck}번. 1절을 먼저 본다")
    return ". ".join(out) or "-"


def cautions(r: Result, homes: list[Home]) -> list[str]:
    """보고서 첫머리와 화면에 함께 내는 경고. A4의 것에, 기간의 앞뒤가 빈 가구를 더한다."""
    out = notices(r)
    check = "records 파일이 모두 있는지 본다. 파일이 맞다면"
    for h in homes:
        if h.first_day is None:
            continue
        if before := (h.first_day - r.first_day).days:
            out.append(f"{h.name}은 기간의 앞 {before}일에 자료가 없다. {check} {h.first_day:%m-%d}부터 기록이 시작된 것이다.")
        if after := (r.last_day - h.today).days + 1:
            out.append(f"{h.name}은 기간의 뒤 {after}일에 자료가 없거나 낮이 끝나지 않았다. {check} 그때 기록이 끝난 것이다.")
    return out


def computed(homes: list[Home]) -> list[str]:
    rows = []
    for h in homes:
        longest = rest = "-"
        if not h.runs.empty:
            top = h.runs.loc[h.runs["length"].idxmax()]
            longest, rest = f"{top['date']:%m-%d} {span(top['length'])}", pick(without_longest(h.runs))
            if top["asked"] or top["cut"]:
                longest += " (실제 길이 모름)"
        rows.append([h.name, f"{h.data_days}일", longest, pick(h.runs), rest, look_also(h)])
    return table(["가구", "자료가 있는 날", "가장 긴 무동작", "계산한 값", "가장 긴 하나를 빼면", "함께 볼 것"], rows)


def conclusion(homes: list[Home]) -> list[str]:
    rows, by_reason = [], {"first_14_days": [], "personal": [], "no_data": []}
    for h in homes:
        value, reason, *_ = decide(h.runs, h.first_day, h.today)
        by_reason[reason].append(h)
        why = "낮 무동작을 셀 수 없어 8시간을 그대로 쓴다. 까닭은 1절"
        if reason == "first_14_days":
            why = f"처음 14일은 8시간이다. 첫 기록 {h.first_day:%m-%d}, 낮이 끝난 날까지 {(h.today - h.first_day).days}일"
        elif reason == "personal":
            why = f"최근 14일로 계산했다. 자료가 있는 날 {h.data_days}일"
        if reason != "personal" and h.now != FIXED:
            why += ". 8시간은 자료로 낸 값이 아니다. 지금 설정을 바꿀 근거가 없다"
        rows.append([h.name, f"**{span(choice(value))}**", span(h.now), why])
    early, personal = by_reason["first_14_days"], by_reason["personal"]
    out = ["## 결론", "", "### 규칙대로의 값", ""]
    if len(early) == len(homes):
        out += ["**모든 가구가 8시간이다.** 아직 14일이 차지 않아 규칙의 처음 값을 그대로 쓴 것이다.", ""]
    out += table(["가구", "규칙대로의 값", "지금 설정", "까닭"], rows)
    if personal:
        out += computed(personal)
    if early:
        out += [
            "### 지금까지의 자료로 미리 계산하면",
            "",
            "규칙대로의 값이 아니다. 14일이 차지 않은 가구를 지금 있는 날만으로 미리 본 것이다.",
            "",
            *computed(early),
        ]
    if early or personal:
        out += [
            "- **값이 클수록 늦게 묻는다.** 밤이 22~7시면 12시간은 아침 10시 뒤에 움직임이 멈춘 날 **다음 날 19시에**, 8시간은 14시 뒤에 멈춘 날 다음 날 15시에 묻는다.",
            "- 가장 긴 하나를 빼서 값이 달라지면 그 구간 하나가 값을 정한 것이다. **달라지지 않아도 튼튼한 값이라는 뜻이 아니다.** 1절의 긴 무동작 세 개가 외출이었는지 모두 묻는다. "
            "둘 이상이 외출이었으면 이 보고서로는 값을 정할 수 없다. **지금 설정을 그대로 두고**, 외출을 설정하며 다시 14일을 본다.",
            "- \"실제 길이 모름\"은 더 길었을 수 있다는 뜻이다. 14일이 찼어도 더 긴 날을 아직 못 봤을 수 있다.",
            "",
        ]
    return out


def details(home: Home) -> list[str]:
    out = [f"### {home.name}", ""]
    if home.first_day is None:
        return [*out, "이 기간에 실제 모드 기록이 없다.", ""]
    if not home.days:
        return [*out, "낮이 끝난 날이 아직 없다.", ""]
    out.append(
        f"- 본 날 {min(home.days):%m-%d}~{max(home.days):%m-%d} {len(home.days)}일. 자료가 있는 날 {home.data_days}일, 빠진 날 {day_list(home, 'missing')}, "
        f"낮의 기록이 1시간 넘게 빠진 날 {day_list(home, 'part')}, 낮 내내 외출로 설정한 날 {day_list(home, 'away')}."
    )
    if home.stuck:
        out.append(f"- 동작 센서가 1시간 넘게 켜져 있던 때가 {home.stuck}번 있다. 그동안은 무동작을 셀 수 없다. 센서를 먼저 확인한다.")
    if home.runs.empty:
        return [*out, "- 낮 무동작 구간이 하나도 없어 값을 계산할 수 없다.", ""]

    if asked := int(home.bridged["asked"].sum()):
        out.append(
            f"- **실제 질문이 나간 뒤 끝난 구간 {asked}개는 실제 길이를 모른다.** 질문을 듣고 움직였거나 누가 찾아와 끝났을 수 있다. "
            "질문이 없었으면 더 길었을 수 있고, 그러면 값도 커질 수 있다."
        )
    longer = home.bridged.loc[home.bridged["length"] > home.runs["length"].max(), "length"]
    if len(longer):
        out.append(
            f"- **끊겨서 실제 길이를 모르는 구간이 {len(longer)}개 있다.** 끊긴 동안에도 움직임이 없었다면 가장 긴 것이 {span(longer.max())}이고, "
            f"그때의 값은 {span(choice(limited(longer.max())))}이다."
        )
    rows = []
    for r in home.runs.nlargest(3, "length").itertuples():
        unknown = ["질문 뒤 끝나 모름"] * r.asked + ["끊김이나 자료의 끝에 닿아 모름"] * r.cut
        rows.append([f"{r.start:%m-%d}", f"{r.start:%H:%M}~{r.end:%H:%M}", span(r.length), ", ".join(unknown) or "앎"])
    out += ["", "긴 무동작 위에서 세 개:", "", *table(["날짜", "시각", "길이", "실제 길이"], rows), "여유를 바꾸면:", ""]
    rest = without_longest(home.runs)
    return out + table(
        ["여유", "계산한 값", "가장 긴 하나를 빼면"],
        [[span(m) + (" (임시로 정한 값)" if m == MARGIN else ""), pick(home.runs, m), pick(rest, m)] for m in MARGINS],
    )


def check_section(homes: list[Home]) -> list[str]:
    text = {"asked": "질문", "unknown": "모름", "none": "없음"}
    out = [
        "## 2. 앞날로 정하고 다음 날에 맞춰 보기",
        "",
        "같은 자료로 값을 정하고 같은 자료로 재면 좋게 나오는 것이 당연하다. "
        f"그래서 자료가 있는 앞의 {TRAIN_DAYS}일 이상으로 값을 정하고, 정하는 데 쓰지 않은 바로 다음 날에 질문이 나갔을지 본다. 여유는 {span(MARGIN)}이다.",
        "",
    ]
    for h in homes:
        rows = trials(h)
        out += [f"### {h.name}", ""]
        if not rows:
            out += [f"맞춰 볼 날이 없다. 자료가 있는 날이 {TRAIN_DAYS + 1}일은 있어야 한다.", ""]
            continue
        sums = (Counter(getattr(t, which) for t in rows) for which in ("personal", "fixed"))
        personal, fixed = (f"질문이 나갔을 날 {c['asked']}일, 모르는 날 {c['unknown']}일" for c in sums)
        out += [f"맞춰 본 날은 {len(rows)}일이다. 앞날로 정한 값이면 {personal}이고, 고정 8시간이면 {fixed}이다.", ""]
        out += table(
            ["맞춰 본 날", "값을 정한 날 수", "앞날로 정한 값", "그날 가장 긴 무동작", "앞날로 정한 값이면", "고정 8시간이면"],
            [
                [f"{t.day:%m-%d}", t.used_days, span(t.value), "없음" if t.longest is None else span(t.longest), text[t.personal], text[t.fixed]]
                for t in rows
            ],
        )
    return [
        *out,
        "- **표본이 아주 작다.** 하루만 달라도 결과가 바뀐다. 어느 쪽이 낫다고 말할 근거가 되지 못한다.",
        "- 질문이 적다고 더 좋은 값인 것은 아니다. 값이 크면 질문이 줄지만, 도움이 필요할 때 묻는 것도 늦다 (결론의 예).",
        "- \"모름\"은 실제 질문 뒤에 끝났거나 기록이 끊겨, 그 값이었으면 질문이 나갔을지 알 수 없는 날이다. \"없음\"으로 세지 않는다.",
        "",
    ]


def render(r: Result, homes: list[Home] | None = None, *, demo: bool = False, made_at: dt.datetime | None = None) -> str:
    homes = homes_of(r) if homes is None else homes
    seen = [(h.today - h.first_day).days for h in homes if h.first_day]
    made = made_at or dt.datetime.now(dt.timezone(dt.timedelta(hours=9)))
    out = ["# A2 개인 기준값 제안", ""]
    if demo:
        out += ["> **지어낸 자료로 만든 연습 보고서다. 실제 결과가 아니다.**", ""]
    for line in cautions(r, homes):
        out += [f"> **먼저 확인:** {line}", ""]
    out += [
        f"만든 때 {made:%Y-%m-%d %H:%M}. 기간 {r.first_day}~{r.last_day} (한국 시간), 자료는 {r.data_end:%Y-%m-%d %H:%M}까지. 가구 {len(r.households)}곳.",
        "",
        "가구 1은 `assignments.csv`에서 `valid_from`이 가장 이른 집이다. 묻거나 바꾸기 전에 어느 집인지 팀장과 확인한다.",
        "",
        "이 보고서로 말할 수 있는 것:",
        "",
        f"- \"이 자료에서는 이랬다\"까지다. 기록이 있는 집 {len(seen)}곳, 길어야 {max(seen, default=0)}일의 자료이고, 보호자 역할을 맡은 팀원의 집이다. 어르신 댁이나 다른 집에도 맞는 값이라고 말할 수 없다.",
        "- 위험을 더 빨리 찾는다는 말은 할 수 없다. 실제 사고와 견준 자료가 아니다.",
        "- 학습 모델이 아니라 규칙이다. 최근 14일 낮의 가장 긴 무동작에 여유를 더하고, 4~12시간으로 제한한 뒤, 고를 수 있는 4·6·8·12시간 가운데 크거나 같은 가장 가까운 값으로 올린다.",
        "- 제안일 뿐이다. 기기와 서버의 값은 바뀌지 않는다. 사람이 보고 생활 시간의 \"확인 시작\"에서 고른다.",
        "",
        *conclusion(homes),
        "## 1. 가구별 까닭",
        "",
        "밤(주무시는 시간)과 외출은 그때그때의 설정대로 뺐다. 기록이 끊긴 시간은 무동작으로 세지 않았다. 생활 시각이 드러나므로 보고서를 팀 밖에 낼 때는 1절과 2절을 지운다.",
        "",
    ]
    for h in homes:
        out += details(h)
    return "\n".join([*out, *check_section(homes)])


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="A2 개인 기준값 보고서를 만든다.")
    parser.add_argument("--data", type=Path, default=HERE / "data", help="내보낸 CSV 폴더 (기본: software/ai/data)")
    parser.add_argument("--out", type=Path, default=HERE / "out", help="보고서를 둘 폴더 (기본: software/ai/out)")
    parser.add_argument("--from", dest="first", type=dt.date.fromisoformat, default=PILOT[0], help="첫날 (기본: 2026-12-30)")
    parser.add_argument("--to", dest="last", type=dt.date.fromisoformat, default=PILOT[1], help="마지막 날 (기본: 2027-01-11)")
    parser.add_argument("--demo", action="store_true", help="지어낸 자료로 연습 보고서를 만든다")
    args = parser.parse_args(argv)
    if args.first > args.last:
        parser.error("--from이 --to보다 늦습니다.")
    try:
        if args.demo:
            from a4_synthetic import demo

            with tempfile.TemporaryDirectory() as folder:
                tables = load_tables(demo(args.first).write(Path(folder)), skip_alerts=True)
        else:
            tables = load_tables(args.data, skip_alerts=True)
        result = analyze(tables, args.first, args.last)
    except InputError as error:
        print(error, file=sys.stderr)
        return 1
    homes = homes_of(result)
    args.out.mkdir(parents=True, exist_ok=True)
    path = args.out / ("A2_연습_보고서.md" if args.demo else "A2_보고서.md")
    path.write_text(render(result, homes, demo=args.demo), encoding="utf-8")
    for line in cautions(result, homes):
        print(f"먼저 확인: {line}")
    print(f"보고서를 만들었습니다: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
