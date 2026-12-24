import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/charts/ring_chart.dart';
import '../../../core/widgets/layout.dart';
import '../../onboarding/presentation/onboarding_providers.dart';
import 'registration_providers.dart';

/// A8 등록 완료. 기기의 첫 소식이 올 때까지 10초마다 다시 본다.
class RegistrationDoneScreen extends ConsumerStatefulWidget {
  const RegistrationDoneScreen({super.key});

  @override
  ConsumerState<RegistrationDoneScreen> createState() =>
      _RegistrationDoneScreenState();
}

class _RegistrationDoneScreenState
    extends ConsumerState<RegistrationDoneScreen> {
  late final Timer _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      final now = ref.read(registeredHouseholdProvider);
      // 대답을 기다리는 중이면 끊지 않는다 (늦은 통신에서 끝없이 다시 부르지 않게)
      if (now.isLoading || (now.value?.connected(DateTime.now()) ?? false)) {
        return;
      }
      ref.invalidate(registeredHouseholdProvider);
    });
  }

  @override
  void dispose() {
    _poll.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notificationsOn = ref.watch(notificationStatusProvider).value?.on;
    return AppPage(
      bannerSide: AppSpace.s20,
      body: AsyncBody(
        value: ref.watch(registeredHouseholdProvider),
        // 등록은 이미 끝났으므로 읽지 못해도 홈으로 갈 수 있게 한다
        errorAction: (_) => AppButton(
          label: '홈으로',
          expand: false,
          onPressed: () => context.go(Routes.home),
        ),
        builder: (home) {
          final connected = home?.connected(DateTime.now()) ?? false;
          return ScrollBody(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s20,
              AppSpace.s28,
              AppSpace.s20,
              AppSpace.s16,
            ),
            spacing: AppSpace.s14,
            children: [
              Center(
                child: RingChart.progress(
                  size: AppChart.ring88,
                  fraction: connected ? 1 : 0.5,
                  color: connected ? AppColors.chart2 : AppColors.amber500,
                  thicknessRatio: 0.12,
                  center: AppIcon(
                    connected ? AppIcons.check : AppIcons.hourglass,
                    size: AppIconSize.jumbo,
                    color: connected ? AppColors.chart2 : AppColors.amber600,
                  ),
                ),
              ),
              Column(
                spacing: AppSpace.s4,
                children: [
                  Text(
                    connected ? '${home!.alias} 등록을 마쳤어요' : '기기 소식을 기다리고 있어요',
                    style: AppText.title24,
                    textAlign: TextAlign.center,
                  ),
                  Text(
                    connected
                        ? '휴대폰에서 알림을 켜 두면 앱을 닫아도 알림이 와요.'
                        : '와이파이에 연결되면 1~2분 안에 와요. 오지 않으면 설정의 "기기 와이파이 다시 설정"을 눌러 주세요.',
                    style: AppText.body14.muted,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
              DividedCard(
                children: [
                  _CompletionRow(
                    label: '기기 등록',
                    value: home?.deviceId ?? '등록된 기기 없음',
                    done: home?.deviceId != null,
                  ),
                  _CompletionRow(
                    label: '기기 소식',
                    value: connected ? '받음' : '기다리는 중',
                    done: connected,
                  ),
                  if (notificationsOn != null)
                    _CompletionRow(
                      label: '알림 받기',
                      value: notificationsOn ? '켜짐' : '꺼짐',
                      done: notificationsOn,
                      notDoneIcon: AppIcons.triangleAlert,
                    ),
                ],
              ),
              const _WatchFlowCard(),
              const Spacer(),
              AppButton(label: '홈으로', onPressed: () => context.go(Routes.home)),
            ],
          );
        },
      ),
    );
  }
}

class _CompletionRow extends StatelessWidget {
  const _CompletionRow({
    required this.label,
    required this.value,
    required this.done,
    this.notDoneIcon = AppIcons.hourglass,
  });

  final String label;
  final String value;
  final bool done;

  /// 아직이면 보일 아이콘 (기다리는 중 / 꺼짐)
  final AppIcons notDoneIcon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s14,
        vertical: AppSpace.s12,
      ),
      child: Row(
        spacing: AppSpace.s10,
        children: [
          IconCircle(
            size: AppSize.circle22,
            color: done ? AppColors.green100 : AppColors.amber100,
            child: AppIcon(
              done ? AppIcons.check : notDoneIcon,
              size: AppIconSize.xxs,
              color: done ? AppColors.green700 : AppColors.amber800,
            ),
          ),
          Expanded(child: Text(label, style: AppText.body14.medium)),
          Flexible(
            child: Text(
              value,
              style: AppText.body13.medium.muted,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}

class _WatchFlowCard extends StatelessWidget {
  const _WatchFlowCard();

  // 판정값은 PRD 8장. 바뀌면 홈·알림의 상수와 함께 고친다.
  static const _steps = [
    (AppIcons.activity, AppColors.chart2, '8시간\n움직임 없음'),
    (AppIcons.mic, AppColors.blue600, '목소리로\n3번 여쭘'),
    (AppIcons.bell, AppColors.amber600, '대답 없으면\n보호자 알림'),
    (AppIcons.users, AppColors.red600, '30분 뒤\n기관 표시'),
  ];

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < _steps.length; i++) {
      final (icon, color, label) = _steps[i];
      if (i > 0) {
        children.add(
          const Padding(
            padding: EdgeInsets.only(top: AppSpace.s10),
            child: AppIcon(
              AppIcons.chevronRight,
              size: AppIconSize.sm,
              color: AppColors.mutedForeground,
            ),
          ),
        );
      }
      children.add(
        Expanded(
          child: Column(
            spacing: AppSpace.s6,
            children: [
              IconCircle(
                size: AppSize.circle36,
                child: AppIcon(icon, size: AppIconSize.lg, color: color),
              ),
              Text(
                label,
                style: AppText.caption11.muted,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s2,
            children: [
              Text('이렇게 지켜봐요', style: AppText.body15.semibold),
              Text('움직임이 없을 때 알림이 가는 순서', style: AppText.caption12.muted),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s2,
            children: children,
          ),
          Text(
            '기관 표시는 담당자가 연결된 뒤부터예요. 시간 기준은 시범 운영 뒤 바뀔 수 있어요',
            style: AppText.caption11.muted,
          ),
        ],
      ),
    );
  }
}
