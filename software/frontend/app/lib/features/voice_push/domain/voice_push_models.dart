/// 음성 바로 보내기 (F12). 보호자가 녹음해 보내면 어르신 기기가 받자마자 (띵동 소리 뒤) 튼다.
/// 확인 질문용 가족 음성(F9, `voice_messages`)과는 따로다.
library;

/// 녹음할 수 있는 길이 (서버 `duration_ms` 1000~30000)
const voicePushLimit = Duration(seconds: 30);

/// 기기는 고정 크기로 트므로 앱이 가장 큰 소리를 0.9 FS(32768 × 0.9)로 맞춰 올린다.
const voicePushPeak = 29491;

/// 이 시간 안에 기기가 받지 못하면 서버가 더는 주지 않는다 (못 틀었어요).
const voicePushExpiry = Duration(hours: 24);

/// 기기가 가져간 뒤 재생 소식이 없으면 서버가 다시 주는 시간과, 주는 횟수
const voicePushRedeliverAfter = Duration(seconds: 120);
const voicePushMaxAttempts = 3;

/// 기기가 가져간 뒤 틀기까지 걸릴 수 있는 시간 (연결과 띵동 소리)
const voicePushStartMargin = Duration(seconds: 30);

/// 재생이 끝난 뒤 어르신이 버튼을 누르면 "들으셨어요"가 되는 시간
const voicePushHeardWindow = Duration(seconds: 30);

/// 밤에 보내면 다음 날 이 시각(한국 시간)에 튼다.
const voicePushMorningHour = 7;

/// 이 시각(한국 시간)부터 아침까지는 언제 틀지 묻는다 (B12).
const voicePushNightHour = 22;

/// 화면에 보일 전달 단계. 서버 행의 시각 열에서 정한다 (F12 약속 "앱 상태 표시").
enum VoicePushStatus {
  /// 서버에 남겼고 기기가 아직 가져가지 않았다
  sending,

  /// 밤에 보내 아침 7시를 기다린다 (`play_after`가 앞날)
  scheduled,

  /// 기기가 가져갔다 (띵동 뒤 받으면서 튼다)
  delivered,

  /// 기기가 끝까지 틀었다
  played,

  /// 재생 뒤 30초 안에 어르신이 버튼을 눌렀다
  heard,

  /// 기기가 틀지 못했다고 알렸다 (3번째 실패)
  failed,

  /// 기기가 가져갔지만 재생 소식이 없고, 서버도 더는 다시 주지 않는다
  unconfirmed,

  /// 24시간 동안 기기가 가져가지 않았다
  expired,
}

/// 보낸 음성 하나 (`voice_pushes` 행)
class VoicePush {
  const VoicePush({
    required this.id,
    required this.createdAt,
    required this.playAfter,
    required this.duration,
    this.deliveredAt,
    this.playedAt,
    this.heardAt,
    this.failedAt,
    this.attempts = 0,
    this.by,
  });

  final String id;
  final DateTime createdAt;

  /// 이 시각 뒤에만 기기에 준다
  final DateTime playAfter;
  final Duration duration;

  /// 기기가 마지막으로 가져간 시각
  final DateTime? deliveredAt;
  final DateTime? playedAt;
  final DateTime? heardAt;
  final DateTime? failedAt;

  /// 기기에 준 횟수
  final int attempts;

  /// 보낸 보호자의 이름 (별칭). 정하지 않았으면 null.
  final String? by;

  /// 약속의 순서 그대로: 실패 > 들으셨어요 > 재생 > 받음 > 24시간 지남 > 보내는 중(아침 대기).
  /// 받았는데 재생 소식 없이 서버가 다시 주기를 멈췄으면 "받음"으로 두지 않고 따로 알린다.
  VoicePushStatus statusAt(DateTime now) {
    if (failedAt != null) return VoicePushStatus.failed;
    if (heardAt != null) return VoicePushStatus.heard;
    if (playedAt != null) return VoicePushStatus.played;
    final old = now.difference(createdAt) > voicePushExpiry;
    if (deliveredAt != null) {
      final gaveUp = old || attempts >= voicePushMaxAttempts;
      return gaveUp && !_mayHearSoonAt(now)
          ? VoicePushStatus.unconfirmed
          : VoicePushStatus.delivered;
    }
    if (old) return VoicePushStatus.expired;
    // 바로 틀기는 서버가 두 시각을 같게 넣는다. 폰 시계가 늦어도 아침 대기로 보지 않는다.
    return playAfter.isAfter(createdAt) && playAfter.isAfter(now)
        ? VoicePushStatus.scheduled
        : VoicePushStatus.sending;
  }

  /// 받은 지 얼마 안 돼 지금 틀고 있을 수 있는지. 기기가 확인 질문 중이면 받고도 틀지 않으므로
  /// 이 시간이 지나면 틀고 있다고 하지 않는다.
  bool mayBePlayingAt(DateTime now) =>
      deliveredAt != null &&
      now.isBefore(deliveredAt!.add(duration + voicePushStartMargin));

  /// 재생 소식이 아직 올 수 있는지 (서버가 다시 줄 때까지)
  bool _mayHearSoonAt(DateTime now) =>
      now.isBefore(deliveredAt!.add(duration + voicePushRedeliverAfter));

  /// 틀고 나서 어르신의 버튼을 기다리는 중인지
  bool waitingForButtonAt(DateTime now) =>
      statusAt(now) == VoicePushStatus.played &&
      now.isBefore(playedAt!.add(voicePushHeardWindow));

  /// 더 기다려도 곧 바뀌지 않는지 (전달 상태 화면이 다시 읽기를 멈춘다).
  /// 아침 대기는 아침까지 바뀌지 않는다. 재생 뒤에는 버튼 시간이 지나면 멈춘다
  /// (기기가 "들으셨어요"를 조금 늦게 알릴 수 있어 10초를 더 본다).
  bool settledAt(DateTime now) => switch (statusAt(now)) {
    VoicePushStatus.sending || VoicePushStatus.delivered => false,
    VoicePushStatus.played => !now.isBefore(
      playedAt!.add(voicePushHeardWindow + const Duration(seconds: 10)),
    ),
    VoicePushStatus.scheduled ||
    VoicePushStatus.heard ||
    VoicePushStatus.failed ||
    VoicePushStatus.unconfirmed ||
    VoicePushStatus.expired => true,
  };
}

/// 한국 시간 (UTC+9). 한국은 일광 절약 시간이 없다.
const _kst = Duration(hours: 9);

/// 어르신이 주무실 수 있는 시간(한국 22시~다음 날 7시 전)인지. B12에서 언제 틀지 묻는다.
bool isQuietHours(DateTime now) {
  final hour = now.toUtc().add(_kst).hour;
  return hour >= voicePushNightHour || hour < voicePushMorningHour;
}

/// [now] 다음의 한국 시간 아침 7시 (UTC). 밤 11시면 다음 날, 새벽 1시면 그날 아침이다.
DateTime nextMorning(DateTime now) {
  final k = now.toUtc().add(_kst);
  final today = DateTime.utc(
    k.year,
    k.month,
    k.day,
    voicePushMorningHour,
  ).subtract(_kst);
  return today.isAfter(now) ? today : today.add(const Duration(days: 1));
}
