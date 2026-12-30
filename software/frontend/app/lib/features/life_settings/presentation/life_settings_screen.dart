import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_shell.dart';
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
import '../../device_registration/domain/registration_models.dart';
import '../../home/domain/home_repository.dart';
import '../../home/presentation/home_providers.dart';
import '../../settings/presentation/widgets/settings_row.dart';
import '../data/life_settings_presenter.dart';
import '../domain/life_settings.dart';
import 'life_settings_providers.dart';
import 'widgets/time_wheel_sheet.dart';

/// C6 생활 시간 (F14): 주무시는 시간, 확인 시작, 외출·부재. [home]을 받지 못하면 홈에 보이던 가구다.
class LifeSettingsScreen extends ConsumerStatefulWidget {
  const LifeSettingsScreen({super.key, this.home});

  final RegisteredHousehold? home;

  @override
  ConsumerState<LifeSettingsScreen> createState() => _LifeSettingsScreenState();
}

class _LifeSettingsScreenState extends ConsumerState<LifeSettingsScreen> {
  /// 고치는 가구. 여러 집을 맡으면 홈의 가구가 1분마다 바뀔 수 있어 처음 것으로 고정한다.
  late RegisteredHousehold? _home = widget.home;

  final _form = GlobalKey<_LifeFormState>();

  @override
  Widget build(BuildContext context) {
    final shown = ref.watch(homeStateProvider);
    final home = _home ??= switch (shown.value) {
      final h? => RegisteredHousehold(
        householdId: h.householdId,
        alias: h.alias,
      ),
      null => null,
    };
    return AppPage(
      header: BackTitleBar(
        title: '생활 시간',
        onBack: () => switch (_form.currentState) {
          final form? => form._leave(),
          null => _goBack(context),
        },
      ),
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
                key: _form,
                openedFor: widget.home?.householdId,
                householdId: home.householdId,
                alias: home.alias,
                settings: settings,
              ),
            ),
    );
  }
}

void _goBack(BuildContext context) =>
    context.canPop() ? context.pop() : context.go(Routes.settings);

class _LifeForm extends ConsumerStatefulWidget {
  const _LifeForm({
    super.key,
    required this.openedFor,
    required this.householdId,
    required this.alias,
    required this.settings,
  });

  /// 화면을 열 때 받은 가구. 라우터가 이것으로 같은 화면인지 가른다. 받지 못했으면 null.
  final String? openedFor;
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

  /// 나갈지 묻는 창이 떠 있는지
  bool _asking = false;

  /// 저장했고 아직 알리지 않았는지
  bool _saved = false;

  /// 저장하는 동안 홈의 "외출 중이에요"로 다시 열었는지. 이어서 고치려는 것이므로 저장이 끝나도 머문다.
  bool _reopened = false;

  /// 방금 저장한 값. 다시 읽은 값이 올 때까지 이것과 견준다 (가려진 화면은 늦게 읽는다).
  LifeSettings? _savedValue;

  LifeSettings get _base => _savedValue ?? widget.settings;

  late final TabLeaveGuard _guard = ref.read(tabLeaveGuardProvider);

  DateTime _now() => ref.read(lifeSettingsClockProvider)();

  bool get _ready => widget.settings.ready;

  /// 고칠 수 있는지. 저장하는 동안 고친 값은 저장되지 않으므로 잠근다.
  bool get _open => _ready && !_busy;

  /// 고치고 저장하지 않은 것이 있는지
  bool get _unsaved => _busy || _differs(_base);

  bool _differs(LifeSettings s) =>
      _from != s.nightFrom ||
      _to != s.nightTo ||
      _idle != _idleOf(s) ||
      _awayEdited && _awayDiffers(s);

  bool _awayDiffers(LifeSettings s) =>
      _away != s.isAway(_now()) || _away && _until != s.awayUntil;

  /// 다른 탭으로 가거나 누른 알림이 위에 열리면 false. 묻는 창은 가리지 않는다.
  bool get _visible =>
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _leave() async {
    if (await _confirmLeave() && mounted) _goBack(context);
  }

  /// 하단 탭을 눌렀을 때. 이 화면 위에 알림이 열려 있어도 함께 닫히므로 묻는다.
  /// 다른 탭으로 가면 이 화면이 뒤에 남아 저장한 결과를 알리므로, 저장 중에는 묻지 않는다.
  /// 홈의 "외출 중이에요"로 같은 집을 다시 열면 고치던 화면이 그대로 보이므로 묻지 않는다.
  Future<bool> _leaveTab({
    required int from,
    required int to,
    String? path,
    Object? extra,
  }) async {
    if (path == Routes.settingsLife &&
        extra is RegisteredHousehold &&
        extra.householdId == widget.openedFor) {
      _reopened = _busy;
      return true;
    }
    final closes = to == from;
    if (from != AppShell.settingsTab || _busy && !closes) return true;
    if (!await _confirmLeave()) return false;
    if (mounted && !closes) setState(_discard);
    return true;
  }

  void _discard() {
    final s = _base;
    _from = s.nightFrom;
    _to = s.nightTo;
    _idle = _idleOf(s);
    _awayEdited = false;
    _error = null;
    _readAway();
  }

  /// 저장하지 않은 것이 있으면 묻는다. 외출을 켠 것만으로 적용됐다고 믿기 쉽다.
  Future<bool> _confirmLeave() async {
    if (_asking) return false;
    if (!_unsaved) return true;
    _asking = true;
    final busy = _busy;
    final out = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(
          busy ? '아직 저장하고 있어요' : '저장하지 않고 나갈까요?',
          style: AppText.title18,
        ),
        content: Text(
          busy ? '지금 나가면 저장됐는지 알려 드리지 못해요.' : '바꾼 내용은 저장을 눌러야 적용돼요.',
          style: AppText.body15,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('머무르기', style: AppText.body15.semibold),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('나가기', style: AppText.body15.semibold),
          ),
        ],
      ),
    );
    _asking = false;
    if (!mounted) return false;
    // 묻는 동안 저장이 끝났으면 나가는 대신 그 결과를 알린다.
    // 답하지 않고 닫혔으면(누른 알림이 열릴 때) 지금 화면을 바꾸지 않는다.
    if (busy && !_busy) {
      if (out ?? false) _reopened = false;
      _finish(go: out != null);
      return false;
    }
    return out ?? false;
  }

  static int _idleOf(LifeSettings s) =>
      idleLimitChoices.contains(s.idleLimitMin)
      ? s.idleLimitMin
      : defaultIdleLimitMin;

  @override
  void initState() {
    super.initState();
    _readAway();
    _guard.ask = _leaveTab;
  }

  @override
  void dispose() {
    // 다른 가구의 화면이 먼저 넣었으면 그대로 둔다
    if (_guard.ask == _leaveTab) _guard.ask = null;
    super.dispose();
  }

  void _readAway() {
    final now = _now();
    final until = _base.awayUntil;
    _away = _base.isAway(now);
    _until = _away ? until : null;
    _choice = _away ? AwayChoice.of(until!, now) : null;
  }

  /// 다시 읽은 값(다른 가족이나 기관이 바꾼 것)이 오면 고치지 않은 칸은 그것을 따른다.
  /// 네 값을 함께 저장하므로, 옛 값을 두면 남이 정한 외출 등을 되돌리게 된다.
  @override
  void didUpdateWidget(_LifeForm old) {
    super.didUpdateWidget(old);
    final now = widget.settings;
    if (identical(old.settings, now)) return;
    final was = _savedValue ?? old.settings;
    _savedValue = null;
    final edited = _differs(was);
    if (_from == was.nightFrom) _from = now.nightFrom;
    if (_to == was.nightTo) _to = now.nightTo;
    if (_idle == _idleOf(was)) _idle = _idleOf(now);
    // 켰다가 도로 끈 것처럼 바뀐 것이 없으면 고친 것으로 보지 않는다
    if (!_awayEdited || !_awayDiffers(was)) {
      _awayEdited = false;
      _readAway();
    }
    // 답이 늦어 실패로 보았지만 저장된 것이었다
    if (edited && !_differs(now)) _error = null;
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
      // 처음 켜면 가장 짧은 것: "오늘 저녁까지", 18시가 지났으면 "내일까지" (확인을 오래 쉬지 않게)
      if (on) {
        final now = _now();
        _choice = AwayChoice.at(now).first;
        _until = _choice!.untilFrom(now);
      }
    });
  }

  Future<void> _choose(AwayChoice choice) async {
    final now = _now();
    if (choice != AwayChoice.pick) {
      setState(() {
        _awayEdited = true;
        // 화면을 켜 둔 사이 18시가 지났으면 남은 것 가운데 가장 짧은 것
        _choice = choice.untilFrom(now) == null
            ? AwayChoice.at(now).first
            : choice;
        _until = _choice!.untilFrom(now);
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

  /// 고른 외출 끝 시각의 문제. 고치지 않은 외출이 방금 끝난 것은 문제가 아니다.
  String? _awayProblem(DateTime now) => switch (_until) {
    final until? when _away && _awayEdited => awayError(until, now),
    _ => null,
  };

  Future<void> _save() async {
    if (_busy) return;
    if (!_ready) {
      notReady(context);
      return;
    }
    final now = _now();
    final until = _away ? _until : null;
    final problem =
        nightError(_from, _to) ??
        idleError(_from, _to, _idle) ??
        _awayProblem(now);
    if (problem != null) {
      showAppMessage(context, problem);
      return;
    }
    setState(() {
      _busy = true;
      _reopened = false;
      _error = null;
    });
    // 고친 칸만 바꾼다. 나머지는 저장 직전에 다시 읽은 값을 그대로 둔다.
    final base = _base;
    final from = _from == base.nightFrom ? null : _from;
    final to = _to == base.nightTo ? null : _to;
    final idle = _idle == _idleOf(base) ? null : _idle;
    final awayEdited = _awayEdited && _awayDiffers(base);
    try {
      final saved = await ref
          .read(lifeSettingsActionsProvider)
          .edit(
            widget.householdId,
            (latest) => latest.copyWith(
              nightFrom: from,
              nightTo: to,
              idleLimitMin: idle,
              awayUntil: awayEdited ? until : null,
              clearAway: awayEdited ? until == null : !latest.isAway(now),
            ),
          );
      if (!mounted) return;
      _savedValue = saved;
      _discard();
      _saved = true;
      _finish();
    } catch (e) {
      if (!mounted) return;
      final text = lifeSettingsErrorText(e);
      setState(() => _error = text);
      // 다른 탭에 있거나 묻는 창이 떠 있으면 화면 안의 글을 보지 못한다
      if (!_visible || _asking) showAppMessage(context, text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 저장했다고 알리고 설정으로 간다. 다른 화면을 보고 있거나 다시 열었으면 화면을 바꾸지 않는다.
  void _finish({bool go = true}) {
    if (!_saved || _asking) return;
    _saved = false;
    showAppMessage(context, '저장했어요. 기기는 다음 소식을 보낼 때 받아요.');
    if (go && !_reopened && _visible) context.go(Routes.settings);
  }

  @override
  Widget build(BuildContext context) {
    final nightProblem = nightError(_from, _to);
    final idleProblem = idleError(_from, _to, _idle);
    final until = _until;
    final awayProblem = _awayProblem(_now());
    final red = AppText.body14.withColor(AppColors.red700);
    Widget value(int minute) => Text(
      clockText(minute),
      style: AppText.body15.semibold.withColor(
        _ready ? AppColors.foreground : AppColors.mutedForeground,
      ),
    );

    return PopScope(
      canPop: !_unsaved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: ScrollBody(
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
                onTap: _open ? () => _pickNight(start: true) : null,
              ),
              SettingsRow(
                icon: AppIcons.clock,
                label: '일어나시는 시간',
                minHeight: AppSize.minTap,
                wideTrailing: true,
                trailing: value(_to),
                showChevron: _ready,
                onTap: _open ? () => _pickNight(start: false) : null,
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
                    onTap: _open ? () => setState(() => _idle = c) : null,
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
                    onTap: _open ? () => _toggleAway(!_away) : null,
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
                            onChanged: _open ? _toggleAway : null,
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
                        for (final c in AwayChoice.at(_now()))
                          _Option(
                            label: c.label,
                            selected: _choice == c,
                            pill: true,
                            onTap: _open ? () => _choose(c) : null,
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
            text:
                '이 동안은 여쭤보지 않고 끊김 알림도 쉬어요. 비상 버튼과 온도 알림은 그대로고, 이미 시작한 확인도 끝까지 해요.',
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
          AppButton(
            label: _busy ? '저장하고 있어요' : '저장',
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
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
