import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../../alerts/presentation/widgets/timeline.dart';
import '../../device_registration/presentation/registration_providers.dart';
import '../data/voice_push_presenter.dart';
import '../domain/voice_push_models.dart';
import '../domain/voice_push_repository.dart';
import 'voice_push_providers.dart';

/// B11 음성 보내기 · 전달 상태 (F11)
/// 1초마다 서버에서 다시 읽어 단계를 보인다 (최대 2분). 그 뒤에는 화면을 다시 열거나
/// 앱으로 돌아오거나 "다시 확인하기"를 누르면 다시 지켜본다.
class VoicePushStatusScreen extends ConsumerStatefulWidget {
  const VoicePushStatusScreen({super.key, required this.pushId});

  final String pushId;

  @override
  ConsumerState<VoicePushStatusScreen> createState() =>
      _VoicePushStatusScreenState();
}

class _VoicePushStatusScreenState extends ConsumerState<VoicePushStatusScreen> {
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _resumeWatching);
  }

  @override
  void dispose() {
    _life?.dispose();
    super.dispose();
  }

  void _resumeWatching() {
    final watch = ref.read(voicePushWatchProvider(widget.pushId)).value;
    if (watch != null && watch.watching) return;
    _restart();
  }

  void _restart() =>
      ref.read(voicePushWatchProvider(widget.pushId).notifier).restart();

  @override
  Widget build(BuildContext context) {
    final alias = ref.watch(registeredHouseholdProvider).value?.alias;
    return AppPage(
      header: const BackTitleBar(title: '음성 보내기'),
      body: AsyncBody(
        value: ref.watch(voicePushWatchProvider(widget.pushId)),
        errorText: (e) => e is VoicePushException ? e.message : null,
        errorAction: (_) => AppButton(
          label: '다시 확인하기',
          expand: false,
          variant: AppButtonVariant.outline,
          onPressed: _restart,
        ),
        builder: (watch) {
          final now = ref.read(voicePushClockProvider)();
          final view = presentVoicePush(
            watch.push,
            alias: alias ?? '어르신',
            now: now,
          );
          final stopped = !watch.watching && !watch.push.settledAt(now);
          final again =
              view.status == VoicePushStatus.failed ||
              view.status == VoicePushStatus.expired;
          return ScrollBody(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s16,
              AppSpace.s8,
              AppSpace.s16,
              AppSpace.s12,
            ),
            spacing: AppSpace.s10,
            children: [
              _Hero(view: view),
              Row(
                spacing: AppSpace.s8,
                children: [
                  for (final (label, value) in view.stats)
                    Expanded(
                      child: StatTile(label: label, value: value),
                    ),
                ],
              ),
              AppCard(
                child: Column(
                  spacing: AppSpace.s8,
                  children: [
                    CardHeader(
                      title: '전달 기록',
                      subtitle: view.date,
                      large: true,
                    ),
                    for (final e in view.log) TimelineRow(entry: e),
                  ],
                ),
              ),
              if (watch.stale)
                HelpLine(
                  text: '새로 불러오지 못했어요. 지금과 다를 수 있어요.',
                  icon: AppIcons.triangleAlert,
                  style: AppText.body13.withColor(AppColors.amber800),
                ),
              if (stopped) ...[
                const HelpLine(
                  text: '2분이 지나 자동으로 확인하지 않아요.',
                  icon: AppIcons.info,
                ),
                TextAction(label: '다시 확인하기', onPressed: _restart),
              ],
              const Spacer(),
              if (again)
                AppButton(
                  label: '다시 녹음해서 보내기',
                  icon: AppIcons.mic,
                  variant: AppButtonVariant.outline,
                  onPressed: () => context.pushReplacement(Routes.voicePush),
                ),
              AppButton(label: '홈으로', onPressed: () => context.go(Routes.home)),
            ],
          );
        },
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.view});

  final VoicePushView view;

  @override
  Widget build(BuildContext context) {
    final (icon, bg, border, fg) = switch (view.status) {
      VoicePushStatus.sending => (
        AppIcons.send,
        AppColors.blue50,
        AppColors.blue200,
        AppColors.blue700,
      ),
      VoicePushStatus.delivered => (
        AppIcons.wifi,
        AppColors.blue50,
        AppColors.blue200,
        AppColors.blue700,
      ),
      VoicePushStatus.scheduled => (
        AppIcons.moon,
        AppColors.green50,
        AppColors.green200,
        AppColors.green700,
      ),
      VoicePushStatus.played || VoicePushStatus.heard => (
        AppIcons.circleCheck,
        AppColors.green50,
        AppColors.green200,
        AppColors.green700,
      ),
      VoicePushStatus.failed || VoicePushStatus.expired => (
        AppIcons.triangleAlert,
        AppColors.red50,
        AppColors.red200,
        AppColors.red700,
      ),
    };
    return Column(
      spacing: AppSpace.s6,
      children: [
        IconCircle(
          size: AppSize.circle52,
          color: bg,
          borderColor: border,
          child: AppIcon(icon, size: AppIconSize.hero, color: fg),
        ),
        Text(view.title, style: AppText.title22, textAlign: TextAlign.center),
        Text(
          view.subtitle,
          style: AppText.body14.muted,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
