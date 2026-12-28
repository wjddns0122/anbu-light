import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/household_status.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/layout.dart';
import '../../auth/domain/auth_repository.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/text_size.dart';
import 'text_size_providers.dart';
import 'text_size_scope.dart';

/// A0 글자 크기 (F13). 처음 켤 때 로그인 전에 한 번 보이고, 설정 → 글자 크기에서 다시 연다.
/// 고르는 동안은 미리 보기만 바뀌고, 버튼을 누르면 앱 전체에 적용해 이 폰에 저장한다.
class TextSizeScreen extends ConsumerStatefulWidget {
  const TextSizeScreen({super.key, this.fromSettings = false});

  /// 설정에서 연 경우 (뒤로 가기 막대와 저장 버튼)
  final bool fromSettings;

  @override
  ConsumerState<TextSizeScreen> createState() => _TextSizeScreenState();
}

class _TextSizeScreenState extends ConsumerState<TextSizeScreen> {
  /// 처음에는 추천인 "크게"를 골라 둔다.
  late TextSize _selected = ref.read(textSizeProvider) ?? TextSize.large;
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    var saved = true;
    try {
      await ref.read(textSizeProvider.notifier).choose(_selected);
    } catch (_) {
      saved = false; // 이번에는 고른 크기로 보인다
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!saved) {
      showAppMessage(context, '이 폰에 저장하지 못했어요. 다음에 앱을 열면 다시 골라 주세요.');
    }
    if (widget.fromSettings) {
      if (saved) showAppMessage(context, '글자 크기를 바꿨어요.');
      context.canPop() ? context.pop() : context.go(Routes.settings);
    } else {
      context.go(ref.read(authSessionProvider) ? Routes.home : Routes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.fromSettings;
    // 휴대폰 글자가 이미 크면 배율이 2배에서 멈춰, 다르게 골라도 같은 크기일 수 있다
    double scaleOf(TextSize size) =>
        TextSizeScope.previewOf(context, size).scale(16);
    final max = scaleOf(TextSize.extraLarge);
    return AppPage(
      header: settings ? const BackTitleBar(title: '글자 크기') : null,
      body: ScrollBody(
        padding: settings
            ? AppSpace.screenFlow
            : const EdgeInsets.fromLTRB(
                AppSpace.s24,
                AppSpace.s36,
                AppSpace.s24,
                AppSpace.s16,
              ),
        spacing: 0,
        children: [
          if (!settings) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: AppSize.logo,
                height: AppSize.logo,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppSpace.s14),
                ),
                alignment: Alignment.center,
                child: const AppIcon(
                  AppIcons.type,
                  size: AppIconSize.hero,
                  color: AppColors.primaryForeground,
                ),
              ),
            ),
            const SizedBox(height: AppSpace.s20),
            Text('글자 크기를 골라 주세요', style: AppText.title24),
            const SizedBox(height: AppSpace.s6),
          ],
          Text(
            scaleOf(TextSize.normal) == max
                ? '휴대폰 글자가 이미 커서 여기서는 더 커지지 않아요.'
                : scaleOf(TextSize.large) == max
                ? '휴대폰 글자가 이미 커서 "크게"와 "아주 크게"가 같아요.'
                : '고른 크기로 앱의 모든 글자가 바뀌어요.',
            style: AppText.body15.muted.paragraph,
          ),
          const SizedBox(height: AppSpace.s20),
          _Preview(size: _selected),
          const SizedBox(height: AppSpace.s16),
          _SizeOptions(
            selected: _selected,
            onSelected: (size) => setState(() => _selected = size),
          ),
          const Spacer(),
          const SizedBox(height: AppSpace.s24),
          AppButton(
            label: settings ? '이 크기로 저장' : '이 크기로 시작하기',
            onPressed: _busy ? null : _save,
          ),
          if (!settings) ...[
            const SizedBox(height: AppSpace.s12),
            Text(
              '설정 → 글자 크기에서 언제든 바꿀 수 있어요.',
              style: AppText.body13.muted,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

/// 고른 크기로 보이는 홈 한 줄 (예시 가구)
class _Preview extends StatelessWidget {
  const _Preview({required this.size});

  final TextSize size;

  @override
  Widget build(BuildContext context) {
    const normal = HouseholdStatus.normal;
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextSizeScope.previewOf(context, size)),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpace.s6,
          children: [
            Text(
              '미리 보기 · ${size.label}',
              style: AppText.caption12.semibold.muted,
            ),
            Wrap(
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  loginPreviewExample.alias,
                  style: AppText.title18.semibold,
                ),
                PillBadge(
                  label: StatusBadge.labelOf(normal),
                  icon: StatusBadge.iconOf(normal),
                  tone: StatusBadge.toneOf(normal),
                ),
              ],
            ),
            Text('10:03에 움직임이 있었어요', style: AppText.title18.medium),
            Text(loginPreviewExample.lastSeenText, style: AppText.body15.muted),
          ],
        ),
      ),
    );
  }
}

class _SizeOptions extends StatelessWidget {
  const _SizeOptions({required this.selected, required this.onSelected});

  final TextSize selected;
  final ValueChanged<TextSize> onSelected;

  @override
  Widget build(BuildContext context) {
    return DividedCard(
      children: [
        for (final size in TextSize.values)
          _SizeRow(
            size: size,
            selected: size == selected,
            onTap: () => onSelected(size),
          ),
      ],
    );
  }
}

class _SizeRow extends StatelessWidget {
  const _SizeRow({
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final TextSize size;
  final bool selected;
  final VoidCallback onTap;

  /// 견본 "가"의 크기 (Figma 15 · 18 · 21)
  static const _sample = {
    TextSize.normal: 15.0,
    TextSize.large: 18.0,
    TextSize.extraLarge: 21.0,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? AppColors.muted : AppColors.card,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s16,
              vertical: AppSpace.s12,
            ),
            child: Row(
              spacing: AppSpace.s14,
              children: [
                // 글자를 키워도 견본이 칸 밖으로 나가지 않게 칸이 같이 커진다.
                Container(
                  constraints: const BoxConstraints(
                    minWidth: AppSize.textSample,
                    minHeight: AppSize.textSample,
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(AppSpace.s2),
                  decoration: BoxDecoration(
                    color: selected ? AppColors.card : AppColors.muted,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Text(
                    '가',
                    style: AppText.body15.bold.copyWith(
                      fontSize: _sample[size],
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpace.s2,
                    children: [
                      Text(
                        size.label,
                        style: selected
                            ? AppText.body16.bold
                            : AppText.body16.semibold,
                      ),
                      Text(size.detail, style: AppText.caption12.muted),
                    ],
                  ),
                ),
                _Radio(selected: selected),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 고름 표시 (22 동그라미)
class _Radio extends StatelessWidget {
  const _Radio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppSize.circle22,
      height: AppSize.circle22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.primary : null,
        border: selected
            ? null
            : Border.all(color: AppColors.zinc300, width: 1.5),
      ),
      child: selected
          ? const AppIcon(
              AppIcons.check,
              size: AppIconSize.sm,
              color: AppColors.primaryForeground,
            )
          : null,
    );
  }
}
