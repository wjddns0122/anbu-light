import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/platform/system_settings.dart';
import '../../../core/router/app_shell.dart';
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
import '../../voice/domain/voice_audio.dart';
import '../../voice/domain/voice_recording.dart';
import '../../voice/presentation/voice_providers.dart';
import 'registration_providers.dart';
import 'widgets/registration_header.dart';

enum _Step { ready, starting, recording, recorded, saving, saved }

/// A7 기기 등록 4/4 · 가족 음성 (F9)
/// 녹음 → 들어 보기 → 저장. 녹음한 소리는 저장하기 전까지 폰의 메모리에만 있다.
class VoiceRecordScreen extends ConsumerStatefulWidget {
  const VoiceRecordScreen({super.key, this.fromSettings = false});

  /// 설정 > 가족 음성 > 다시 녹음하기에서 연 경우 (등록 단계 표시 없음)
  final bool fromSettings;

  @override
  ConsumerState<VoiceRecordScreen> createState() => _VoiceRecordScreenState();
}

class _VoiceRecordScreenState extends ConsumerState<VoiceRecordScreen>
    with WidgetsBindingObserver {
  /// 파형 막대 수 (Figma)
  static const _bars = 44;

  /// 이보다 짧으면 잘못 누른 것으로 본다
  static const _shortest = Duration(seconds: 1);

  late final VoiceRecorder _recorder;
  late final VoicePlayer _player;
  late final TabLeaveGuard _guard;

  _Step _step = _Step.ready;
  VoiceRecording? _recording;

  /// 저장할 수 있는 마지막 녹음. 다시 녹음한 것이 너무 짧거나 작으면 이것으로 돌아간다.
  VoiceRecording? _kept;
  StreamSubscription<Uint8List>? _input;
  bool _playing = false;

  /// 녹음을 들려줄 가구. 여러 집을 맡으면 보이는 가구가 1분마다 바뀔 수 있어 처음 것으로 고정한다.
  String? _householdId;
  String? _alias;

  /// 다른 탭이나 알림에 가려지지 않았는지
  bool _visible = true;

  /// 나갈지 묻는 창이 떠 있는지
  bool _asking = false;
  bool _left = false;

  /// 기기가 받지 않을 만큼 소리가 없는지
  bool _silent = false;

  /// 저장할 파일 이름과 내용. 다시 시도할 때도 같은 것을 보낸다.
  String _fileName = '';
  Uint8List _wav = Uint8List(0);

  @override
  void initState() {
    super.initState();
    _recorder = ref.read(voiceRecorderProvider)();
    _player = ref.read(voicePlayerProvider)();
    _guard = ref.read(tabLeaveGuardProvider);
    WidgetsBinding.instance.addObserver(this);
    // 등록 중에는 하단 탭이 없다
    if (widget.fromSettings) _guard.ask = _leaveTab;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // 다른 화면이 먼저 넣었으면 그대로 둔다
    if (_guard.ask == _leaveTab) _guard.ask = null;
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

  /// 다른 탭으로 가도 화면은 남아 있으므로 보이지 않게 되면 멈춘다.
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
      final recording = VoiceRecording(input.sampleRate);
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
      _wav = wav;
      _silent = isSilentWav(wav);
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

  Future<void> _save() async {
    setState(() => _step = _Step.saving);
    await _player.stop();
    try {
      final actions = ref.read(voiceActionsProvider);
      final id = _householdId ??= await actions.readHouseholdId();
      await actions.save(
        householdId: id,
        fileName: _fileName,
        wav: _wav,
        duration: _recording!.duration,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _step = _Step.recorded);
      showAppMessage(context, voiceErrorText(e));
      return;
    }
    if (!mounted) return;
    setState(() => _step = _Step.saved);
    _finish();
  }

  /// 저장을 마쳤으면 나간다. 가려져 있으면 위에 있는 화면이 닫히므로 다시 보일 때 나간다.
  void _finish() {
    if (_step != _Step.saved || !_visible || _asking || _left) return;
    _tellSaved();
    _leave();
  }

  void _tellSaved() {
    _left = true;
    showAppMessage(context, '목소리를 저장했어요.');
  }

  bool get _unsaved => _recording != null || _wav.isNotEmpty;

  /// 저장하지 않은 녹음이 있으면 묻고 나간다.
  Future<void> _close(VoidCallback leave) async {
    if (_left) return;
    if (await _confirmLeave() && mounted) leave();
  }

  /// 하단 탭을 눌렀을 때. 설정 탭을 다시 누르면 이 화면이 (위에 열린 알림과 함께) 닫히므로 묻는다.
  /// 다른 탭으로 가면 녹음이 뒤에 그대로 남으므로 묻지 않는다.
  Future<bool> _leaveTab({
    required int from,
    required int to,
    String? path,
    Object? extra,
  }) async {
    if (from != AppShell.settingsTab || to != from || _left) return true;
    // 알림에 가려져 아직 나가지 못했을 뿐 저장은 끝났다
    if (_step == _Step.saved && !_asking) {
      _tellSaved();
      return true;
    }
    return _confirmLeave(byTab: true);
  }

  /// 나가도 되면 true
  Future<bool> _confirmLeave({bool byTab = false}) async {
    if (_asking) return false;
    if (!_unsaved) return true;
    _asking = true;
    _silence();
    final saving = _step == _Step.saving;
    final out = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(
          saving ? '아직 저장하고 있어요' : '녹음을 지우고 나갈까요?',
          style: AppText.title18,
        ),
        content: Text(
          saving ? '지금 나가면 저장됐는지 알려 드리지 못해요.' : '저장하지 않은 목소리는 사라져요.',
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
    if (!mounted) return false;
    if (_step == _Step.saved) {
      // 묻는 동안 저장이 끝났다. 탭으로 나가기로 했으면 그 탭으로 보낸다.
      if (byTab && (out ?? false)) {
        _tellSaved();
        return true;
      }
      // 답 없이 닫혔으면 누른 알림이 창을 닫고 위에 열리는 중이다 (app.dart).
      // 지금 나가면 그 알림까지 닫히므로, 열린 뒤에 보이는지 보고 나간다.
      if (out == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _finish();
        });
        return false;
      }
      _finish();
      return false;
    }
    return _left = out ?? false;
  }

  void _goBack() => context.canPop()
      ? context.pop()
      : context.go(widget.fromSettings ? Routes.voice : Routes.home);

  void _leave() => widget.fromSettings
      ? context.canPop()
            ? context.pop()
            : context.go(Routes.voice)
      : context.go(Routes.registerDone);

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(registeredHouseholdProvider).value;
    _householdId ??= ref.read(voiceActionsProvider).shownHouseholdId;
    if (home != null && home.householdId == _householdId) _alias = home.alias;
    final alias = _alias;
    final recording = _recording;
    final recorded =
        _step == _Step.recorded ||
        _step == _Step.saving ||
        _step == _Step.saved;

    return PopScope(
      canPop: !_unsaved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close(_goBack));
      },
      child: AppPage(
        bannerSide: AppSpace.s20,
        header: widget.fromSettings
            ? BackTitleBar(title: '다시 녹음', onBack: () => _close(_goBack))
            : RegistrationHeader(step: 4, onBack: () => _close(_goBack)),
        body: ScrollBody(
          padding: AppSpace.screenFlow,
          spacing: AppSpace.s14,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s6,
              children: [
                Text('어르신께 들려줄\n목소리를 녹음해요', style: AppText.title24),
                Text(
                  '${alias == null ? '' : '$alias · '}움직임이 오래 없을 때 기기가 이 목소리로 먼저 여쭤봐요.',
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
                  Text('이렇게 읽어 주세요', style: AppText.caption12.muted),
                  Text('"어머니, 괜찮으시면\n버튼 눌러 주세요."', style: AppText.title22),
                  Text('평소 부르는 호칭으로 바꿔도 돼요', style: AppText.caption12.muted),
                ],
              ),
            ),
            Waveform(
              levels: recording?.levels(_bars) ?? List.filled(_bars, 0),
              height: AppChart.h56,
              activeCount: recording?.filledBars(_bars) ?? 0,
            ),
            // 20초가 되어 저절로 멈춘 것을 화면 읽기로도 알린다
            Semantics(
              liveRegion: recorded,
              label: recorded ? '녹음을 마쳤어요' : null,
              child: _TimerRow(
                elapsed: recording?.duration ?? Duration.zero,
                recording: _step == _Step.recording,
              ),
            ),
            if (recorded && (_silent || recording!.isQuiet))
              Semantics(
                liveRegion: true,
                child: HelpLine(
                  text: _silent
                      ? '소리가 녹음되지 않았어요. 마이크를 막지 않았는지 보고 다시 녹음해 주세요'
                      : '소리가 거의 들리지 않아요. 휴대폰을 가까이 대고 다시 녹음해 주세요',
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
            '${voiceLimit.inSeconds}초가 되면 자동으로 멈춰요',
            style: AppText.caption12.muted,
            textAlign: TextAlign.center,
          ),
        ],
      ),
      if (!widget.fromSettings && !on)
        TextAction(
          label: '나중에 녹음할게요',
          onPressed: busy ? null : () => _close(_leave),
        ),
    ];
  }

  List<Widget> _recordedActions() {
    final saving = _step != _Step.recorded;
    return [
      AppButton(
        label: _playing ? '그만 듣기' : '들어 보기',
        icon: _playing ? null : AppIcons.play,
        variant: AppButtonVariant.outline,
        onPressed: saving ? null : _togglePlay,
      ),
      AppButton(
        label: saving ? '저장하고 있어요' : '이 목소리로 저장',
        onPressed: saving || _silent ? null : _save,
      ),
      TextAction(label: '다시 녹음하기', onPressed: saving ? null : _start),
      if (!widget.fromSettings)
        TextAction(
          label: '나중에 녹음할게요',
          onPressed: saving ? null : () => _close(_leave),
        ),
    ];
  }
}

String _clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

class _TimerRow extends StatelessWidget {
  const _TimerRow({required this.elapsed, required this.recording});

  final Duration elapsed;
  final bool recording;

  @override
  Widget build(BuildContext context) {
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
                Text(_clock(elapsed), style: AppText.timer40),
                Text('/ ${_clock(voiceLimit)}', style: AppText.body16.muted),
              ],
            ),
          ),
        ),
        if (recording)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s10,
              vertical: AppSpace.s4,
            ),
            decoration: BoxDecoration(
              color: AppColors.red50,
              border: Border.all(color: AppColors.red200),
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpace.s6,
              children: [
                Container(
                  width: AppSpace.s8,
                  height: AppSpace.s8,
                  decoration: const BoxDecoration(
                    color: AppColors.red600,
                    shape: BoxShape.circle,
                  ),
                ),
                Text(
                  '녹음 중',
                  style: AppText.caption12.semibold.withColor(AppColors.red700),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
