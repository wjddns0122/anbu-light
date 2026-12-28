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
import '../../device_registration/domain/registration_models.dart';
import '../../device_registration/presentation/registration_providers.dart';
import '../../life_settings/data/life_settings_presenter.dart' show spokenTime;
import '../../life_settings/domain/life_settings.dart';
import '../../life_settings/presentation/life_settings_providers.dart';
import '../../voice/domain/voice_audio.dart';
import '../../voice/domain/voice_recording.dart';
import '../../voice/presentation/voice_providers.dart';
import '../data/voice_push_presenter.dart';
import '../domain/voice_push_models.dart';
import '../domain/voice_push_repository.dart';
import 'voice_push_providers.dart';
import 'widgets/night_play_sheet.dart';

enum _Step { ready, starting, recording, recorded, sending, sent }

/// B10 음성 보내기 · 녹음 (F12)
/// 녹음 → (들어 보기) → 보내기. 가구의 주무시는 시간이면 B12에서 언제 틀지 고른다.
/// 녹음한 소리는 보내기 전까지 폰의 메모리에만 있다.
class VoicePushRecordScreen extends ConsumerStatefulWidget {
  const VoicePushRecordScreen({super.key, this.home});

  /// 음성을 받을 가구 (홈에서 누른 가구). 없으면 처음 보인 가구다.
  final RegisteredHousehold? home;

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

  /// 음성을 받을 가구. 여러 집을 맡으면 보이는 가구가 1분마다 바뀔 수 있어 처음 것으로 고정한다.
  RegisteredHousehold? _home;

  /// 다른 화면에 가려지지 않았는지
  bool _visible = true;

  /// 보내기를 누르고 언제 틀지 정하는 중인지 (두 번 누르지 못하게)
  bool _choosing = false;

  /// 나갈지 묻는 창이 떠 있는지
  bool _asking = false;
  bool _left = false;

  /// 보냈는데 응답을 받지 못해 갔는지 모르는지
  bool _unsure = false;

  /// 보낸 결과
  VoicePushSent? _sent;

  /// 보낼 파일 이름과 내용(크기를 맞춘 WAV). 다시 시도할 때도 같은 것을 보낸다.
  String _fileName = '';
  Uint8List _wav = Uint8List(0);

  @override
  void initState() {
    super.initState();
    _home = widget.home;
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

  /// 위에 다른 화면(누른 알림 등)이 열려도 이 화면은 남아 있으므로 가려지면 멈춘다.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _visible ? _finish() : _silence();
    });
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
      if (!_visible || appHidden) {
        // 켜지는 사이에 화면을 떠났다. 보이지 않는 곳에서 녹음하지 않는다.
        await _recorder.stop();
        if (mounted) setState(() => _step = _back);
        return;
      }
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

  void _askPermission() {
    // 화면을 나간 뒤에도 안내가 남아 있을 수 있다. State.context는 그때 쓸 수 없다
    final context = Navigator.of(this.context, rootNavigator: true).context;
    showAppMessage(
      context,
      '마이크 권한을 켜야 녹음할 수 있어요.',
      actionLabel: '설정 열기',
      onAction: () => openAppSettings(context),
    );
  }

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
      _unsure = false;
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
    if (_choosing || _step != _Step.recorded) return;
    setState(() => _choosing = true);
    try {
      await _player.stop();
      if (!mounted) return;
      final when = await _chooseWhen();
      if (when == null || !mounted) return;
      setState(() => _step = _Step.sending);
      unawaited(_upload(when.playAfter));
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  /// 언제 틀지. `playAfter`가 null이면 바로 튼다. 보내지 않기로 했으면 null.
  Future<({DateTime? playAfter})?> _chooseWhen() async {
    final clock = ref.read(voicePushClockProvider);
    // 주무시는 시간(생활 시간 F14)에는 언제 틀지 묻는다 (B12)
    final life = await _lifeSettings();
    // 읽는 동안 나가려 했거나 다른 화면이 열렸으면 보내지 않고 녹음을 그대로 둔다
    if (!mounted || !_visible) return null;
    if (isQuietHours(clock(), life)) {
      final morning = nextMorning(clock(), life);
      final choice = await showNightPlaySheet(
        context,
        day: morningDay(morning, clock()),
        time: spokenTime(life.nightTo),
      );
      if (choice == null) return null;
      // 시트에 보인 그 아침이다. 고르는 사이에 지났으면 서버가 바로 틀게 한다.
      if (choice == NightPlay.morning) return (playAfter: morning);
    }
    return (playAfter: null);
  }

  /// 받을 가구의 생활 시간. 서버 전이거나 읽지 못하면 기본값(22~7시)으로 묻는다.
  Future<LifeSettings> _lifeSettings() async {
    Future<LifeSettings> read() async {
      final home = _home ??= await ref
          .read(voicePushActionsProvider)
          .readHome();
      if (!mounted) return LifeSettings.defaults;
      final provider = lifeSettingsProvider(home.householdId);
      // 미리 읽은 것이 실패했으면 다시 읽는다
      if (ref.read(provider).hasError) ref.invalidate(provider);
      final sub = ref.listenManual(provider, (_, _) {}); // 읽는 동안 버리지 않게
      try {
        return await ref.read(provider.future);
      } finally {
        sub.close();
      }
    }

    try {
      return await read().timeout(const Duration(seconds: 3));
    } catch (_) {
      // 다시 읽기가 늦거나 실패해도 받아 둔 값이 있으면 그것으로 정한다
      final id = _home?.householdId;
      if (!mounted || id == null) return LifeSettings.defaults;
      return ref.read(lifeSettingsProvider(id)).value ?? LifeSettings.defaults;
    }
  }

  Future<void> _upload(DateTime? playAfter) async {
    try {
      final actions = ref.read(voicePushActionsProvider);
      final home = _home ??= await actions.readHome();
      _sent = await actions.send(
        householdId: home.householdId,
        fileName: _fileName,
        wav: _wav,
        duration: _kept!.duration,
        playAfter: playAfter,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _step = _Step.recorded;
        _unsure = _unsure || e is! VoicePushException;
      });
      showAppMessage(context, voicePushErrorText(e));
      return;
    }
    if (!mounted) return;
    setState(() => _step = _Step.sent);
    _finish();
  }

  /// 보냈으면 전달 상태로 간다. 가려져 있으면 위에 있는 화면이 바뀌므로 다시 보일 때 간다.
  void _finish() {
    if (_step != _Step.sent || !_visible || _asking || _left) return;
    _left = true;
    final sent = _sent!;
    if (sent.already) {
      showAppMessage(context, '앞서 누른 보내기가 이미 됐어요. 그때 고른 대로 한 번만 틀어요.');
    }
    // 뒤로 가면 녹음 화면이 아니라 앞 화면(홈)으로 간다
    context.pushReplacement(Routes.voicePushSent(sent.id), extra: _home);
  }

  bool get _unsent => _recording != null || _wav.isNotEmpty;

  /// 보내지 않은 녹음이 있으면 묻고 나간다.
  Future<void> _close() async {
    if (_asking || _left) return;
    if (!_unsent) return _goBack();
    _asking = true;
    _silence();
    final sending = _step == _Step.sending;
    final out = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(
          sending
              ? '아직 보내고 있어요'
              : _unsure
              ? '보냈는지 확인하지 않고 나갈까요?'
              : '녹음을 지우고 나갈까요?',
          style: AppText.title18,
        ),
        content: Text(
          sending
              ? '지금 나가면 보냈는지 알려 드리지 못해요.'
              : _unsure
              ? '나가면 이 녹음은 사라져요. 이미 갔으면 기기가 틀어요. 보내기를 다시 누르면 확인할 수 있어요.'
              : '보내지 않은 목소리는 사라져요.',
          style: AppText.body15,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('머무르기', style: AppText.body15.semibold),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('나가기', style: AppText.body15.semibold),
          ),
        ],
      ),
    );
    _asking = false;
    if (!mounted) return;
    if (_step == _Step.sent) return _finish();
    if (out ?? false) {
      _left = true;
      _goBack();
    }
  }

  void _goBack() => context.canPop() ? context.pop() : context.go(Routes.home);

  @override
  Widget build(BuildContext context) {
    final shown = ref.watch(registeredHouseholdProvider).value;
    final alias = (_home ??= shown)?.alias;
    // 보낼 때 밤인지 보려고 미리 읽어 둔다
    if (_home case final h?) ref.watch(lifeSettingsProvider(h.householdId));
    final recording = _recording;
    final recorded =
        _step == _Step.recorded ||
        _step == _Step.sending ||
        _step == _Step.sent;
    final elapsed = recording?.duration ?? Duration.zero;

    return PopScope(
      canPop: !_unsent,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: AppPage(
        bannerSide: AppSpace.s20,
        header: BackTitleBar(title: '음성 보내기', onBack: _close),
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
            // 30초가 되어 저절로 멈춘 것을 화면 읽기로도 알린다
            Semantics(
              container: true,
              liveRegion: recorded,
              child: _TimerRow(
                elapsed: elapsed,
                badge: switch (_step) {
                  _Step.recording => _Badge.recording,
                  _ when recorded => _Badge.recorded,
                  _ => null,
                },
              ),
            ),
            _ProgressBar(
              fraction: elapsed.inMilliseconds / voicePushLimit.inMilliseconds,
            ),
            if (recorded && recording!.isQuiet)
              Semantics(
                liveRegion: true,
                child: HelpLine(
                  text: '소리가 작게 녹음됐어요. 크게 키워서 보내지만 잡음도 같이 커질 수 있어요',
                  icon: AppIcons.triangleAlert,
                  style: AppText.body13.withColor(AppColors.amber800),
                ),
              ),
            const Spacer(),
            if (recorded) ..._recordedActions() else ..._recordActions(),
          ],
        ),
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
    final sending = _step != _Step.recorded;
    final busy = sending || _choosing;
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
              onPressed: busy ? null : _start,
            ),
          ),
          Expanded(
            child: AppButton(
              label: sending ? '보내고 있어요' : '보내기',
              icon: sending ? null : AppIcons.send,
              onPressed: busy ? null : _send,
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: AppSpace.s12),
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: busy ? null : _togglePlay,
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
