import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/layout.dart';
import '../domain/alert_models.dart';
import 'alert_providers.dart';

/// B4 푸시 알림 (개발용 미리 보기). 실제로는 폰 잠금 화면에 뜨는 모양이다.
class PushPreviewScreen extends ConsumerWidget {
  const PushPreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppColors.zinc900,
      appBar: AppBar(
        backgroundColor: AppColors.zinc900,
        foregroundColor: AppColors.white,
        title: Text(
          '푸시 미리 보기 (개발용)',
          style: AppText.body15.semibold.withColor(AppColors.white),
        ),
      ),
      body: AsyncBody(
        value: ref.watch(pushPreviewProvider),
        builder: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s14,
            AppSpace.s20,
            AppSpace.s14,
            AppSpace.s16,
          ),
          children: [
            Text(
              '10:05',
              style: AppText.display64.withColor(AppColors.white),
              textAlign: TextAlign.center,
            ),
            Text(
              '12월 30일 수요일',
              style: AppText.body15.withColor(AppColors.zinc300),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpace.s18),
            for (final p in list) ...[
              _PushCard(push: p),
              const SizedBox(height: AppSpace.s10),
            ],
            const SizedBox(height: AppSpace.s20),
            Text(
              '종류별 문구 예시 · 실제로는 내 가구 알림만 와요\n중요 알림 채널: 소리·진동, 잠금 화면에 내용 표시',
              style: AppText.caption11.withColor(AppColors.zinc400),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _PushCard extends StatelessWidget {
  const _PushCard({required this.push});

  final PushPreview push;

  (String, AppIcons, BadgeTone) get _badge => switch (push.kind) {
        PushKind.emergency => ('비상', AppIcons.siren, BadgeTone.red),
        PushKind.alert => ('알림', AppIcons.triangleAlert, BadgeTone.amber),
        PushKind.offline => ('연결 끊김', AppIcons.wifiOff, BadgeTone.zinc),
        PushKind.temperature => ('온도', AppIcons.triangleAlert, BadgeTone.amber),
      };

  @override
  Widget build(BuildContext context) {
    final (label, icon, tone) = _badge;
    return Container(
      padding: const EdgeInsets.all(AppSpace.s14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppRadius.sheet),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s6,
        children: [
          Row(
            spacing: AppSpace.s6,
            children: [
              Container(
                width: AppSpace.s20,
                height: AppSpace.s20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: const AppIcon(
                  AppIcons.bell,
                  size: AppIconSize.xs,
                  color: AppColors.primaryForeground,
                ),
              ),
              Text('안부등', style: AppText.caption12.semibold),
              Expanded(child: Text('· ${push.ago}', style: AppText.caption12.muted)),
              PillBadge(label: label, icon: icon, tone: tone),
            ],
          ),
          Text(push.title, style: AppText.body15.bold),
          Text(push.body, style: AppText.body13),
          if (push.actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.s4),
              child: Wrap(
                spacing: AppSpace.s18,
                children: [
                  for (final a in push.actions)
                    Text(
                      a,
                      style: AppText.body13.semibold.withColor(
                        a.startsWith('119') ? AppColors.red700 : AppColors.blue700,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
