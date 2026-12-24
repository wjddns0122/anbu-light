import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/platform/system_settings.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/charts/chart_parts.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../../device_registration/presentation/registration_providers.dart';
import '../../life_settings/domain/life_settings.dart';
import '../../life_settings/presentation/life_settings_providers.dart';
import '../../voice/domain/voice_audio.dart';
import '../../voice/domain/voice_recording.dart';
import '../../voice/presentation/voice_providers.dart';
import '../data/voice_push_presenter.dart';
import '../domain/voice_push_models.dart';
import 'voice_push_providers.dart';
import 'widgets/night_play_sheet.dart';

enum _Step { ready, starting, recording, recorded, sending }

/// B10 음성 보내기 · 녹음 (F12)
/// 녹음 → (들어 보기) → 보내기. 밤(22~7시)이면 B12에서 언제 틀지 고른다.
/// 녹음한 소리는 보내기 전까지 폰의 메모리에만 있다.
class VoicePushRecordScreen extends ConsumerStatefulWidget {
  const VoicePushRecordScreen({super.key});

  @override
  ConsumerState<VoicePushRecordScreen> createState() =>
      _VoicePushRecordScreenState();
}

class _VoicePushRecordScreenState extends ConsumerState<VoicePushRecordScreen>
    with WidgetsBindingObserver {
  /// 파형 막대 수 (Figma)
  static const _bars = 44;

  /// 이보다 짧으면 잘못 누른 것으로 본다 (서버 `duration_ms` 1000 이상)
  static const _shortest = Duration(seconds: 1);

  late final VoiceRecorder _recorder;
  late final VoicePlayer _player;

  _Step _step = _Step.ready;
  VoiceRecording? _recording;

  /// 보낼 수 있는 마지막 녹음. 다시 녹음한 것이 너무 짧거나 작으면 이것으로 돌아간다.
  VoiceRecording? _kept;
  StreamSubscription<Uint8List>? _input;
  bool _playing = false;

  /// 보낼 파일 이름과 내용(크기를 맞춘 WAV). 다시 시도할 때도 같은 것을 보낸다.
  String _fileName = '';
  Uint8List _wav = Uint8List(0);

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(voiceRecorderProvider)();
    _player = ref.read(voicePlayerProvider)();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_input?.cancel());
    unawaited(_recorder.dispose());
    unawaited(_player.dispose());
    super.dispose();
  }

  /// 다른 앱으로 가면 Android가 마이크를 막아 조용한 소리만 남으므로 거기서 멈춘다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _silence();
  }

  void _silence() {
    if (_step == _Step.recording) unawaited(_stop());
    if (_playing) unawaited(_player.stop());
  }

  Future<void> _start() async {
    setState(() => _step = _Step.starting);
    await _player.stop();
    try {
      if (!await _recorder.requestPermission()) {
        if (!mounted) return;
        setState(() => _step = _back);
        _askPermission();
        return;
      }
      final input = await _recorder.start();
      if (!mounted) return; // dispose가 녹음을 끈다
      final recording = VoiceRecording(input.sampleRate, limit: voicePushLimit);
      setState(() {
        _recording = recording;
        _step = _Step.recording;
      });
      _input = input.pcm.listen(
        (pcm) {
          recording.add(pcm);
          if (recording.isFull) unawaited(_stop());
          if (mounted) setState(() {});
        },
        onError: (Object _) => unawaited(_stop()),
        onDone: () => unawaited(_stop()),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _step = _back);
      showAppMessage(context, '녹음을 시작하지 못했어요. 마이크를 쓰는 다른 앱을 닫고 다시 눌러 주세요.');
    }
  }

  /// 시작하지 못했을 때 돌아갈 상태 (앞서 녹음한 것이 있으면 그대로 둔다)
  _Step get _back => _wav.isEmpty ? _Step.ready : _Step.recorded;

  void _askPermission() => showAppMessage(
    context,
    '마이크 권한을 켜야 녹음할 수 있어요.',
    actionLabel: '설정 열기',
    onAction: () => openAppSettings(context),
  );

  Future<void> _stop() async {
    if (_step != _Step.recording) return;
    _step = _Step.starting; // 멈추는 동안 다시 누르지 못하게
    if (mounted) setState(() {});
    try {
      await _recorder.stop();
    } catch (_) {
      // 이미 멈춘 녹음. 받은 소리는 그대로 쓴다
    }
    unawaited(_input?.cancel());
    _input = null;
    if (!mounted) return;
    final recording = _recording!;
    final wav = recording.duration < _shortest ? null : recording.toWav();
    if (wav == null || wavPeak(wav) < voiceMinPeak) {
      // 잘못 누른 것 같은 짧은 녹음과 기기가 받지 않을 작은 소리는 버린다.
      // 앞서 녹음한 것이 있으면 그것을 그대로 둔다.
      final why = wav == null
          ? '너무 짧아요. 조금 더 길게 녹음해 주세요.'
          : '소리가 너무 작아요. 휴대폰을 입 가까이 대고 조금 더 크게 녹음해 주세요.';
      final kept = _kept != null;
      setState(() {
        _recording = _kept;
        _step = _back;
      });
      showAppMessage(context, kept ? '$why 앞서 녹음한 목소리는 그대로 있어요.' : why);
      return;
    }
    setState(() {
      _kept = recording;
      // 기기는 고정 크기로 트므로 가장 큰 소리를 맞춰 보낸다. 들어 보기도 이 소리다.
      _wav = normalizeWav(wav, voicePushPeak);
      _fileName = '${const Uuid().v4()}.wav';
      _step = _Step.recorded;
    });
  }

  Future<void> _togglePlay() async {
    if (_playing) return _player.stop();
    setState(() => _playing = true);
    try {
      await _player.play(_wav);
    } catch (_) {
      if (mounted) showAppMessage(context, '소리를 들려주지 못했어요.');
    }
    if (mounted) setState(() => _playing = false);
  }

  Future<void> _send() async {
    await _player.stop();
    if (!mounted) return;
    final clock = ref.read(voicePushClockProvider);
    DateTime? playAfter;
    // 주무시는 시간(생활 시간 F14, 읽지 못하면 기본 22~7시)에는 언제 틀지 묻는다 (B12)
    var life = const LifeSettings();
    try {
      life =
          (await ref
                  .read(shownLifeSettingsProvider.future)
                  .timeout(const Duration(seconds: 3)))
              .$2;
    } catch (_) {
      // 서버 전이거나 읽지 못했다. 기본값으로 묻는다
    }
    if (!mounted) return;
    if (isQuietHours(clock(), life)) {
      final morning = nextMorning(clock(), life);
      final choice = await showNightPlaySheet(
        context,
        day: morningDay(morning, clock()),
        time: wakeText(life.nightTo),
      );
      if (choice == null || !mounted) return;
      if (choice == NightPlay.morning) playAfter = nextMorning(clock(), life);
    }
    setState(() => _step = _Step.sending);
    final String id;
    try {
      id = await ref
          .read(voicePushActionsProvider)
          .send(
            fileName: _fileName,
            wav: _wav,
            duration: _kept!.duration,
            playAfter: playAfter,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() => _step = _Step.recorded);
      showAppMessage(context, voicePushErrorText(e));
      return;
    }
    if (!mounted) return;
    // 뒤로 가면 녹음 화면이 아니라 앞 화면(홈)으로 간다
    context.pushReplacement(Routes.voicePushSent(id));
  }

  @override
  Widget build(BuildContext context) {
    final alias = ref.watch(registeredHouseholdProvider).value?.alias;
    ref.watch(shownLifeSettingsProvider); // 보낼 때 밤인지 보려고 미리 읽어 둔다
    final recording = _recording;
    final recorded = _step == _Step.recorded || _step == _Step.sending;
    final elapsed = recording?.duration ?? Duration.zero;

    return AppPage(
      bannerSide: AppSpace.s20,
      header: const BackTitleBar(title: '음성 보내기'),
      body: ScrollBody(
        padding: AppSpace.screenFlow,
        spacing: AppSpace.s14,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s6,
            children: [
              Text('어르신께 바로 들려드려요', style: AppText.title24),
              Text(
                '보내면 ${alias ?? '어르신'} 기기에서 바로 재생돼요. '
                '${voicePushLimit.inSeconds}초까지 녹음할 수 있어요.',
                style: AppText.body14.muted,
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(AppSpace.s16),
            decoration: BoxDecoration(
              color: AppColors.muted,
              borderRadius: BorderRadius.circular(AppRadius.xl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s6,
              children: [
                Text('이렇게 말해 보세요', style: AppText.caption12.muted),
                Text('"엄마, 저녁 드셨어요? 이따 전화할게요."', style: AppText.title22),
                Text('짧고 또렷하게 말하면 잘 들리세요', style: AppText.caption12.muted),
              ],
            ),
          ),
          Waveform(
            levels: recording?.levels(_bars) ?? List.filled(_bars, 0),
            height: AppChart.h56,
            activeCount: recording?.filledBars(_bars) ?? 0,
            inactiveColor: AppColors.muted,
          ),
          _TimerRow(
            elapsed: elapsed,
            badge: switch (_step) {
              _Step.recording => _Badge.recording,
              _ when recorded => _Badge.recorded,
              _ => null,
            },
          ),
          _ProgressBar(
            fraction: elapsed.inMilliseconds / voicePushLimit.inMilliseconds,
          ),
          if (recorded && recording!.isQuiet)
            HelpLine(
              text: '소리가 작게 녹음됐어요. 크게 키워서 보내지만 잡음도 같이 커질 수 있어요',
              icon: AppIcons.triangleAlert,
              style: AppText.body13.withColor(AppColors.amber800),
            ),
          const Spacer(),
          if (recorded) ..._recordedActions() else ..._recordActions(),
        ],
      ),
    );
  }

  List<Widget> _recordActions() {
    final on = _step == _Step.recording;
    final busy = _step == _Step.starting;
    return [
      Column(
        spacing: AppSpace.s8,
        children: [
          Semantics(
            container: true,
            button: true,
            enabled: !busy,
            label: on ? '녹음 멈추기' : '녹음 시작하기',
            child: GestureDetector(
              onTap: busy ? null : (on ? _stop : _start),
              child: Container(
                width: AppSize.recordButton,
                height: AppSize.recordButton,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: busy ? AppColors.zinc400 : AppColors.red600,
                  shape: BoxShape.circle,
                ),
                child: on
                    ? Container(
                        width: AppSize.recordStop,
                        height: AppSize.recordStop,
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                      )
                    : const AppIcon(
                        AppIcons.mic,
                        size: AppIconSize.huge,
                        color: AppColors.white,
                      ),
              ),
            ),
          ),
          Text(on ? '눌러서 멈추기' : '눌러서 녹음하기', style: AppText.body14.semibold),
          Text(
            '${voicePushLimit.inSeconds}초가 되면 자동으로 멈춰요',
            style: AppText.caption12.muted,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ];
  }

  List<Widget> _recordedActions() {
    final sending = _step == _Step.sending;
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s8,
        children: [
          Expanded(
            child: AppButton(
              label: '다시 녹음',
              icon: AppIcons.rotateCcw,
              variant: AppButtonVariant.outline,
              onPressed: sending ? null : _start,
            ),
          ),
          Expanded(
            child: AppButton(
              label: sending ? '보내고 있어요' : '보내기',
              icon: sending ? null : AppIcons.send,
              onPressed: sending ? null : _send,
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: AppSpace.s12),
        child: InkWell(
          onTap: sending ? null : _togglePlay,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSize.minTap),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: AppSpace.s6,
              children: [
                if (!_playing)
                  const AppIcon(
                    AppIcons.play,
                    size: AppIconSize.sm,
                    color: AppColors.mutedForeground,
                  ),
                Flexible(
                  child: Text(
                    _playing ? '그만 듣기' : '보내기 전에 들어 보기',
                    style: AppText.body13.medium.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }
}

enum _Badge { recording, recorded }

class _TimerRow extends StatelessWidget {
  const _TimerRow({required this.elapsed, required this.badge});

  final Duration elapsed;
  final _Badge? badge;

  @override
  Widget build(BuildContext context) {
    final (bg, border, dot, fg, label) = switch (badge) {
      _Badge.recording => (
        AppColors.red50,
        AppColors.red200,
        AppColors.red600,
        AppColors.red700,
        '녹음 중',
      ),
      // Figma B10 값 그대로 (테두리는 녹음 중과 같다)
      _ => (
        AppColors.teal50,
        AppColors.red200,
        AppColors.chart2,
        AppColors.teal700,
        '다 녹음했어요',
      ),
    };
    return Row(
      spacing: AppSpace.s6,
      children: [
        // 글자를 키워도 한 줄에 들어가게 시간 부분을 줄인다.
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              spacing: AppSpace.s6,
              children: [
                Text(clockText(elapsed), style: AppText.timer40),
                Text(
                  '/ ${clockText(voicePushLimit)}',
                  style: AppText.body16.muted,
                ),
              ],
            ),
          ),
        ),
        if (badge != null)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s10,
              vertical: AppSpace.s4,
            ),
            decoration: BoxDecoration(
              color: bg,
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpace.s6,
              children: [
                Container(
                  width: AppSpace.s8,
                  height: AppSpace.s8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                Text(label, style: AppText.caption12.semibold.withColor(fg)),
              ],
            ),
          ),
      ],
    );
  }
}

/// 30초 중 녹음한 만큼 (Figma "진행 막대")
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.tiny);
    return Container(
      height: AppSpace.s6,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: AppColors.muted, borderRadius: radius),
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0, 1),
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.chart2,
            borderRadius: radius,
          ),
        ),
      ),
    );
  }
}
