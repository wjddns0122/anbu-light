import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../domain/alert_models.dart';

/// B7 답 고르기. 고른 답(종료 사유)을 돌려준다 (닫으면 null).
/// 방문 요청은 알림을 닫지 않으므로 여기 두지 않는다.
Future<CloseReason?> showChooseAnswerSheet(BuildContext context) {
  return showModalBottomSheet<CloseReason>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // 하단 탭까지 덮는다 (Figma B7)
    useRootNavigator: true,
    builder: (_) => const _ChooseAnswerSheet(),
  );
}

class _Option {
  const _Option(
    this.reason,
    this.title,
    this.detail,
    this.icon,
    this.bg,
    this.fg,
  );

  final CloseReason reason;
  final String title;
  final String detail;
  final AppIcons icon;
  final Color bg;
  final Color fg;
}

const _options = [
  _Option(
    CloseReason.normal,
    '정상 · 통화했어요',
    '어르신과 통화해 괜찮은 걸 확인',
    AppIcons.check,
    AppColors.green50,
    AppColors.green700,
  ),
  _Option(
    CloseReason.outing,
    '외출 중이었어요',
    '나가 계셔서 움직임이 없었음',
    AppIcons.logOut,
    AppColors.blue50,
    AppColors.blue700,
  ),
  _Option(
    CloseReason.hospital,
    '병원에 계세요',
    '입원·진료 중',
    AppIcons.activity,
    AppColors.blue50,
    AppColors.blue700,
  ),
  _Option(
    CloseReason.ems,
    '119로 병원에 가셨어요',
    '구급대가 와서 옮겼음',
    AppIcons.siren,
    AppColors.red50,
    AppColors.red700,
  ),
  _Option(
    CloseReason.deviceIssue,
    '기기 문제 같아요',
    '플러그·센서 위치 확인 필요',
    AppIcons.wifiOff,
    AppColors.zinc50,
    AppColors.zinc700,
  ),
  _Option(
    CloseReason.falseAlarm,
    '잘못 울린 알림이에요',
    '어르신은 그대로였고 알림만 울렸음',
    AppIcons.info,
    AppColors.zinc50,
    AppColors.zinc700,
  ),
];

class _ChooseAnswerSheet extends StatefulWidget {
  const _ChooseAnswerSheet();

  @override
  State<_ChooseAnswerSheet> createState() => _ChooseAnswerSheetState();
}

class _ChooseAnswerSheetState extends State<_ChooseAnswerSheet> {
  CloseReason _selected = CloseReason.normal;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s20,
          AppSpace.s10,
          AppSpace.s20,
          AppSpace.s20,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpace.s12,
          children: [
            Center(
              child: Container(
                width: AppSize.sheetHandle,
                height: AppSpace.s4,
                decoration: BoxDecoration(
                  color: AppColors.zinc300,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s4,
              children: [
                Text('어떻게 확인하셨나요?', style: AppText.title20),
                Text(
                  '고른 답은 알림을 닫는 이유로 남아요. 틀린 알림을 줄이는 데 써요.',
                  style: AppText.body13.muted,
                ),
              ],
            ),
            Column(
              spacing: AppSpace.s8,
              children: [
                for (final o in _options)
                  _OptionTile(
                    option: o,
                    selected: o.reason == _selected,
                    onTap: () => setState(() => _selected = o.reason),
                  ),
              ],
            ),
            Row(
              spacing: AppSpace.s6,
              children: [
                const AppIcon(
                  AppIcons.phone,
                  size: AppIconSize.sm,
                  color: AppColors.red700,
                ),
                Expanded(
                  child: Text(
                    '위급해 보이면 고르지 말고 먼저 119에 전화하세요',
                    style: AppText.caption12.medium.withColor(AppColors.red700),
                  ),
                ),
              ],
            ),
            AppButton(
              label: '이 답으로 알림 닫기',
              onPressed: () => Navigator.of(context).pop(_selected),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _Option option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? AppColors.muted : AppColors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(
            color: selected ? AppColors.ring : AppColors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s14,
              vertical: AppSpace.s12,
            ),
            child: Row(
              spacing: AppSpace.s12,
              children: [
                IconCircle(
                  size: AppSize.circle32,
                  color: option.bg,
                  child: AppIcon(
                    option.icon,
                    size: AppIconSize.md,
                    color: option.fg,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpace.s1,
                    children: [
                      Text(option.title, style: AppText.body15.semibold),
                      Text(option.detail, style: AppText.caption12.muted),
                    ],
                  ),
                ),
                Container(
                  width: AppSpace.s20,
                  height: AppSpace.s20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? AppColors.primary : null,
                    border: selected
                        ? null
                        : Border.all(color: AppColors.border),
                  ),
                  child: selected
                      ? const AppIcon(
                          AppIcons.check,
                          size: AppIconSize.xs,
                          color: AppColors.primaryForeground,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
