import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../data/life_settings_presenter.dart';
import '../../domain/life_settings.dart';

/// 바퀴 한 칸 높이 (글자를 키우면 같이 커진다)
const _itemHeight = 40.0;

/// 한 번에 보이는 칸 수
const _visibleItems = 5;

/// 시각 바퀴의 분 칸 (0, 10, …, 50)
const _minuteSteps = 60 ~/ timeStepMin;

/// C6 주무시는·일어나시는 시각을 10분 단위로 고른다. 고른 시각(0시부터 분)을 돌려주고,
/// 닫으면 null.
Future<int?> showTimeWheelSheet(
  BuildContext context, {
  required String title,
  required int initial,
}) => showModalBottomSheet<int>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  useRootNavigator: true,
  builder: (_) => _TimeSheet(title: title, initial: initial),
);

/// C6 외출·부재 "날짜 고르기": 오늘부터 30일 안의 날짜와 시각(10분 단위).
/// 고른 순간을 돌려주고, 닫으면 null.
Future<DateTime?> showAwayDateSheet(
  BuildContext context, {
  required DateTime initial,
  required DateTime now,
}) => showModalBottomSheet<DateTime>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  useRootNavigator: true,
  builder: (_) => _AwayDateSheet(initial: initial, now: now),
);

/// 손잡이 · 제목 · 바퀴 · 버튼으로 된 시트
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.title,
    required this.wheels,
    required this.button,
    this.note,
    this.error,
  });

  final String title;
  final List<Widget> wheels;
  final Widget button;
  final String? note;
  final String? error;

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
            Text(title, style: AppText.title20),
            Row(spacing: AppSpace.s8, children: wheels),
            if (note case final n?)
              Text(
                n,
                style: AppText.body15.semibold,
                textAlign: TextAlign.center,
              ),
            if (error case final e?)
              Text(e, style: AppText.body14.withColor(AppColors.red700)),
            button,
          ],
        ),
      ),
    );
  }
}

/// 바퀴 하나. 글자가 칸보다 넓으면 줄여서 넣는다.
class _Wheel extends StatelessWidget {
  const _Wheel({
    super.key,
    required this.controller,
    required this.labels,
    required this.onChanged,
    this.flex = 1,
  });

  final FixedExtentScrollController controller;
  final List<String> labels;
  final ValueChanged<int> onChanged;
  final int flex;

  @override
  Widget build(BuildContext context) {
    final extent = MediaQuery.textScalerOf(context).scale(_itemHeight);
    return Expanded(
      flex: flex,
      child: SizedBox(
        // 작은 폰에서 글자를 키워도 아래 단추가 보이게
        height: math.min(
          extent * _visibleItems,
          MediaQuery.sizeOf(context).height * 0.4,
        ),
        child: CupertinoPicker(
          scrollController: controller,
          itemExtent: extent,
          onSelectedItemChanged: onChanged,
          children: [
            for (final l in labels)
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(l, style: AppText.title18.medium),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TimeSheet extends StatefulWidget {
  const _TimeSheet({required this.title, required this.initial});

  final String title;
  final int initial;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late int _hour = widget.initial ~/ 60;
  late int _step = (widget.initial % 60) ~/ timeStepMin;
  late final _hours = FixedExtentScrollController(initialItem: _hour);
  late final _minutes = FixedExtentScrollController(initialItem: _step);

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _hour * 60 + _step * timeStepMin;
    return _SheetFrame(
      title: widget.title,
      wheels: [
        _Wheel(
          key: const ValueKey('hour-wheel'),
          controller: _hours,
          labels: [for (var h = 0; h < 24; h++) '$h시'],
          onChanged: (i) => setState(() => _hour = i),
        ),
        _Wheel(
          key: const ValueKey('minute-wheel'),
          controller: _minutes,
          labels: [
            for (var i = 0; i < _minuteSteps; i++)
              '${(i * timeStepMin).toString().padLeft(2, '0')}분',
          ],
          onChanged: (i) => setState(() => _step = i),
        ),
      ],
      note: clockText(value),
      button: AppButton(
        label: '이 시각으로 정하기',
        onPressed: () => Navigator.of(context).pop(value),
      ),
    );
  }
}

class _AwayDateSheet extends StatefulWidget {
  const _AwayDateSheet({required this.initial, required this.now});

  final DateTime initial;
  final DateTime now;

  @override
  State<_AwayDateSheet> createState() => _AwayDateSheetState();
}

class _AwayDateSheetState extends State<_AwayDateSheet> {
  late int _day;
  late int _hour;
  late int _step;
  late final FixedExtentScrollController _days;
  late final FixedExtentScrollController _hours;
  late final FixedExtentScrollController _minutes;

  @override
  void initState() {
    super.initState();
    final start = kstDayAt(widget.now, minute: 0);
    final day = kstDayAt(widget.initial, minute: 0);
    _day = (day.difference(start).inHours / 24).round().clamp(0, awayMaxDays);
    final m = kstMinuteOf(widget.initial);
    _hour = m ~/ 60;
    _step = (m % 60) ~/ timeStepMin;
    _days = FixedExtentScrollController(initialItem: _day);
    _hours = FixedExtentScrollController(initialItem: _hour);
    _minutes = FixedExtentScrollController(initialItem: _step);
  }

  @override
  void dispose() {
    _days.dispose();
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final until = kstDayAt(
      widget.now,
      days: _day,
      minute: _hour * 60 + _step * timeStepMin,
    );
    final error = awayError(until, widget.now);
    return _SheetFrame(
      title: '언제까지 외출하세요?',
      wheels: [
        _Wheel(
          key: const ValueKey('day-wheel'),
          controller: _days,
          flex: 3,
          labels: [
            for (var d = 0; d <= awayMaxDays; d++)
              dayText(kstDayAt(widget.now, days: d, minute: 0)),
          ],
          onChanged: (i) => setState(() => _day = i),
        ),
        _Wheel(
          key: const ValueKey('hour-wheel'),
          controller: _hours,
          flex: 2,
          labels: [for (var h = 0; h < 24; h++) '$h시'],
          onChanged: (i) => setState(() => _hour = i),
        ),
        _Wheel(
          key: const ValueKey('minute-wheel'),
          controller: _minutes,
          flex: 2,
          labels: [
            for (var i = 0; i < _minuteSteps; i++)
              '${(i * timeStepMin).toString().padLeft(2, '0')}분',
          ],
          onChanged: (i) => setState(() => _step = i),
        ),
      ],
      note: awayUntilText(until),
      error: error,
      button: AppButton(
        label: '이때까지 외출',
        onPressed: error == null
            ? () => Navigator.of(context).pop(until)
            : null,
      ),
    );
  }
}
