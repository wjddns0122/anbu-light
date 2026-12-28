/// 생활 시간 설정 (F14, 서버 B14 `household_settings`, 기기 H14).
/// 어르신마다 생활이 달라 가구마다 정한다. 기본값은 정하기 전의 고정값과 같다.
/// 시각은 모두 한국 시간이고, 하루의 시각은 0시부터 센 분으로 다룬다.
library;

/// 기본 주무시는 시간 22:00~07:00
const defaultNightFrom = 22 * 60;
const defaultNightTo = 7 * 60;

/// 기본 확인 시작 8시간
const defaultIdleLimitMin = 480;

/// 확인 시작으로 고를 수 있는 값 (4·6·8·12시간, 서버 check와 같다)
const idleLimitChoices = [240, 360, 480, 720];

/// 시각은 10분 단위
const timeStepMin = 10;

/// 주무시는 시간 길이는 3~14시간 (자정을 넘어도 된다)
const nightMinMin = 3 * 60;
const nightMaxMin = 14 * 60;

/// 외출·부재는 지금부터 30일 안
const awayMaxDays = 30;

/// 빠른 선택이 끝나는 시각 (한국 시간 18시)
const awayEndHour = 18;

const _dayMin = 24 * 60;
const _kstOffset = Duration(hours: 9);

/// [t]를 한국 시간 벽시계로 (UTC 값에 9시간을 더한 것)
DateTime _kst(DateTime t) => t.toUtc().add(_kstOffset);

/// [t]의 한국 시간 0시부터 센 분
int kstMinuteOf(DateTime t) {
  final k = _kst(t);
  return k.hour * 60 + k.minute;
}

/// [t]가 든 날(한국 시간)에서 [days]일 뒤의 [minute]분 (UTC 순간)
DateTime kstDayAt(DateTime t, {int days = 0, required int minute}) {
  final k = _kst(t);
  return DateTime.utc(
    k.year,
    k.month,
    k.day + days,
  ).add(Duration(minutes: minute)).subtract(_kstOffset);
}

/// [from]부터 [to]까지의 길이(분). 자정을 넘으면 다음 날까지 센다. 같으면 0.
int nightLengthOf(int from, int to) => (to - from) % _dayMin;

/// 확인 시작이 깨어 계신 시간(24시간 - 밤) 안에 오는지 (서버 check와 같다).
/// 기기는 일어나시는 때부터 무동작을 다시 세고 밤에는 여쭤보지 않으므로,
/// 밤 + 확인 시작이 24시간 이상이면 무응답 확인이 시작되지 않는다.
bool idleFitsDay(int from, int to, int idleLimitMin) =>
    nightLengthOf(from, to) + idleLimitMin < _dayMin;

/// [from]~[to]에서 [minute]분이 밤인지 (끝은 들지 않는다)
bool isNightMinuteOf(int from, int to, int minute) {
  final m = minute % _dayMin;
  return from <= to ? m >= from && m < to : m >= from || m < to;
}

class LifeSettings {
  const LifeSettings({
    this.nightFrom = defaultNightFrom,
    this.nightTo = defaultNightTo,
    this.idleLimitMin = defaultIdleLimitMin,
    this.awayUntil,
    this.awayEndedAt,
    this.updatedAt,
    this.updatedBy,
    this.ready = true,
  });

  /// 아직 정하지 않은 가구 (서버에 행이 없다)
  static const defaults = LifeSettings();

  /// 서버에 이 기능이 아직 없다. 기본값을 읽기 전용으로 보인다.
  static const notReady = LifeSettings(ready: false);

  /// 주무시는 시간 시작·끝 (한국 시간 0시부터 분)
  final int nightFrom;
  final int nightTo;

  /// 낮에 움직임이 이만큼(분) 없으면 여쭤본다
  final int idleLimitMin;

  /// 외출·부재가 끝나는 순간. null이면 집에 계신다.
  final DateTime? awayUntil;

  /// 앱에서 일찍 끝냈거나 다른 값을 바꾸며 옮겨 적은, 지난 부재가 끝난 때 (서버가 적는다)
  final DateTime? awayEndedAt;

  /// 마지막으로 바꾼 때와 사람 이름. 바꾼 적이 없으면 null.
  final DateTime? updatedAt;
  final String? updatedBy;

  /// 서버에 이 기능이 있는지
  final bool ready;

  Duration get idleLimit => Duration(minutes: idleLimitMin);

  /// 주무시는 시간 길이(분)
  int get nightLength => nightLengthOf(nightFrom, nightTo);

  bool isAway(DateTime now) => awayUntil != null && awayUntil!.isAfter(now);

  /// 마지막 부재가 끝난 때. 부재를 쓴 적이 없거나 아직 부재 중이면 null.
  /// 서버는 연결 끊김을 이때부터 다시 센다 (B14 6절).
  DateTime? lastAwayEnd(DateTime now) {
    if (isAway(now)) return null;
    final (until, ended) = (awayUntil, awayEndedAt);
    if (until == null || ended == null) return until ?? ended;
    return until.isAfter(ended) ? until : ended;
  }

  /// [now]가 주무시는 시간인지
  bool isNightAt(DateTime now) =>
      isNightMinuteOf(nightFrom, nightTo, kstMinuteOf(now));

  /// 0시부터 [hour]시 칸(한 시간)이 주무시는 시간에 조금이라도 걸치는지
  bool nightTouchesHour(int hour) =>
      isNightMinuteOf(nightFrom, nightTo, hour * 60) ||
      isNightMinuteOf(nightFrom, nightTo, hour * 60 + 59);

  /// [now] 바로 앞(같거나 이른) 일어나시는 시각. 기기는 이때부터 시간을 다시 센다.
  DateTime lastWake(DateTime now) {
    final today = kstDayAt(now, minute: nightTo);
    return today.isAfter(now)
        ? kstDayAt(now, days: -1, minute: nightTo)
        : today;
  }

  /// [now] 다음(늦은) 일어나시는 시각. 밤에 보낸 음성을 이때 튼다 (F12 B12)
  DateTime nextWake(DateTime now) {
    final today = kstDayAt(now, minute: nightTo);
    return today.isAfter(now) ? today : kstDayAt(now, days: 1, minute: nightTo);
  }

  /// [now] 다음(늦은) 주무시는 시작 시각
  DateTime nextNight(DateTime now) {
    final today = kstDayAt(now, minute: nightFrom);
    return today.isAfter(now)
        ? today
        : kstDayAt(now, days: 1, minute: nightFrom);
  }

  /// 저장할 값만 바꾼다. 외출을 끝내려면 [clearAway].
  LifeSettings copyWith({
    int? nightFrom,
    int? nightTo,
    int? idleLimitMin,
    DateTime? awayUntil,
    bool clearAway = false,
  }) => LifeSettings(
    nightFrom: nightFrom ?? this.nightFrom,
    nightTo: nightTo ?? this.nightTo,
    idleLimitMin: idleLimitMin ?? this.idleLimitMin,
    awayUntil: clearAway ? null : awayUntil ?? this.awayUntil,
    awayEndedAt: awayEndedAt,
    updatedAt: updatedAt,
    updatedBy: updatedBy,
    ready: ready,
  );
}

/// 외출·부재 빠른 선택 (C6)
enum AwayChoice {
  /// 오늘 18시. 지났으면 고를 수 없다.
  tonight('오늘 저녁까지'),

  /// 내일 18시
  tomorrow('내일까지'),

  /// 3일 뒤 18시
  threeDays('3일'),

  /// 날짜와 시각을 고른다
  pick('날짜 고르기');

  const AwayChoice(this.label);

  final String label;

  /// [now]에 고를 수 있는 것. 18시가 지나면 "오늘 저녁까지"는 없다.
  static List<AwayChoice> at(DateTime now) => [
    for (final c in values)
      if (c == pick || c.untilFrom(now) != null) c,
  ];

  /// 이 선택의 끝 시각. [pick]은 고른 값을 따로 쓰므로, 지난 [tonight]은 고를 수 없으므로 null.
  DateTime? untilFrom(DateTime now) => switch (this) {
    tonight => switch (kstDayAt(now, minute: awayEndHour * 60)) {
      final today when today.isAfter(now) => today,
      _ => null,
    },
    tomorrow => kstDayAt(now, days: 1, minute: awayEndHour * 60),
    threeDays => kstDayAt(now, days: 3, minute: awayEndHour * 60),
    pick => null,
  };

  /// [until]과 끝 시각이 같은 빠른 선택. 없으면 [pick].
  static AwayChoice of(DateTime until, DateTime now) {
    for (final c in [tonight, tomorrow, threeDays]) {
      if (c.untilFrom(now) == until) return c;
    }
    return pick;
  }
}
