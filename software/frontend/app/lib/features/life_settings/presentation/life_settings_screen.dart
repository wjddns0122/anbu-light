import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../../alerts/data/alert_presenter.dart' show span;
import '../../home/domain/home_repository.dart';
import '../../home/domain/home_state.dart';
import '../../home/presentation/home_providers.dart';
import '../../settings/presentation/widgets/settings_row.dart';
import '../data/life_settings_presenter.dart';
import '../domain/life_settings.dart';
import 'life_settings_providers.dart';
import 'widgets/time_wheel_sheet.dart';

/// C6 생활 시간 (F14): 주무시는 시간, 확인 시작, 외출·부재. 열 때 홈에 보이던 가구의 값을 고친다.
class LifeSettingsScreen extends ConsumerStatefulWidget {
  const LifeSettingsScreen({super.key});

  @override
  ConsumerState<LifeSettingsScreen> createState() => _LifeSettingsScreenState();
}

class _LifeSettingsScreenState extends ConsumerState<LifeSettingsScreen> {
  /// 고치는 가구. 여러 집을 맡으면 홈의 가구가 1분마다 바뀔 수 있어 처음 것으로 고정한다.
  HomeState? _home;

  @override
  Widget build(BuildContext context) {
    final shown = ref.watch(homeStateProvider);
    final home = _home ??= shown.value;
    return AppPage(
      header: const BackTitleBar(title: '생활 시간'),
      body: home == null
          ? AsyncBody(
              value: shown,
              errorText: (e) => e is NoHouseholdException
                  ? '연결된 가구가 없어요.\n기기를 등록하면 생활 시간을 정할 수 있어요.'
                  : null,
              builder: (_) => const SizedBox.shrink(),
            )
          : AsyncBody(
              value: ref.watch(lifeSettingsProvider(home.householdId)),
              builder: (settings) => _LifeForm(
                householdId: home.householdId,
                alias: home.alias,
                settings: settings,
              ),
            ),
    );
  }
}

class _LifeForm extends ConsumerStatefulWidget {
  const _LifeForm({
    required this.householdId,
    required this.alias,
    required this.settings,
  });

  final String householdId;
  final String alias;
  final LifeSettings settings;

  @override
  ConsumerState<_LifeForm> createState() => _LifeFormState();
}

class _LifeFormState extends ConsumerState<_LifeForm> {
  late int _from = widget.settings.nightFrom;
  late int _to = widget.settings.nightTo;
  late int _idle = _idleOf(widget.settings);
  bool _away = false;
  DateTime? _until;
  AwayChoice? _choice;

  /// 외출·부재를 고쳤고 아직 저장하지 않았는지
  bool _awayEdited = false;
  String? _error;
  bool _busy = false;

  bool get _ready => widget.settings.ready;

  static int _idleOf(LifeSettings s) =>
      idleLimitChoices.contains(s.idleLimitMin)
      ? s.idleLimitMin
      : defaultIdleLimitMin;

  @override
  void initState() {
    super.initState();
    _readAway();
  }

  void _readAway() {
    final now = DateTime.now();
    final until = widget.settings.awayUntil;
    _away = widget.settings.isAway(now);
    _until = _away ? until : null;
    _choice = _away ? AwayChoice.of(until!, now) : null;
  }

  /// 다시 읽은 값(다른 가족이나 기관이 바꾼 것)이 오면 고치지 않은 칸은 그것을 따른다.
  /// 다섯 값을 함께 저장하므로, 옛 값을 두면 남이 정한 외출 등을 되돌리게 된다.
  @override
  void didUpdateWidget(_LifeForm old) {
    super.didUpdateWidget(old);
    final (was, now) = (old.settings, widget.settings);
    if (identical(was, now)) return;
    if (_from == was.nightFrom) _from = now.nightFrom;
    if (_to == was.nightTo) _to = now.nightTo;
    if (_idle == _idleOf(was)) _idle = _idleOf(now);
    if (!_awayEdited) _readAway();
  }

  Future<void> _pickNight({required bool start}) async {
    final picked = await showTimeWheelSheet(
      context,
      title: start ? '주무시는 시간' : '일어나시는 시간',
      initial: start ? _from : _to,
    );
    if (picked == null || !mounted) return;
    setState(() => start ? _from = picked : _to = picked);
  }

  void _toggleAway(bool on) {
    setState(() {
      _awayEdited = true;
      _away = on;
      // 처음 켜면 가장 짧은 "오늘 저녁까지" (확인을 오래 쉬지 않게)
      if (on) {
        _choice = AwayChoice.tonight;
        _until = AwayChoice.tonight.untilFrom(DateTime.now());
      }
    });
  }

  Future<void> _choose(AwayChoice choice) async {
    final now = DateTime.now();
    if (choice != AwayChoice.pick) {
      setState(() {
        _awayEdited = true;
        _choice = choice;
        _until = choice.untilFrom(now);
      });
      return;
    }
    final picked = await showAwayDateSheet(
      context,
      initial: _until ?? AwayChoice.tomorrow.untilFrom(now)!,
      now: now,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _awayEdited = true;
      _choice = AwayChoice.pick;
      _until = picked;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!_ready) {
      notReady(context);
      return;
    }
    final now = DateTime.now();
    final until = _away ? _until : null;
    final problem =
        nightError(_from, _to) ??
        idleError(_from, _to, _idle) ??
        (until == null ? null : awayError(until, now));
    if (problem != null) {
      showAppMessage(context, problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(lifeSettingsActionsProvider)
          .save(
            widget.householdId,
            LifeSettings(
              nightFrom: _from,
              nightTo: _to,
              idleLimitMin: _idle,
              awayUntil: until,
            ),
          );
      if (!mounted) return;
      _awayEdited = false;
      showAppMessage(context, '저장했어요. 기기는 다음 소식을 보낼 때 받아요.');
      // 저장하는 동안 다른 탭으로 갔거나 누른 알림이 위에 열렸으면 그 화면을 바꾸지 않는다
      final visible =
          TickerMode.valuesOf(context).enabled &&
          (ModalRoute.of(context)?.isCurrent ?? true);
      if (visible) context.go(Routes.settings);
    } catch (e) {
      if (mounted) setState(() => _error = lifeSettingsErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nightProblem = nightError(_from, _to);
    final idleProblem = idleError(_from, _to, _idle);
    final until = _until;
    final awayProblem = _away && until != null
        ? awayError(until, DateTime.now())
        : null;
    final red = AppText.body14.withColor(AppColors.red700);
    Widget value(int minute) => Text(
      clockText(minute),
      style: AppText.body15.semibold.withColor(
        _ready ? AppColors.foreground : AppColors.mutedForeground,
      ),
    );

    return ScrollBody(
      padding: AppSpace.screenFlow,
      spacing: 0,
      children: [
        Text(
          '${widget.alias} 어르신 생활에 맞춰 두면 잘못 울리는 알림이 줄어요.',
          style: AppText.body14.muted,
        ),
        const SizedBox(height: AppSpace.s16),
        const SectionLabel('주무시는 시간'),
        const SizedBox(height: AppSpace.s8),
        DividedCard(
          children: [
            SettingsRow(
              icon: AppIcons.moon,
              label: '주무시는 시간',
              minHeight: AppSize.minTap,
              wideTrailing: true,
              trailing: value(_from),
              showChevron: _ready,
              onTap: _ready ? () => _pickNight(start: true) : null,
            ),
            SettingsRow(
              icon: AppIcons.clock,
              label: '일어나시는 시간',
              minHeight: AppSize.minTap,
              wideTrailing: true,
              trailing: value(_to),
              showChevron: _ready,
              onTap: _ready ? () => _pickNight(start: false) : null,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s8),
        if (nightProblem != null) ...[
          Text(nightProblem, style: red),
          const SizedBox(height: AppSpace.s6),
        ],
        const HelpLine(
          text: '이 시간에는 움직임이 없어도 여쭤보지 않고 기기 불도 꺼요.',
          icon: AppIcons.info,
        ),
        const SizedBox(height: AppSpace.s18),
        const SectionLabel('확인 시작'),
        const SizedBox(height: AppSpace.s8),
        Row(
          spacing: AppSpace.s6,
          children: [
            for (final c in idleLimitChoices)
              Expanded(
                child: _Option(
                  label: span(Duration(minutes: c)),
                  selected: _idle == c,
                  expand: true,
                  onTap: _ready ? () => setState(() => _idle = c) : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.s8),
        if (idleProblem != null) ...[
          Text(idleProblem, style: red),
          const SizedBox(height: AppSpace.s6),
        ],
        const HelpLine(
          text: '낮에 움직임이 이만큼 없으면 가족 목소리로 여쭤봐요. 짧을수록 빨리 알지만 잘못 울림이 늘어요.',
          icon: AppIcons.info,
        ),
        const SizedBox(height: AppSpace.s18),
        const SectionLabel('외출·부재'),
        const SizedBox(height: AppSpace.s8),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 줄 어디를 눌러도 켜고 끈다. 화면 읽기는 이름과 켜짐을 한 번에 읽는다.
              MergeSemantics(
                child: InkWell(
                  onTap: _ready ? () => _toggleAway(!_away) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s14,
                      vertical: AppSpace.s12,
                    ),
                    child: Row(
                      spacing: AppSpace.s12,
                      children: [
                        const AppIcon(
                          AppIcons.logOut,
                          size: AppIconSize.lg,
                          color: AppColors.mutedForeground,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppSpace.s2,
                            children: [
                              Text('외출·부재 중', style: AppText.body15),
                              if (_away && until != null)
                                Text(
                                  awayUntilText(until),
                                  style: AppText.body13.semibold.withColor(
                                    AppColors.blue700,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _away,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: _ready ? _toggleAway : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_away)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s14,
                    0,
                    AppSpace.s14,
                    AppSpace.s4,
                  ),
                  child: Wrap(
                    spacing: AppSpace.s6,
                    children: [
                      for (final c in AwayChoice.values)
                        _Option(
                          label: c.label,
                          selected: _choice == c,
                          pill: true,
                          onTap: () => _choose(c),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s8),
        if (awayProblem != null) ...[
          Text(awayProblem, style: red),
          const SizedBox(height: AppSpace.s6),
        ],
        const HelpLine(
          text: '이 동안은 여쭤보지 않고 끊김 알림도 쉬어요. 비상 버튼과 온도 알림은 그대로예요.',
          icon: AppIcons.info,
        ),
        const Spacer(),
        const SizedBox(height: AppSpace.s24),
        Text(
          changedText(widget.settings),
          style: AppText.caption12.muted,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpace.s10),
        if (_error case final e?) ...[
          Text(e, style: red),
          const SizedBox(height: AppSpace.s8),
        ],
        AppButton(label: '저장', onPressed: _busy ? null : _save),
      ],
    );
  }
}

/// 확인 시작 고르기(높이 44, 모서리 10)와 외출 빠른 선택(알약 모양).
/// 모양은 Figma대로 두고 누르는 곳은 48로 넓힌다.
class _Option extends StatelessWidget {
  const _Option({
    required this.label,
    required this.selected,
    required this.onTap,
    this.expand = false,
    this.pill = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// 칸을 가득 채운다 (확인 시작)
  final bool expand;

  /// 알약 모양 작은 칩 (외출 빠른 선택)
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final base = pill ? AppText.body13.medium : AppText.body15.medium;
    final style = selected
        ? (pill ? base : base.bold).withColor(AppColors.primaryForeground)
        : base;
    final radius = BorderRadius.circular(pill ? AppRadius.pill : AppRadius.lg);
    final box = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: pill ? 0 : AppSize.buttonSm,
        minWidth: expand ? double.infinity : 0,
      ),
      child: Material(
        color: selected ? AppColors.primary : AppColors.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: selected
              ? BorderSide.none
              : const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: pill
                ? const EdgeInsets.symmetric(
                    horizontal: AppSpace.s12,
                    vertical: AppSpace.s6,
                  )
                : const EdgeInsets.symmetric(
                    horizontal: AppSpace.s4,
                    vertical: AppSpace.s4,
                  ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              // "12시간"이 글자 중간에서 줄을 바꾸지 않게, 칸보다 넓으면 줄여서 넣는다
              child: pill
                  ? Text(label, style: style, textAlign: TextAlign.center)
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, style: style),
                    ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSize.minTap),
          child: Center(
            widthFactor: expand ? null : 1,
            heightFactor: 1,
            child: box,
          ),
        ),
      ),
    );
  }
}
