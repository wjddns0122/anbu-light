/// 생활 시간(F14) 값을 화면 글자로 바꾸고, 저장 전에 값을 검사한다.
/// 검사 규칙은 서버(B14 `update_household_settings`)와 같다.
library;

import '../../alerts/data/alert_presenter.dart' show hm, kst, md, span, subj;
import '../domain/life_settings.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// 0시부터 [minute]분 → "06:30"
String clockText(int minute) => '${_two(minute ~/ 60)}:${_two(minute % 60)}';

/// 0시부터 [minute]분을 말로 → "밤 10시", "아침 6시 30분", "새벽 1시"
String spokenTime(int minute) {
  final h = minute ~/ 60;
  final m = minute % 60;
  final part = switch (h) {
    0 => '밤',
    < 6 => '새벽',
    < 12 => '아침',
    < 18 => '낮',
    < 21 => '저녁',
    _ => '밤',
  };
  final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
  return '$part $h12시${m == 0 ? '' : ' $m분'}';
}

/// "23:00~06:30"
String nightRangeText(int from, int to) =>
    '${clockText(from)}~${clockText(to)}';

/// 정시끼리면 "22~7시", 아니면 "23:00~06:30" (활동 탭 범례)
String nightRangeShort(int from, int to) => from % 60 == 0 && to % 60 == 0
    ? '${from ~/ 60}~${to ~/ 60}시'
    : nightRangeText(from, to);

/// 설정(C5) 줄의 요약: "23:00~06:30 · 8시간". 외출 중이면 화면이 아래 줄에 따로 쓴다.
String lifeSummary(LifeSettings s) =>
    '${nightRangeText(s.nightFrom, s.nightTo)} · ${span(s.idleLimit)}';

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// "12월 28일(일)" (한국 시간)
String dayText(DateTime t) {
  final k = kst(t);
  return '${k.month}월 ${k.day}일(${_weekdays[k.weekday - 1]})';
}

/// "12월 28일(일) 18:00까지"
String awayUntilText(DateTime until) => '${dayText(until)} ${hm(until)}까지';

/// 주무시는 시간이 맞지 않으면 그 까닭, 맞으면 null
String? nightError(int from, int to) {
  if (from % timeStepMin != 0 || to % timeStepMin != 0) {
    return '시각은 10분 단위로 골라 주세요.';
  }
  final length = nightLengthOf(from, to);
  if (length < nightMinMin || length > nightMaxMin) {
    return '주무시는 시간은 3시간에서 14시간 사이로 정해 주세요. '
        '지금은 ${span(Duration(minutes: length))}이에요.';
  }
  return null;
}

/// 확인 시작이 깨어 계신 시간 안에 오지 않으면 그 까닭, 맞으면 null.
/// 주무시는 시간 자체가 틀리면 [nightError]만 보이도록 null.
String? idleError(int from, int to, int idleLimitMin) {
  if (nightError(from, to) != null || idleFitsDay(from, to, idleLimitMin)) {
    return null;
  }
  final night = Duration(minutes: nightLengthOf(from, to));
  return '주무시는 시간이 ${span(night)}이라 확인 시작 '
      '${span(Duration(minutes: idleLimitMin))}이면 깨어 계신 동안 여쭤보지 못해요. '
      '더 짧게 골라 주세요.';
}

/// 외출 끝 시각이 맞지 않으면 그 까닭, 맞으면 null
String? awayError(DateTime until, DateTime now) {
  if (!until.isAfter(now)) return '외출이 끝나는 때가 이미 지났어요. 다시 골라 주세요.';
  if (until.isAfter(now.add(const Duration(days: awayMaxDays)))) {
    return '외출·부재는 $awayMaxDays일 안으로 정해 주세요.';
  }
  return null;
}

/// 누가 언제 바꿨는지 (C6 아래)
String changedText(LifeSettings s) {
  if (!s.ready) return '아직 서버에 준비되지 않아 기본값을 보여 드려요.';
  final at = s.updatedAt;
  if (at == null) return '아직 바꾸지 않은 기본값이에요.';
  final when = '${md(at)} ${hm(at)}';
  final by = s.updatedBy?.trim() ?? '';
  return by.isEmpty ? '$when에 바꿨어요' : '${subj(by)} $when에 바꿨어요';
}
