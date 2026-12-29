"""A4 시범 운영 오탐·미탐 보고서를 만든다.

    software/ai/.venv/bin/python software/ai/a4_report.py          실제 자료 (software/ai/data/ → software/ai/out/)
    software/ai/.venv/bin/python software/ai/a4_report.py --demo   지어낸 자료로 연습

실행 순서와 읽는 법은 docs/A4_시범운영_분석.md에 있다. 화면에는 파일 위치와 먼저 확인할 것만 낸다.
"""

from __future__ import annotations

import argparse
import datetime as dt
import sys
import tempfile
from collections import Counter
from pathlib import Path

import pandas as pd

from a4_analysis import DANGER, PILOT, LimitRow, Result, alert_table, analyze, total
from a4_load import ALERT_KINDS, CLOSE_REASONS, InputError, load_tables

HERE = Path(__file__).resolve().parent
KIND = {"no_response": "무응답", "offline": "연결 끊김", "temp_high": "온도 높음", "temp_low": "온도 낮음", "emergency": "비상"}
REASON = {"normal": "정상", "outing": "외출", "hospital": "병원", "ems": "119 이송", "device_issue": "기기 문제", "false_alarm": "오작동"}
GROUPS = {"무응답": ("no_response",), "비상": ("emergency",), "온도": ("temp_high", "temp_low")}


def frac(n: int, d: int) -> str:
    """분자와 분모를 늘 함께 쓴다."""
    return f"{n}/{d}건 ({n / d:.0%})" if d else f"{n}/{d}건 (계산할 수 없음)"


def per_day(n: int, days: float) -> str:
    return f"{n}건 / {days:.1f}일 = 하루 {n / days:.2f}건" if days else f"{n}건 / 0일 (계산할 수 없음)"


def table(head: list[str], rows: list[list]) -> list[str]:
    return ["| " + " | ".join(head) + " |", "|" + "---|" * len(head), *("| " + " | ".join(map(str, r)) + " |" for r in rows), ""]


def clock(value: pd.Timedelta) -> str:
    minutes = int(value.total_seconds() // 60)
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


def runs_text(x: LimitRow) -> str:
    """질문이 나갔을 구간 수. 알 수 없는 구간이 있으면 늘 함께 쓴다."""
    text = f"{sum(x.runs.values())}건"
    if x.after_question:
        text += f", 질문 뒤 끝나 모름 {x.after_question}건"
    if x.unknown:
        text += f", 끊겨서 모름 {x.unknown}건"
    return text


def sure_text(sure: int, unknown: int, note: str = "") -> str:
    if not unknown:
        return str(sure)
    return f"모름 {unknown}{note}" if not sure else f"{sure}, 모름 {unknown}{note}"


def not_led(kinds: dict[str, Counter], group: tuple[str, ...]) -> str:
    """사람이 닫은 알림 가운데 병원·119로 이어지지 않은 것."""
    c = sum((kinds[k] for k in group), Counter())
    n = sum(c[f"person:{x}"] for x in REASON if x not in DANGER)
    return frac(n, n + sum(c[f"person:{x}"] for x in DANGER))


def notices(r: Result) -> list[str]:
    """보고서 첫머리와 화면에 함께 내는 경고."""
    out = []
    if len(r.households) != 2 or r.devices != 2:
        out.append(f"가구 {len(r.households)}곳, 기록이 있는 기기 {r.devices}대다. 시범 운영은 가구 2곳, 기기 2대다. 다른 가구가 섞였거나 빠진 기기가 없는지 본다.")
    lost = []
    if r.lost_sources:
        lost.append(f"알림을 만든 기록이 없는 알림 {r.lost_sources}건")
    if r.shared_gaps:
        lost.append(f"모든 기기가 함께 1시간 넘게 빈 때 {r.shared_gaps}번")
    if lost:
        out.append("records 파일이 빠졌거나 나눠 받은 날짜 사이가 비었을 수 있다: " + ", ".join(lost) + ". 파일이 맞다면 기기나 서버가 실제로 멈춘 것이다.")
    return out


def render(r: Result, *, demo: bool = False, made_at: dt.datetime | None = None) -> str:
    kinds = alert_table(r.alerts)
    everything = sum(kinds.values(), Counter())
    # 하루 수는 본 날 수와 맞게 자료 끝까지의 알림만 센다.
    until_end = r.alerts[r.alerts["moment"] <= r.data_end]
    daily = sum(alert_table(until_end).values(), Counter())
    days, known_days = sum(r.household_days.values()), sum(r.known_hours.values()) / 24
    false_alarms, closed = everything["false_alarm"], everything["closed"]
    checks = [c for u in r.units for c in u.checks]
    outcomes = Counter(c.outcome for c in checks)
    now = next(x for x in r.limits if x.hours == 8)
    seen = f"본 날 {days:.1f}일 (기록이 있는 날 {known_days:.1f}일, 끊긴 날 {max(days - known_days, 0):.1f}일)"

    out = ["# A4 시범 운영 오탐·미탐 분석", ""]
    if demo:
        out += ["> **지어낸 자료로 만든 연습 보고서다. 실제 결과가 아니다.**", ""]
    for line in notices(r):
        out += [f"> **먼저 확인:** {line}", ""]
    made = made_at or dt.datetime.now(dt.timezone(dt.timedelta(hours=9)))
    out += [
        f"만든 때 {made:%Y-%m-%d %H:%M}. 기간 {r.first_day}~{r.last_day} (한국 시간), 자료는 {r.data_end:%Y-%m-%d %H:%M}까지. 가구 {len(r.households)}곳, 기록이 있는 기기 {r.devices}대.",
        "",
        "## 결론",
        "",
        f"- 실제 알림은 {everything['all']}건이다. 닫힌 알림 가운데 오작동은 {frac(false_alarms, closed)}이다. 하루 오탐 수는 {per_day(daily['false_alarm'], days)}이다 (가구마다 본 날을 더해 나눴다).",
        f"- 사람이 닫은 무응답 알림 가운데 병원·119로 이어지지 않은 것은 {not_led(kinds, GROUPS['무응답'])}이다.",
        f"- 기록으로 찾은 미탐 의심은 {len(r.suspects)}건이다. 기록이 끊겨 무동작이었는지 알 수 없는 구간이 {r.counts['idle_unknown']}개 더 있다. 기록에 없는 사고는 여기서 알 수 없다 (6절).",
        "- 무동작 기준마다 질문이 나갔을 구간: " + "; ".join(f"{x.hours}시간 {runs_text(x)}" for x in r.limits) + ".",
        f"- 가구 {len(r.households)}곳, {seen}의 자료다. \"이 자료에서는 이랬다\"까지만 말할 수 있고, 다른 가구에도 맞는 값이라고 말할 수 없다.",
        "",
        "## 1. 자료",
        "",
    ]
    rows = []
    for h in r.households:
        units = [u for u in r.units if u.household == h]
        whole = r.household_days[h] * 24
        rows.append([
            h, f"{r.household_days[h]:.1f}", f"{r.known_hours[h]:.1f}", f"{max(whole - r.known_hours[h], 0):.1f}",
            f"{sum(total(u.away) / pd.Timedelta(hours=1) for u in units):.1f}",
            max(sum(u.boots for u in units) - len(units), 0), sum(u.stuck for u in units),
        ])
    out += table(["가구", "본 날 수", "기록이 있는 시간", "끊긴 시간", "외출 설정 시간", "다시 켜진 횟수", "센서가 1시간 넘게 켜져 있던 횟수"], rows)
    out += [
        "- 본 날 수는 가구 배정 뒤 첫 실제 모드 기록부터 자료 끝(또는 배정 끝)까지다. 끊긴 시간도 들어간다.",
        "- 끊긴 시간은 기록이 없거나 빠졌을 수 있는 5분 칸이다. 움직임이 없던 시간으로 세지 않았다.",
        "- 동작 센서가 오래 켜져 있으면 그동안 무동작을 셀 수 없다. 0이 아니면 센서를 확인한다.",
        f"- 시험 알림 {r.test_alerts}건은 뺐다.",
    ]
    out += [f"- {h}: 배정됐지만 이 기간에 실제 모드 기록이 없다. 날 수와 무동작 계산에서 빠졌다." for h in r.silent]
    out += ["", "생활 시간 설정 (기준 견주기는 그때그때의 밤과 외출을 그대로 쓰고, 확인 시작 시간만 바꿨다):", ""]
    rows = []
    for h in r.households:
        mine = r.settings[r.settings["household"] == h].sort_values("valid_from", kind="stable", na_position="first")
        for s in mine.itertuples():
            rows.append([
                h, "처음" if pd.isna(s.valid_from) else f"{s.valid_from:%m-%d %H:%M}부터", f"{clock(s.night_from)}~{clock(s.night_to)}",
                f"{s.idle_limit_min / 60:g}시간", "없음" if pd.isna(s.away_until) else f"{s.away_until:%m-%d %H:%M}까지",
            ])
    out += table(["가구", "적용", "주무시는 시간", "확인 시작", "외출·부재"], rows)

    out += ["## 2. 오탐", "", "### 2.1 알림 수와 닫은 쪽", ""]
    columns = ["all", "open", "person", "auto", "operator", "none"]
    rows = [[KIND[k], *(kinds[k][c] for c in columns)] for k in ALERT_KINDS]
    rows.append(["**합계**", *(everything[c] for c in columns)])
    out += table(["종류", "알림", "아직 안 닫힘", "사람이 닫음", "서버가 자동으로 닫음", "운영자가 SQL로 닫음", "종료 기록 없음"], rows)
    out += ["### 2.2 종료 사유 (닫힌 알림 모두)", ""]
    columns = [*CLOSE_REASONS, "no_reason"]
    rows = [[KIND[k], *(kinds[k][c] for c in columns), kinds[k]["closed"]] for k in ALERT_KINDS]
    rows.append(["**합계**", *(everything[c] for c in columns), closed])
    out += table(["종류", *REASON.values(), "사유 없음", "닫힌 알림"], rows)
    out += ["### 2.3 종료 사유 (사람이 고른 것만)", ""]
    rows = [[KIND[k], *(kinds[k][f"person:{c}"] for c in CLOSE_REASONS), kinds[k]["person"]] for k in ALERT_KINDS]
    rows.append(["**합계**", *(everything[f"person:{c}"] for c in CLOSE_REASONS), everything["person"]])
    out += table(["종류", *REASON.values(), "사람이 닫음"], rows)
    out += ["### 2.4 오탐 비율", ""]
    out += table(["재는 법", "값"], [
        ["오작동 / 닫힌 알림 (대시보드 통계와 같은 정의)", frac(false_alarms, closed)],
        ["오작동 / 사람이 닫은 알림", frac(everything["person:false_alarm"], everything["person"])],
        *([f"{name}: 병원·119로 이어지지 않은 알림 / 사람이 닫은 알림", not_led(kinds, group)] for name, group in GROUPS.items()),
        ["하루 오탐 수 (오작동)", per_day(daily["false_alarm"], days)],
        ["하루 알림 수 (모든 종류)", per_day(daily["all"], days)],
    ])
    if late := everything["all"] - daily["all"]:
        out += [f"- 자료 끝 뒤에 생긴 알림 {late}건은 하루 수에서만 뺐다.", ""]
    led = sum(everything[x] - everything[f"person:{x}"] for x in DANGER)
    if led:
        out += [f"- 병원·119로 닫혔지만 사람의 종료 기록이 없는 알림 {led}건은 셋째~다섯째 줄에 없다.", ""]
    rows = []
    for h in r.households:
        c = sum(alert_table(r.alerts[r.alerts["household"] == h]).values(), Counter())
        d = sum(alert_table(until_end[until_end["household"] == h]).values(), Counter())
        rows.append([h, c["all"], frac(c["false_alarm"], c["closed"]), per_day(d["false_alarm"], r.household_days[h])])
    out += table(["가구", "알림", "오작동 / 닫힌 알림", "하루 오탐 수"], rows)
    out += [
        "- 오작동만 세면 오탐이 적어 보일 수 있다. 외출이나 낮잠으로 생긴 무응답은 보통 외출·정상으로 닫히기 때문이다. 그래서 무응답 줄을 함께 본다.",
        "- 병원·119로 이어지지 않았다고 해서 필요 없는 알림이었다는 뜻은 아니다. 사유는 정상·외출·기기 문제·오작동 가운데 하나다.",
        "- 연결 끊김은 실제로 끊긴 것을 알린 것이라 이 비율을 내지 않는다.",
        "",
        "### 2.5 확인 질문 (알림 전 단계)",
        "",
    ]
    no_response = [c for c in checks if c.outcome == "no_response"]
    out += table(["항목", "수"], [
        ["확인 질문", f"{len(checks)}번"],
        ["버튼으로 답함", frac(outcomes["ok"], len(checks))],
        ["무응답 알림으로 넘어감", frac(outcomes["no_response"], len(checks))],
        ["끝을 모름 (다시 켜짐, 비상, 기록 빠짐)", frac(outcomes["unknown"], len(checks))],
        ["무응답 가운데 늦게라도 버튼을 누름", frac(sum(c.late_ok for c in no_response), len(no_response))],
        ["무응답 가운데 질문 중에 움직임이 잡힘", frac(sum(c.moved for c in no_response), len(no_response))],
    ])

    what = Counter(s.what for s in r.suspects)
    c = r.counts
    out += ["## 3. 미탐 의심", "", "기록으로 찾을 수 있는 네 가지만 봤다. 의심이지 확정이 아니다. 하나씩 7절의 시각으로 확인한다.", ""]
    idle = what["무동작인데 확인 질문 없음"]
    temp = what["온도가 30분 넘게 벗어났는데 온도 사건 없음"]
    out += table(["찾은 것", "의심", "견준 수", "의심에서 뺀 것"], [
        ["확인 시작 시간을 넘긴 무동작인데 확인 질문이 없음", idle, f"무동작 {idle + c['idle_asked'] + c['idle_busy']}건", f"이미 확인·알림 중 {c['idle_busy']}"],
        ["알림이 필요한 사건인데 서버 알림이 없음", what["알림이 필요한 사건인데 알림 없음"], f"사건 {c['events']}건", f"앞 비상 알림에 합쳐짐 {c['events_merged']}"],
        ["1시간 넘게 끊겼는데 끊김 알림이 없음", what["1시간 넘게 끊겼는데 끊김 알림 없음"], f"끊김 {c['offline']}건", f"외출 설정 중 {c['offline_away']}"],
        ["33℃ 이상·15℃ 이하가 30분 넘었는데 온도 사건이 없음", temp, f"온도 사건 {c['temp_events']}건", "-"],
    ])

    out += [
        f"- 이 밖에 기록이 끊겨 무동작이었는지 알 수 없는 구간이 {c['idle_unknown']}개 있다. 의심에도 견준 수에도 넣지 않았다.",
        "",
        "## 4. 무동작 기준 견주기",
        "",
        "같은 기록에서 확인 시작 시간만 바꾸면 질문이 나갔을 무동작 구간의 수다. 실제로 그렇게 운영한 결과가 아니다.",
        "",
    ]
    out += table(
        ["기준", *r.households, "합계", "하루 (기록이 있는 날)", "질문 횟수 최대", "질문 뒤 끝나 모름", "끊겨서 모름",
         "실제 무응답 알림: 병원·119 아님", "실제 무응답 알림: 병원·119"],
        [
            [f"{x.hours}시간" + {8: " (기본값)", 10: " (지금 고를 수 없음)"}.get(x.hours, ""), *x.runs.values(), sum(x.runs.values()),
             f"{sum(x.runs.values()) / known_days:.2f}" if known_days else "-", x.most, x.after_question, x.unknown,
             sure_text(x.harmless, x.harmless_unknown), sure_text(x.danger, x.danger_unknown, " (늦어질 수 있음)")]
            for x in r.limits
        ],
    )
    out += [
        "- **줄이는 쪽(4·6시간):** 마지막 두 칸은 실제로 있었던 알림만 센 것이라 늘 수 없다. 늘어난 질문이 무응답 알림이 됐을지는 이 자료로 알 수 없다. 오탐이 늘 수 있다.",
        "- **늘리는 쪽(10·12시간):** 실제보다 적게 나올 수 있다. \"질문 뒤 끝나 모름\"은 실제 질문이 나간 뒤 그 기준에 못 미치고 끝난 구간이다. 질문을 듣고 움직였거나 누가 찾아와 끝났을 수 있어, 질문이 없었으면 더 이어졌을지 모른다.",
        "- \"끊겨서 모름\"은 끊긴 동안에도 움직임이 없었다면 기준을 넘겼을 구간이다.",
        "- \"질문 횟수 최대\"는 물을 때마다 버튼만 누르고 다시 움직이지 않은 경우다. 답한 뒤 움직였으면 이보다 적다.",
        f"- 알림이 닫히지 않은 동안에는 기기가 묻지 않는다. 그런 구간은 8시간 줄에 {now.busy}건 들어 있다.",
        "- 10시간은 견주려고 넣었다. 지금 앱과 기기에서는 4·6·8·12시간만 고를 수 있다.",
        *unplaced(r),
        f"- 확인: 기록에 남은 실제 확인 질문은 {len(checks)}번이다. 모든 가구가 내내 8시간이었으면 8시간 줄의 합계와 비슷해야 한다. 많이 다르면 설정 변경, 끊긴 시간, 7절을 먼저 본다.",
        "",
        "## 5. 하드웨어 담당에게 낼 조정안의 근거",
        "",
        *advice(r, seen, checks, no_response, idle),
        "",
        "## 6. 이 자료로 알 수 없는 것",
        "",
        "- **기록이 남지 않은 사고.** 쓰러졌지만 센서가 움직임을 잡았거나, 사고 뒤 8시간이 되기 전에 발견됐거나, 비상 버튼을 누르지 못한 일은 기록에 없다. 보호자·담당자에게 따로 물어야 한다.",
        "- **실제 미탐 비율.** 실제 사고가 모두 몇 건이었는지 모르므로 분모가 없다. 3절은 건수만 말할 수 있다.",
        "- **움직인 사람과 까닭.** 센서는 누가 움직였는지, 외출인지 낮잠인지 구분하지 못한다. 외출은 앱에 설정한 것만 안다.",
        "- **끊긴 동안의 일.** 기록이 없는 시간에는 움직임이 있었는지 모른다.",
        "- **종료 사유가 맞는지.** 사유는 닫은 사람이 고른 것이다. 서버가 자동으로 닫은 알림은 사람이 확인하지 않았다.",
        "- **밤의 일.** 주무시는 시간에는 기기가 무동작을 판정하지 않는다. 비상 버튼과 온도만 본다.",
        "",
        "## 7. 확인할 구간",
        "",
        "생활 시각이 드러난다. 보고서를 팀 밖에 낼 때는 이 절과 1절의 생활 시간 표를 지운다.",
        "",
    ]
    if r.suspects:
        out += table(["가구", "내용", "시작", "끝"], [[s.household, s.what, f"{s.start:%m-%d %H:%M}", f"{s.end:%m-%d %H:%M}"] for s in sorted(r.suspects, key=lambda s: (s.household, s.start))])
    else:
        out += ["없음", ""]
    return "\n".join(out)


def unplaced(r: Result) -> list[str]:
    """견주기에 넣지 못한 무응답 알림. 없으면 빈 목록."""
    names = {"harmless": "병원·119로 이어지지 않은 무응답 알림", "danger": "병원·119로 끝난 무응답 알림"}
    return [
        f"- {name} {r.outcomes[k]}건 가운데 {r.outcomes[f'{k}_unplaced']}건은 기록이 끊겨 기준 견주기에 넣지 못했다."
        for k, name in names.items() if r.outcomes[f"{k}_unplaced"]
    ]


def advice(r: Result, seen: str, checks: list, no_response: list, idle: int) -> list[str]:
    """값을 정해 주지 않고, 정할 때 볼 사실만 낸다. 이 절만 떼어 내도 읽히게 쓴다."""
    by = {x.hours: x for x in r.limits}
    base = by[8]
    n = sum(base.runs.values())
    danger = r.outcomes["danger"]
    out = [
        f"가구 {len(r.households)}곳, {seen}의 자료에서 센 사실이다. 값은 하드웨어 담당과 함께 정한다 (PRD D7).",
        "10·12시간의 수는 실제보다 적게 나올 수 있다. 실제 질문이 나간 뒤 끝난 구간은 질문이 없었으면 더 이어졌을 수 있어 \"모름\"으로 따로 센다.",
        "",
        f"- 지금 기본값 8시간: 질문이 나갔을 구간 {runs_text(base)}.",
    ]
    for hours in (4, 6):
        more = sum(by[hours].runs.values()) - n
        out.append(
            f"- {hours}시간으로 줄이면: {runs_text(by[hours])}. "
            + (f"늘어난 질문 {more}건이 무응답 알림이 됐을지는 이 자료로 알 수 없다. 오탐이 늘 수 있다." if more else "이 자료에서는 늘어난 질문이 없다.")
        )
    for hours in (10, 12):
        x = by[hours]
        text = f"- {hours}시간으로 늘리면: {n}건 → {runs_text(x)}."
        if placed := x.danger + x.danger_unknown:
            text += f" 병원·119로 끝난 무응답 알림 {placed}건"
            if not x.danger:
                text += "은 모른다(늦어질 수 있음)."
            elif x.danger_unknown:
                text += f" 가운데 {x.danger}건은 질문이 더 늦게 나갔을 것이고, {x.danger_unknown}건은 모른다(늦어질 수 있음)."
            else:
                text += "은 질문이 더 늦게 나갔을 것이다."
        out.append(text)
    out += unplaced(r)
    if not danger:
        out.append("- 병원·119로 끝난 무응답 알림이 없다. 그래서 기준을 늘려도 안전한지, 줄이면 더 일찍 찾는지는 이 자료로 말할 수 없다.")
    if no_response:
        moved = sum(c.moved for c in no_response)
        out.append(
            f"- 무응답 {len(no_response)}건 가운데 질문 중에 움직임이 잡힌 것이 {moved}건이다."
            + (" 질문 중 움직임을 답으로 볼지 함께 의논할 거리다 (지금 펌웨어는 버튼만 답으로 본다)." if moved else "")
        )
    if not checks:
        out.append("- 확인 질문이 한 번도 없었다. 질문 간격과 횟수는 이 자료로 평가할 수 없다.")
    if idle:
        out.append(f"- 기준을 넘겼는데 질문 기록이 없는 구간이 {idle}건이다. 값을 바꾸기 전에 펌웨어가 왜 묻지 않았는지 먼저 본다.")
    if r.counts["idle_unknown"]:
        out.append(f"- 기록이 끊겨 무동작이었는지 알 수 없는 구간이 {r.counts['idle_unknown']}개다. 판정값보다 연결을 먼저 볼 근거가 된다.")
    return out


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="A4 시범 운영 오탐·미탐 보고서를 만든다.")
    parser.add_argument("--data", type=Path, default=HERE / "data", help="내보낸 CSV 폴더 (기본: software/ai/data)")
    parser.add_argument("--out", type=Path, default=HERE / "out", help="보고서를 둘 폴더 (기본: software/ai/out)")
    parser.add_argument("--from", dest="first", type=dt.date.fromisoformat, default=PILOT[0], help="첫날 (기본: 2026-12-30)")
    parser.add_argument("--to", dest="last", type=dt.date.fromisoformat, default=PILOT[1], help="마지막 날 (기본: 2027-01-11)")
    parser.add_argument("--no-alerts", action="store_true", help="기간 안에 알림이 정말 한 건도 없었을 때")
    parser.add_argument("--demo", action="store_true", help="지어낸 자료로 연습 보고서를 만든다")
    args = parser.parse_args(argv)
    if args.first > args.last:
        parser.error("--from이 --to보다 늦습니다.")
    try:
        if args.demo:
            from a4_synthetic import demo

            with tempfile.TemporaryDirectory() as folder:
                tables = load_tables(demo(args.first).write(Path(folder)))
        else:
            tables = load_tables(args.data, no_alerts=args.no_alerts)
        result = analyze(tables, args.first, args.last)
    except InputError as error:
        print(error, file=sys.stderr)
        return 1
    args.out.mkdir(parents=True, exist_ok=True)
    path = args.out / ("A4_연습_보고서.md" if args.demo else "A4_보고서.md")
    path.write_text(render(result, demo=args.demo), encoding="utf-8")
    for line in notices(result):
        print(f"먼저 확인: {line}")
    print(f"보고서를 만들었습니다: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
