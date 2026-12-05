import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/emergency_banner.dart';
import '../../../core/widgets/layout.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/settings_models.dart';
import 'settings_providers.dart';
import 'widgets/settings_row.dart';

/// C5 설정
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      header: const TabTitleBar(title: '설정'),
      body: AsyncBody(
        value: ref.watch(settingsProvider),
        builder: (s) => ScrollBody(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            0,
            AppSpace.s16,
            AppSpace.s12,
          ),
          spacing: AppSpace.s8,
          children: [
            _ProfileCard(settings: s),
            const SectionLabel('가구 · 기기'),
            DividedCard(
              children: [
                SettingsRow(
                  icon: AppIcons.house,
                  label: s.householdAlias,
                  trailing: PillBadge(
                    label: StatusBadge.labelOf(s.householdStatus),
                    icon: StatusBadge.iconOf(s.householdStatus),
                    tone: StatusBadge.toneOf(s.householdStatus),
                  ),
                  onTap: () => context.go(Routes.home),
                ),
                SettingsRow(
                  icon: AppIcons.users,
                  label: '함께 받는 가족',
                  trailing: Text(s.familyCount, style: AppText.body13.muted),
                  onTap: () {},
                ),
                SettingsRow(
                  icon: AppIcons.mic,
                  label: '가족 음성',
                  onTap: () => context.go(Routes.voice),
                ),
                SettingsRow(
                  icon: AppIcons.wifi,
                  label: '기기 와이파이 다시 설정',
                  onTap: () => context.go(Routes.settingsWifi),
                ),
              ],
            ),
            const SectionLabel('알림'),
            DividedCard(
              children: [
                SettingsRow(
                  icon: AppIcons.bell,
                  label: '알림 받기',
                  showChevron: false,
                  trailing: SettingsSwitch(
                    value: s.notificationsOn,
                    onChanged: ref
                        .read(settingsProvider.notifier)
                        .setNotifications,
                  ),
                ),
                SettingsRow(
                  icon: AppIcons.moon,
                  label: '밤에도 소리로 받기',
                  showChevron: false,
                  trailing: SettingsSwitch(
                    value: s.nightSoundOn,
                    onChanged: ref
                        .read(settingsProvider.notifier)
                        .setNightSound,
                  ),
                ),
              ],
            ),
            const SectionLabel('기타'),
            DividedCard(
              children: [
                SettingsRow(
                  icon: AppIcons.shieldCheck,
                  label: '개인정보 · 수집 항목',
                  onTap: () {},
                ),
                SettingsRow(
                  icon: AppIcons.logOut,
                  label: '로그아웃',
                  danger: true,
                  showChevron: false,
                  // 라우터가 로그아웃을 보고 로그인 화면으로 보낸다.
                  onTap: () => ref.read(authSessionProvider.notifier).signOut(),
                ),
              ],
            ),
            const Spacer(),
            const SizedBox(height: AppSpace.s4),
            const EmergencyBanner(),
          ],
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.settings});

  final SettingsData settings;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s12),
      onTap: () {},
      child: Row(
        spacing: AppSpace.s12,
        children: [
          IconCircle(
            size: AppSize.avatar,
            child: Text(settings.initial, style: AppText.body14.semibold),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s2,
              children: [
                Text(settings.guardianName, style: AppText.body16.semibold),
                Text(settings.maskedEmail, style: AppText.caption12.muted),
              ],
            ),
          ),
          const AppIcon(
            AppIcons.chevronRight,
            size: AppIconSize.lg,
            color: AppColors.mutedForeground,
          ),
        ],
      ),
    );
  }
}
