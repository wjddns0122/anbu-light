import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/charts/chart_parts.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../../alerts/data/alert_presenter.dart' show span, when;
import '../../device_registration/presentation/registration_providers.dart';
import '../../home/domain/home_repository.dart';
import '../../life_settings/data/life_settings_presenter.dart' show spokenTime;
import '../../life_settings/domain/life_settings.dart';
import '../../life_settings/presentation/life_settings_providers.dart';
import '../domain/voice_audio.dart';
import '../domain/voice_models.dart';
import '../domain/voice_recording.dart';
import 'voice_providers.dart';

/// C4 가족 음성 (F9)
class FamilyVoiceScreen extends ConsumerWidget {
  const FamilyVoiceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      header: const BackTitleBar(title: '가족 음성'),
      body: AsyncBody(
        value: ref.watch(familyVoiceProvider),
        errorText: (e) => e is NoHouseholdException
            ? '연결된 가구가 없어요.\n기기를 등록하면 목소리를 녹음할 수 있어요.'
            : null,
        errorAction: (e) => e is NoHouseholdException
            ? AppButton(
                label: '기기 등록하기',
                expand: false,
                onPressed: () => context.push(Routes.registerQr),
              )
            : null,
        builder: (v) => ScrollBody(
          spacing: AppSpace.s10,
          children: [
            if (v.messages.firstOrNull case final now?)
              _CurrentVoiceCard(
                key: ValueKey(now.path),
                alias: v.alias,
                message: now,
              )
            else
              _NoVoiceCard(alias: v.alias),
            const _ScheduleCard(),
            if (v.messages.isNotEmpty) _HistoryCard(items: v.messages),
            const Spacer(),
            AppButton(
              label: v.messages.isEmpty ? '녹음하기' : '다시 녹음하기',
              icon: AppIcons.mic,
              size: AppButtonSize.md,
              onPressed: () => context.push(Routes.voiceRecord),
            ),
          ],
        ),
      ),
    );
  }
}

/// 기기가 새 목소리를 받았는지는 서버가 아직 모른다 (I3 8절 "기기 반영 여부").
/// 그래서 "기기에 저장됨"이라고 하지 않는다.
const _deviceNote = '기기가 인터넷에 연결되면 새 목소리를 받아요. 받기 전에는 전에 쓰던 음성이나 기본 안내 음성이 나와요';

class _NoVoiceCard extends StatelessWidget {
  const _NoVoiceCard({required this.alias});

  final String alias;

  @override
  Widget build(BuildContext context) => AppCard(
    child: CardHeader(
      title: '아직 저장한 목소리가 없어요',
      subtitle: '$alias · 지금은 기기의 기본 안내 음성이 나와요',
      large: true,
    ),
  );
}

class _CurrentVoiceCard extends ConsumerStatefulWidget {
  const _CurrentVoiceCard({
    super.key,
    required this.alias,
    required this.message,
  });

  final String alias;
  final VoiceMessage message;

  @override
  ConsumerState<_CurrentVoiceCard> createState() => _CurrentVoiceCardState();
}

class _CurrentVoiceCardState extends ConsumerState<_CurrentVoiceCard>
    with WidgetsBindingObserver {
  static const _bars = 26;

  late final VoicePlayer _player;
  bool _busy = false;
  bool _playing = false;

  /// 화면이 보이는지. 다른 탭이나 녹음 화면이 위에 있으면 들려주지 않는다.
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _player = ref.read(voicePlayerProvider)();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _playing) {
      unawaited(_player.stop());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    if (!_visible && _playing) unawaited(_player.stop());
  }

  Future<void> _toggle() async {
    if (_playing) return _player.stop();
    if (_busy) return;
    _busy = true;
    try {
      final file = voiceFileProvider(widget.message.path);
      // 앞서 받지 못했으면 다시 받는다
      if (ref.read(file).hasError) ref.invalidate(file);
      final wav = await ref.read(file.future);
      if (!mounted || !_visible || appHidden) return;
      setState(() => _playing = true);
      await _player.play(wav);
    } catch (_) {
      if (mounted) {
        showAppMessage(context, '목소리를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.');
      }
    } finally {
      _busy = false;
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final wav = ref.watch(voiceFileProvider(m.path)).value;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.s12,
        children: [
          CardHeader(
            title: '지금 저장된 목소리',
            subtitle:
                '${widget.alias} · ${when(m.createdAt, DateTime.now())} 녹음',
            large: true,
          ),
          Row(
            spacing: AppSpace.s12,
            children: [
              Semantics(
                container: true,
                button: true,
                label: _playing ? '그만 듣기' : '지금 목소리 듣기',
                child: Material(
                  color: AppColors.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _toggle,
                    child: SizedBox.square(
                      dimension: AppSize.minTap,
                      child: Center(
                        child: _playing
                            ? Container(
                                width: AppSpace.s14,
                                height: AppSpace.s14,
                                color: AppColors.primaryForeground,
                              )
                            : const AppIcon(
                                AppIcons.play,
                                size: AppIconSize.xl,
                                color: AppColors.primaryForeground,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Waveform(
                  levels: wav == null
                      ? List.filled(_bars, 0)
                      : wavLevels(wav, _bars),
                  height: AppChart.h36,
                  activeCount: wav == null ? 0 : null,
                ),
              ),
              if (m.duration case final d?)
                Text(
                  '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: AppText.body13.medium.muted,
                ),
            ],
          ),
          const HelpLine(text: _deviceNote, icon: AppIcons.info),
        ],
      ),
    );
  }
}

class _ScheduleCard extends ConsumerWidget {
  const _ScheduleCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 가구의 확인 시작과 일어나시는 시각을 따른다 (F14). 읽지 못하면 기본값
    final home = ref.watch(registeredHouseholdProvider).value;
    final life = home == null
        ? LifeSettings.defaults
        : ref.watch(lifeSettingsProvider(home.householdId)).value ??
              LifeSettings.defaults;
    // 기기의 확인 순서 (PRD 8장: 확인 시작, 5분 간격 3번)
    final items = [
      (
        '낮에 ${span(life.idleLimit)} 움직임이 없을 때',
        '5분 간격으로 최대 3번. 밤에는 쉬고 ${spokenTime(life.nightTo)}부터 다시 세요',
      ),
      ('어르신이 버튼을 누르면', '멈추고, 기본 안내 음성으로 "확인됐어요. 고맙습니다."라고 해요'),
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s10,
        children: [
          Text('언제 들려주나요?', style: AppText.body15.semibold),
          for (final (title, detail) in items)
            Row(
              spacing: AppSpace.s10,
              children: [
                const IconCircle(
                  size: AppSize.circle28,
                  color: AppColors.blue50,
                  child: AppIcon(
                    AppIcons.mic,
                    size: AppIconSize.sm,
                    color: AppColors.blue700,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpace.s1,
                    children: [
                      Text(title, style: AppText.body14.medium),
                      Text(detail, style: AppText.caption12.muted),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.items});

  /// 최근 것부터. 첫 번째가 지금 목소리다.
  final List<VoiceMessage> items;

  @override
  Widget build(BuildContext context) {
    return DividedCard(
      header: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s14,
          vertical: AppSpace.s12,
        ),
        child: Text('바꾼 기록', style: AppText.body13.semibold),
      ),
      children: [
        for (final (i, m) in items.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s14,
              vertical: AppSpace.s10,
            ),
            child: Row(
              spacing: AppSpace.s10,
              children: [
                TrailingTime(
                  when(m.createdAt, DateTime.now()),
                  style: AppText.caption12.medium.muted,
                  textAlign: TextAlign.start,
                ),
                Expanded(
                  child: Text(
                    i == 0 ? '지금 목소리' : '이전 목소리',
                    style: AppText.body13,
                  ),
                ),
                Expanded(
                  child: Text(
                    switch (m.by?.trim()) {
                      final name? when name.isNotEmpty => name,
                      _ => '보호자',
                    },
                    style: AppText.caption12.muted,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
