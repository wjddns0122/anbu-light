import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/app_version.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/layout.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../calls/presentation/call_elder.dart';
import '../../device_registration/domain/registration_models.dart';
import '../../home/domain/home_repository.dart';
import '../../home/domain/home_state.dart';
import '../../home/presentation/home_providers.dart';
import '../../life_settings/data/life_settings_presenter.dart';
import '../../life_settings/presentation/life_settings_providers.dart';
import '../../onboarding/presentation/onboarding_providers.dart';
import '../../text_size/domain/text_size.dart';
import '../../text_size/presentation/text_size_providers.dart';
import 'settings_providers.dart';
import 'widgets/settings_row.dart';

/// C5 설정. 한쪽을 읽지 못해도 나머지(로그아웃 포함)는 쓸 수 있게 따로 읽는다.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeStateProvider);
    final notifications = ref.watch(notificationStatusProvider).value;
    final textSize = ref.watch(textSizeProvider) ?? TextSize.normal;
    final version = ref.watch(appVersionProvider).value;
    final noHousehold = home.error is NoHouseholdException;
    final household = noHousehold ? null : home.value;
    // 홈에는 한 집만 보이지만, 전화번호와 생활 시간은 맡은 집을 모두 고칠 수 있게 한다.
    // 홈에서 사라진 집의 외출도 여기서 보고 끝낸다.
    final others = household == null
        ? const <MapEntry<String, String>>[]
        : [
            ...?ref.watch(householdAliasesProvider).value?.entries,
          ].where((e) => e.key != household.householdId).toList();
    return AppPage(
      header: const TabTitleBar(title: '설정'),
      body: ScrollBody(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          0,
          AppSpace.s16,
          AppSpace.s12,
        ),
        spacing: AppSpace.s8,
        children: [
          const _ProfileCard(),
          const SectionLabel('가구 · 기기'),
          DividedCard(
            children: [
              if (noHousehold)
                SettingsRow(
                  icon: AppIcons.qrCode,
                  label: '기기 등록하기',
                  onTap: () => context.push(Routes.registerQr),
                )
              else if (household == null)
                SettingsRow(
                  icon: AppIcons.house,
                  label: home.hasError ? '가구를 불러오지 못했어요' : '가구를 불러오는 중이에요',
                  showChevron: false,
                )
              else
                ..._householdRows(
                  context,
                  ref,
                  household,
                  others,
                  stale: home.hasError,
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
              if (household != null)
                _LifeRow(
                  home: RegisteredHousehold(
                    householdId: household.householdId,
                    alias: household.alias,
                  ),
                  showAlias: others.isNotEmpty,
                ),
              for (final MapEntry(:key, :value) in others)
                _LifeRow(
                  home: RegisteredHousehold(householdId: key, alias: value),
                  showAlias: true,
                ),
            ],
          ),
          const SectionLabel('알림'),
          DividedCard(
            children: [
              SettingsRow(
                icon: AppIcons.bell,
                label: '알림 받기',
                trailing: switch (notifications?.on) {
                  true => const PillBadge(label: '켜짐', tone: BadgeTone.green),
                  false => const PillBadge(label: '꺼짐', tone: BadgeTone.amber),
                  null => null,
                },
                onTap: () => context.go(Routes.settingsNotifications),
              ),
            ],
          ),
          const SectionLabel('기타'),
          DividedCard(
            children: [
              SettingsRow(
                icon: AppIcons.type,
                label: '글자 크기',
                trailing: Text(textSize.label, style: AppText.body13.muted),
                onTap: () => context.go(Routes.settingsTextSize),
              ),
              SettingsRow(
                icon: AppIcons.shieldCheck,
                label: '개인정보 · 수집 항목',
                onTap: () => context.go(Routes.settingsPrivacy),
              ),
              if (version != null)
                SettingsRow(
                  icon: AppIcons.info,
                  label: '앱 버전',
                  showChevron: false,
                  wideTrailing: true,
                  trailing: Text(version, style: AppText.body13.muted),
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
        ],
      ),
    );
  }

  List<Widget> _householdRows(
    BuildContext context,
    WidgetRef ref,
    HomeState h,
    List<MapEntry<String, String>> others, {
    required bool stale,
  }) {
    final guardians = ref.watch(guardianCountProvider(h.householdId)).value;
    return [
      SettingsRow(
        icon: AppIcons.house,
        label: h.alias,
        // 홈과 같은 규칙: 새로 읽지 못한 상태나 받은 적 없는 기기의 "끊김"은 보이지 않고,
        // "정상"은 언제 기준인지 같이 쓴다 (README 디자인 규칙)
        detail: stale
            ? '새로 불러오지 못했어요'
            : h is NormalHome
            ? h.checkedAt
            : null,
        trailing: stale || (h is OfflineHome && !h.everSeen)
            ? null
            : StatusBadge(h.status),
        onTap: () => context.go(Routes.home),
      ),
      _ElderPhoneRow(
        householdId: h.householdId,
        alias: h.alias,
        showAlias: others.isNotEmpty,
      ),
      for (final MapEntry(:key, :value) in others)
        _ElderPhoneRow(householdId: key, alias: value, showAlias: true),
      SettingsRow(
        icon: AppIcons.users,
        label: '함께 받는 가족',
        showChevron: false,
        trailing: guardians == null
            ? null
            : Text('나 포함 $guardians명', style: AppText.body13.muted),
      ),
    ];
  }
}

/// 생활 시간 (F14): 지금 값 요약 → C6
class _LifeRow extends ConsumerWidget {
  const _LifeRow({required this.home, required this.showAlias});

  final RegisteredHousehold home;

  /// 여러 집을 맡으면 어느 집 값인지 적는다
  final bool showAlias;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final life = ref.watch(lifeSettingsProvider(home.householdId));
    final settings = life.value;
    return SettingsRow(
      icon: AppIcons.clock,
      label: '생활 시간',
      detail: showAlias ? home.alias : null,
      // 글자를 키워도 넘치지 않게 요약이 줄을 바꾼다
      wideTrailing: true,
      trailing: settings == null
          ? life.hasError
                ? Text('읽지 못함', style: AppText.body13.muted)
                : null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(lifeSummary(settings), style: AppText.body13.muted),
                // 외출 중이면 아래 줄에 눈에 띄게 (C6 외출 줄과 같은 색)
                if (settings.isAway(DateTime.now()))
                  Text(
                    '외출 중',
                    style: AppText.body13.semibold.withColor(AppColors.blue700),
                  ),
              ],
            ),
      onTap: () => context.go(Routes.settingsLife, extra: home),
    );
  }
}

class _ElderPhoneRow extends ConsumerWidget {
  const _ElderPhoneRow({
    required this.householdId,
    required this.alias,
    required this.showAlias,
  });

  final String householdId;
  final String alias;

  /// 여러 집을 맡으면 어느 집 번호인지 적는다
  final bool showAlias;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = ref.watch(elderPhoneProvider(householdId));
    return SettingsRow(
      icon: AppIcons.phone,
      label: '어르신 전화번호',
      detail: showAlias ? alias : null,
      // 번호는 눌러야 보인다
      trailing: phone.isLoading
          ? null
          : Text(
              phone.hasError
                  ? '읽지 못함'
                  : phone.value == null
                  ? '없음'
                  : '저장됨',
              style: AppText.body13.muted,
            ),
      onTap: () => showElderPhoneSheet(
        context,
        householdId: householdId,
        alias: alias,
        current: phone.value,
      ),
    );
  }
}

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider);
    final p = profile.value;
    final name = p?.name ?? '';
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s12),
      onTap: () => context.go(Routes.settingsProfile),
      child: Row(
        spacing: AppSpace.s12,
        children: [
          IconCircle(
            size: AppSize.avatar,
            child: name.isEmpty
                ? const AppIcon(AppIcons.userRound, size: AppIconSize.lg)
                : Text(name.characters.first, style: AppText.body14.semibold),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s2,
              children: [
                Text(
                  p == null
                      ? '내 정보'
                      : name.isEmpty
                      ? '이름을 넣어 주세요'
                      : name,
                  style: AppText.body16.semibold,
                ),
                Text(
                  p?.maskedEmail ??
                      (profile.hasError ? '불러오지 못했어요' : '불러오는 중이에요'),
                  style: AppText.caption12.muted,
                ),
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
