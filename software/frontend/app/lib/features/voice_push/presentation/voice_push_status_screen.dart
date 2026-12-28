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
import '../../calls/presentation/call_elder.dart';
import '../../device_registration/domain/registration_models.dart';
import '../../device_registration/presentation/registration_providers.dart';
import '../data/voice_push_presenter.dart';
import '../domain/voice_push_models.dart';
import '../domain/voice_push_repository.dart';
import 'voice_push_providers.dart';

/// B11 음성 보내기 · 전달 상태 (F12)
/// 1초마다 서버에서 다시 읽어 단계를 보인다 (최대 2분). 그 뒤에는 앱으로 돌아오거나
/// "다시 확인하기"를 누르면 다시 지켜본다.
class VoicePushStatusScreen extends ConsumerStatefulWidget {
  const VoicePushStatusScreen({super.key, required this.pushId, this.home});

  final String pushId;

  /// 음성을 받은 가구. 없으면(개발용) 지금 보이는 가구의 별칭을 쓴다.
  final RegisteredHousehold? home;

  @override
  ConsumerState<VoicePushStatusScreen> createState() =>
      _VoicePushStatusScreenState();
}

class _VoicePushStatusScreenState extends ConsumerState<VoicePushStatusScreen> {
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _restart);
  }

  @override
  void dispose() {
    _life?.dispose();
    super.dispose();
  }

  /// 뒤에 있는 동안 타이머가 멈췄을 수 있어, 지켜보던 중이어도 처음부터 다시 본다.
  void _restart() =>
      ref.read(voicePushWatchProvider(widget.pushId).notifier).restart();

  @override
  Widget build(BuildContext context) {
    final alias =
        widget.home?.alias ??
        ref.watch(registeredHouseholdProvider).value?.alias;
    // 글자를 많이 키우면 시각이 숫자 중간에서 끊기므로 세 칸을 세로로 쌓는다
    final stack = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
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
            stale: watch.stale,
          );
          final stopped =
              !watch.watching && (watch.stale || !watch.push.settledAt(now));
          final scheduled = view.status == VoicePushStatus.scheduled;
          final again =
              view.status == VoicePushStatus.failed ||
              view.status == VoicePushStatus.unconfirmed ||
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
              if (stack)
                for (final (label, value) in view.stats)
                  StatTile(label: label, value: value)
              else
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
              if (stopped)
                HelpLine(
                  text: view.status == VoicePushStatus.sending
                      ? '2분이 지나 자동으로 확인하지 않아요. 기기가 24시간 안에 연결되면 틀어요. 다시 보내지 않아도 돼요.'
                      : '2분이 지나 자동으로 확인하지 않아요.',
                  icon: AppIcons.info,
                ),
              // 아침 대기는 다시 읽지 않으므로, 켜 둔 채 그 시각이 지나면 누르게 한다
              if (stopped || scheduled)
                TextAction(label: '다시 확인하기', onPressed: _restart),
              const Spacer(),
              // 이미 재생됐을 수도 있으므로 다시 보내기보다 전화를 먼저 둔다
              if (view.status == VoicePushStatus.unconfirmed)
                if (widget.home case final h?)
                  AppButton(
                    label: '전화 걸기',
                    icon: AppIcons.phone,
                    onPressed: () => callElder(
                      context,
                      householdId: h.householdId,
                      alias: h.alias,
                    ),
                  ),
              if (again)
                AppButton(
                  label: '다시 녹음해서 보내기',
                  icon: AppIcons.mic,
                  variant: AppButtonVariant.outline,
                  onPressed: () => context.pushReplacement(
                    Routes.voicePush,
                    extra: widget.home,
                  ),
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
      VoicePushStatus.failed ||
      VoicePushStatus.unconfirmed ||
      VoicePushStatus.expired => (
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
        // 단계가 바뀌면 화면 읽기로도 알린다
        Semantics(
          liveRegion: true,
          container: true,
          child: Column(
            spacing: AppSpace.s6,
            children: [
              Text(
                view.title,
                style: AppText.title22,
                textAlign: TextAlign.center,
              ),
              Text(
                view.subtitle,
                style: AppText.body14.muted,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
