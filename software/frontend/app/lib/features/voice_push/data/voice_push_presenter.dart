/// 보낸 음성(`voice_pushes` 행)을 전달 상태 화면(B11)의 글자로 바꾼다.
/// 시각은 한국 시간으로 보인다 (`alert_presenter.dart`와 같은 방식).
library;

import '../../alerts/data/alert_presenter.dart' show hms, kst, md, when;
import '../../alerts/domain/alert_models.dart';
import '../../life_settings/data/life_settings_presenter.dart' show spokenTime;
import '../../life_settings/domain/life_settings.dart' show kstMinuteOf;
import '../domain/voice_push_models.dart';

class VoicePushView {
  const VoicePushView({
    required this.status,
    required this.title,
    required this.subtitle,
    required this.stats,
    required this.date,
    required this.log,
  });

  final VoicePushStatus status;
  final String title;
  final String subtitle;

  /// 길이 · 보낸 시각 · 보낸 사람
  final List<(String, String)> stats;

  /// 전달 기록 날짜 ("오늘" 또는 "12.24")
  final String date;
  final List<TimelineEntry> log;
}

/// 0:12
String clockText(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// [alias]는 보낸 가구의 별칭이다. [stale]이면 마지막 읽기가 실패해 [p]가 옛 값일 수 있다.
VoicePushView presentVoicePush(
  VoicePush p, {
  required String alias,
  required DateTime now,
  bool stale = false,
}) {
  final status = p.statusAt(now);
  // 가구의 일어나시는 시각 (F14, 기본 "아침 7시")
  final wake = spokenTime(kstMinuteOf(p.playAfter));
  final morning = '${morningDay(p.playAfter, now)} $wake';
  final (title, subtitle) = switch (status) {
    VoicePushStatus.sending => ('음성을 보내고 있어요', '$alias 기기가 받으면 바로 틀어요'),
    VoicePushStatus.scheduled => (
      '$wake에 틀어 드려요',
      '$alias 기기에서 $morning에 재생돼요',
    ),
    VoicePushStatus.delivered => (
      '기기가 받았어요',
      p.mayBePlayingAt(now) ? '띵동 소리 뒤에 목소리를 틀어요' : '재생했다는 소식을 기다리고 있어요',
    ),
    VoicePushStatus.played => ('음성을 틀어 드렸어요', '$alias 기기에서 재생했어요'),
    VoicePushStatus.heard => ('어르신이 들으셨어요', '음성을 듣고 버튼을 누르셨어요'),
    VoicePushStatus.failed => (
      '재생하지 못했어요',
      '기기에서 음성을 틀지 못했어요. 다시 녹음해서 보내 주세요.',
    ),
    VoicePushStatus.unconfirmed => (
      '재생했는지 확인하지 못했어요',
      '기기가 음성을 받았지만 재생했다는 소식이 없어요. 전화로 확인해 주세요.',
    ),
    VoicePushStatus.expired => (
      '못 틀었어요',
      '24시간 동안 기기가 받지 못했어요. 기기 연결을 확인해 주세요.',
    ),
  };
  final seconds = '${p.duration.inSeconds}초';

  /// 보낸 날과 다른 날이면 날짜도 쓴다 (기록 카드의 날짜는 보낸 날이다)
  String at(DateTime t) => when(t, p.createdAt, seconds: true);

  final log = <TimelineEntry>[
    TimelineEntry(
      time: hms(p.createdAt),
      label: '보냄',
      detail: '$seconds 음성',
      tone: TimelineTone.neutral,
    ),
    if (p.deliveredAt case final t?)
      TimelineEntry(
        time: at(t),
        label: '기기가 받음',
        // 기기는 받으면서 바로 튼다 (스트리밍). 재생을 시작한 시각은 서버에 없다.
        detail: p.attempts > 1 ? '${p.attempts}번째로 받음' : '띵동 소리 뒤 바로 틀어요',
        tone: TimelineTone.neutral,
      )
    else
      ...switch (status) {
        VoicePushStatus.sending => [
          const TimelineEntry(
            time: '지금',
            label: '기기가 받기를 기다리는 중',
            detail: '보통 몇 초 안에 받아요. 기기가 다른 소리를 내는 중이면 더 걸려요',
            tone: TimelineTone.closed,
          ),
        ],
        VoicePushStatus.scheduled => [
          TimelineEntry(
            time: '지금',
            label: '$wake${wake.endsWith('분') ? '을' : '를'} 기다리는 중',
            detail: '$morning에 기기로 보내요',
            tone: TimelineTone.closed,
          ),
        ],
        VoicePushStatus.expired => [
          TimelineEntry(
            time: at(p.createdAt.add(voicePushExpiry)),
            label: '24시간이 지나 보내지 않음',
            detail: '기기가 꺼져 있었거나 인터넷이 끊겼을 수 있어요',
            tone: TimelineTone.emergency,
          ),
        ],
        _ => const <TimelineEntry>[],
      },
    if (p.failedAt case final t?)
      TimelineEntry(
        time: at(t),
        label: '재생하지 못함',
        detail: '${p.attempts}번 시도했어요',
        tone: TimelineTone.emergency,
      )
    else if (p.playedAt case final t?)
      TimelineEntry(
        time: at(t),
        label: '재생 끝',
        detail: '$seconds 동안',
        tone: p.heardAt == null
            ? TimelineTone.acknowledged
            : TimelineTone.neutral,
      )
    else if (status == VoicePushStatus.delivered)
      // 받고 한참 지나도 재생 소식이 없으면 서버가 2분 뒤 다시 준다 (F12 약속)
      p.mayBePlayingAt(now)
          ? const TimelineEntry(
              time: '지금',
              label: '재생하는 중',
              detail: '띵동 소리 뒤 목소리',
              tone: TimelineTone.closed,
            )
          : TimelineEntry(
              time: '지금',
              label: '재생 소식을 기다리는 중',
              detail: p.attempts < voicePushMaxAttempts
                  ? '끝까지 틀지 못했으면 기기가 다시 받아요'
                  : '이번에도 소식이 없으면 다시 보내 주세요',
              tone: TimelineTone.closed,
            ),
    if (status == VoicePushStatus.unconfirmed)
      const TimelineEntry(
        time: '지금',
        label: '재생 소식 없음',
        detail: '기기가 꺼졌거나 인터넷이 끊겼을 수 있어요',
        tone: TimelineTone.emergency,
      ),
    if (p.failedAt == null)
      if (p.heardAt case final t?)
        TimelineEntry(
          time: at(t),
          label: '들으셨어요',
          detail: '어르신이 버튼을 누르셨어요',
          tone: TimelineTone.closed,
        )
      else if (p.playedAt case final t?)
        p.waitingForButtonAt(now)
            ? const TimelineEntry(
                time: '지금',
                label: '어르신 버튼 기다리는 중',
                detail: '30초 안에 누르시면 "들으셨어요"로 바뀌어요',
                tone: TimelineTone.closed,
              )
            : stale
            ? const TimelineEntry(
                time: '지금',
                label: '버튼 소식을 확인하지 못했어요',
                detail: '누르셨는지 아직 알 수 없어요',
                tone: TimelineTone.neutral,
              )
            : TimelineEntry(
                time: at(t.add(voicePushHeardWindow)),
                label: '버튼은 누르지 않으셨어요',
                detail: '들으셨어도 누르지 않으실 수 있어요',
                tone: TimelineTone.neutral,
              ),
  ];

  return VoicePushView(
    status: status,
    title: title,
    subtitle: subtitle,
    stats: [
      ('길이', clockText(p.duration)),
      ('보낸 시각', when(p.createdAt, now)),
      ('보낸 사람', p.by ?? '보호자'),
    ],
    date: md(p.createdAt) == md(now) ? '오늘' : md(p.createdAt),
    log: log,
  );
}

/// [morning]이 [now]와 같은 한국 날짜면 "오늘", 아니면 "내일".
/// 0시대에 일어나시는 집은 "내일 밤 12시 30분"이 하루 뒤로 들리므로
/// 자정 전에는 "오늘"(오늘 밤 12시 30분), 자정이 지났으면 "조금 뒤"라고 한다.
String morningDay(DateTime morning, DateTime now) {
  final sameDay = md(morning) == md(now);
  if (kst(morning).hour == 0) return sameDay ? '조금 뒤' : '오늘';
  return sameDay ? '오늘' : '내일';
}
