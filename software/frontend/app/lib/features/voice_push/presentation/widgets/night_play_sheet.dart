import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';

/// B12에서 고른 것
enum NightPlay {
  /// 다음 일어나시는 시각에 튼다 (기본)
  morning,

  /// 받자마자 튼다
  now,
}

/// B12 음성 보내기 · 밤에 보낼 때. 고른 것을 돌려준다 (닫으면 null, 보내지 않는다).
/// [day]는 일어나시는 시각이 오는 날이다 (`morningDay`: "오늘", "내일", "조금 뒤").
/// [time]은 가구의 일어나시는 시각 글이다 (생활 시간 F14, 기본 "아침 7시").
Future<NightPlay?> showNightPlaySheet(
  BuildContext context, {
  required String day,
  required String time,
}) {
  return showModalBottomSheet<NightPlay>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    builder: (_) => _NightPlaySheet(day: day, time: time),
  );
}

class _Option {
  const _Option(
    this.value,
    this.title,
    this.detail,
    this.icon,
    this.bg,
    this.fg,
    this.button,
  );

  final NightPlay value;
  final String title;

  /// {day}는 일어나시는 시각이 오는 날, {time}은 그 시각으로 바꾼다
  final String detail;
  final AppIcons icon;
  final Color bg;
  final Color fg;

  /// 이것을 골랐을 때 아래 버튼 글
  final String button;
}

const _options = [
  _Option(
    NightPlay.morning,
    '{time}에 틀기',
    '{day} {time}에 기기에서 재생돼요',
    AppIcons.moon,
    AppColors.green50,
    AppColors.green700,
    '{time}에 틀기로 보내기',
  ),
  _Option(
    NightPlay.now,
    '지금 바로 틀기',
    '받자마자 재생돼요',
    AppIcons.send,
    AppColors.blue50,
    AppColors.blue700,
    '지금 바로 틀기로 보내기',
  ),
];

class _NightPlaySheet extends StatefulWidget {
  const _NightPlaySheet({required this.day, required this.time});

  final String day;
  final String time;

  @override
  State<_NightPlaySheet> createState() => _NightPlaySheetState();
}

class _NightPlaySheetState extends State<_NightPlaySheet> {
  NightPlay _selected = NightPlay.morning;

  @override
  Widget build(BuildContext context) {
    final chosen = _options.firstWhere((o) => o.value == _selected);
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
                Text('주무시는 시간이에요. 언제 틀까요?', style: AppText.title20),
                Text('어르신이 주무시고 계실 수 있어요.', style: AppText.body13.muted),
              ],
            ),
            Column(
              spacing: AppSpace.s8,
              children: [
                for (final o in _options)
                  _OptionTile(
                    option: o,
                    title: o.title.replaceAll('{time}', widget.time),
                    detail: o.detail
                        .replaceAll('{day}', widget.day)
                        .replaceAll('{time}', widget.time),
                    selected: o.value == _selected,
                    onTap: () => setState(() => _selected = o.value),
                  ),
              ],
            ),
            AppButton(
              label: chosen.button.replaceAll('{time}', widget.time),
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
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final _Option option;
  final String title;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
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
                      Text(title, style: AppText.body15.semibold),
                      Text(detail, style: AppText.caption12.muted),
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
