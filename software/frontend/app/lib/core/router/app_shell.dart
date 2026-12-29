import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/app_icon.dart';

/// 하단 탭을 눌러 떠나기 전에 물을 것이 있는 화면이 [ask]를 넣어 둔다.
/// 탭으로 떠나는 것은 PopScope를 거치지 않는다.
class TabLeaveGuard {
  /// [from] 탭에서 [to] 탭을 눌렀을 때 떠나도 되면 true. 둘이 같으면 그 탭의 첫 화면으로 가서
  /// 위의 화면이 닫히고, 다르면 화면이 뒤에 남는다. [openInSettings]가 물으면 열려는 [path]와
  /// [extra]도 온다.
  Future<bool> Function({
    required int from,
    required int to,
    String? path,
    Object? extra,
  })?
  ask;
}

final tabLeaveGuardProvider = Provider<TabLeaveGuard>((_) => TabLeaveGuard());

/// 다른 탭에서 설정 탭의 [path]를 연다. 설정 탭에 두고 온 화면이 닫히므로,
/// 저장하지 않은 것(녹음 등)이 있으면 설정 탭을 다시 누른 것처럼 먼저 묻는다.
Future<void> openInSettings(
  BuildContext context,
  String path, {
  Object? extra,
}) async {
  const tab = AppShell.settingsTab;
  // 묻는 동안 누른 버튼이 사라져도(홈이 바뀜) 나가기로 했으면 연다
  final router = GoRouter.of(context);
  final guard = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(tabLeaveGuardProvider);
  if (guard.ask case final ask?) {
    if (!await ask(from: tab, to: tab, path: path, extra: extra)) return;
  }
  router.go(path, extra: extra);
}

/// 하단 탭(홈·알림·활동·설정)이 있는 화면 틀. Figma "앱/하단 탭".
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  /// 설정 탭의 순서 (홈·알림·활동·설정)
  static const settingsTab = 3;

  /// 다음에 누르면 첫 화면부터 열 탭. 탭은 마지막 화면을 기억하므로,
  /// 다 끝난 화면(B8 처리 완료 등)에서 떠날 때 여기에 넣는다.
  static final _resetOnReturn = <int>{};

  /// 지금 탭은 다음 방문 때 첫 화면부터 열게 하고 [target] 탭으로 간다.
  static void leaveAndReset(BuildContext context, int target) {
    final shell = StatefulNavigationShell.of(context);
    _resetOnReturn.add(shell.currentIndex);
    shell.goBranch(target);
  }

  Future<void> _go(TabLeaveGuard guard, int i) async {
    final from = navigationShell.currentIndex;
    if (guard.ask case final ask?) {
      if (!await ask(from: from, to: i)) return;
    }
    navigationShell.goBranch(
      i,
      initialLocation: i == from || _resetOnReturn.remove(i),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: AppBottomNav(
        currentIndex: navigationShell.currentIndex,
        onTap: (i) => unawaited(_go(ref.read(tabLeaveGuardProvider), i)),
      ),
    );
  }
}

class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const _items = [
    (AppIcons.house, '홈'),
    (AppIcons.bell, '알림'),
    (AppIcons.activity, '활동'),
    (AppIcons.settings, '설정'),
  ];

  @override
  Widget build(BuildContext context) {
    // Material 위에 그려야 InkWell 물결이 보인다.
    return Material(
      color: AppColors.background,
      shape: const Border(top: BorderSide(color: AppColors.border)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(
            top: AppSpace.s8,
            bottom: AppSpace.s12,
          ),
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: _NavItem(
                    icon: _items[i].$1,
                    label: _items[i].$2,
                    selected: i == currentIndex,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final AppIcons icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.foreground : AppColors.mutedForeground;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpace.s4,
            children: [
              Ink(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s16,
                  vertical: AppSpace.s4,
                ),
                decoration: BoxDecoration(
                  color: selected ? AppColors.secondary : null,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: AppIcon(icon, size: AppIconSize.xxl, color: color),
              ),
              Text(
                label,
                style: (selected ? AppText.body13.semibold : AppText.body13)
                    .withColor(color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
