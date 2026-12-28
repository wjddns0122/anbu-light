import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// 화면 위쪽(상태 표시줄 바로 아래)에 잠깐 뜨는 짧은 안내. 띄울 때는 `showAppMessage`를 쓴다.
///
/// 119 띠를 위급할 때만 두면서(F7) 화면 맨 아래가 주 버튼 자리가 되었다. 아래에 뜨는
/// SnackBar는 그 버튼을 4초 동안 가려 누를 수 없게 했으므로 위쪽에 띄운다.
/// - 앱 맨 위의 Overlay에 올린다. 화면을 옮겨도 남고(SnackBar처럼), 안내 밖은 그대로 눌린다.
/// - 비상 화면에서 글자를 키우면 119 버튼이 맨 위로 오므로, 그때만 [atBottom]으로 아래에 띄운다.
/// - 새 안내가 오면 앞의 것을 바로 바꾼다.
/// - 누르거나 바깥쪽으로 밀면 닫히고, 다 뜬 뒤 [duration]이 지나면 저절로 닫힌다. 단, 화면 읽기
///   (TalkBack)를 켜고 버튼이 있는 안내는 버튼까지 갈 수 있게 닫을 때까지 둔다 (SnackBar와 같다).
/// - 글자를 키우면 줄을 바꿔 아래로 늘어난다. 화면 읽기는 뜰 때 읽어 준다 (liveRegion).
class AppNotice extends StatefulWidget {
  const AppNotice._({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.atBottom,
    required this.onClosed,
    required this.onDisposed,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool atBottom;

  /// 닫는 움직임이 끝났을 때. Overlay에서 뺀다.
  final VoidCallback onClosed;

  /// 어떤 까닭으로든 화면에서 빠졌을 때 (앱을 다시 띄워 Overlay가 사라진 때 포함)
  final VoidCallback onDisposed;

  /// 다 뜬 뒤 저절로 닫히기까지 (SnackBar 기본값과 같다)
  static const duration = Duration(seconds: 4);

  /// 내려오고 올라가는 움직임
  static const motion = Duration(milliseconds: 250);

  /// 지금 떠 있는 안내
  static OverlayEntry? _entry;

  /// [message]를 위쪽에 띄운다. 떠 있던 안내는 바로 바꾼다.
  /// [actionLabel]을 주면 안내 아래 오른쪽에 버튼을 두고, 누르면 닫은 뒤 [onAction]을 부른다.
  static void show(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    bool atBottom = false,
  }) {
    // 맨 위 Navigator의 context(callElder 등)는 Overlay보다 위라서 Navigator에서 찾는다
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ??
        Navigator.maybeOf(context, rootNavigator: true)?.overlay;
    if (overlay == null) return;
    hide();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => AppNotice._(
        message: message,
        actionLabel: actionLabel,
        onAction: onAction,
        atBottom: atBottom,
        onClosed: () => _remove(entry),
        onDisposed: () {
          if (identical(_entry, entry)) _entry = null;
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  /// 떠 있는 안내를 움직임 없이 바로 닫는다.
  static void hide() {
    final entry = _entry;
    if (entry != null) _remove(entry);
  }

  /// [entry]가 아직 떠 있으면 뺀다. 이미 바뀌었거나 닫혔으면 그대로 둔다.
  static void _remove(OverlayEntry entry) {
    if (!identical(_entry, entry)) return;
    _entry = null;
    entry
      ..remove()
      ..dispose();
  }

  @override
  State<AppNotice> createState() => _AppNoticeState();
}

class _AppNoticeState extends State<AppNotice>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppNotice.motion,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late final Animation<Offset> _slide = Tween(
    begin: Offset(0, widget.atBottom ? 1 : -1),
    end: Offset.zero,
  ).animate(_curve);
  final _dismissKey = UniqueKey();

  /// 저절로 닫는 시계. SnackBar(ScaffoldMessenger)처럼 Timer를 쓰고 dispose에서 끈다.
  /// AnimationController로 4초를 세면 그동안 화면을 계속 다시 그리게 되어,
  /// 시험의 pumpAndSettle이 4초를 다 흘려보내 안내가 보이기도 전에 닫힌다.
  Timer? _timer;
  bool _closing = false;
  bool _accessibleNavigation = false;

  @override
  void initState() {
    super.initState();
    _controller
      ..addStatusListener(_onStatus)
      ..forward();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _startTimer();
    if (status == AnimationStatus.dismissed && _closing) widget.onClosed();
  }

  void _startTimer() {
    if (widget.actionLabel != null && _accessibleNavigation) return;
    _timer?.cancel();
    _timer = Timer(AppNotice.duration, _close);
  }

  /// 화면 밖으로 보내며 닫는다.
  void _close() {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    _controller.reverse();
  }

  /// 밀어서 이미 화면 밖으로 나갔으면 움직임 없이 뺀다.
  void _swiped() {
    _closing = true;
    _timer?.cancel();
    widget.onClosed();
  }

  void _act() {
    if (_closing) return; // 닫히는 동안 또 눌러도 한 번만
    _close();
    widget.onAction?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _accessibleNavigation = MediaQuery.accessibleNavigationOf(context);
    final action = widget.actionLabel;
    final radius = BorderRadius.circular(AppRadius.xl);
    return Positioned(
      top: widget.atBottom ? null : 0,
      bottom: widget.atBottom ? 0 : null,
      left: 0,
      right: 0,
      child: SlideTransition(
        position: _slide,
        child: FadeTransition(
          opacity: _curve,
          child: SafeArea(
            top: !widget.atBottom,
            bottom: widget.atBottom,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s12,
                vertical: AppSpace.s8,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSize.noticeMaxWidth,
                  ),
                  child: Dismissible(
                    key: _dismissKey,
                    direction: widget.atBottom
                        ? DismissDirection.down
                        : DismissDirection.up,
                    resizeDuration: null,
                    onDismissed: (_) => _swiped(),
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      onDismiss: _close,
                      child: Material(
                        color: AppColors.zinc900,
                        elevation: 6,
                        borderRadius: radius,
                        child: InkWell(
                          borderRadius: radius,
                          onTap: _close,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              AppSpace.s16,
                              AppSpace.s14,
                              AppSpace.s16,
                              action == null ? AppSpace.s14 : AppSpace.s4,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  widget.message,
                                  style: AppText.body15.paragraph.withColor(
                                    AppColors.white,
                                  ),
                                ),
                                if (action != null)
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: TextButton(
                                      onPressed: _act,
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppColors.white,
                                        minimumSize: const Size(
                                          AppSize.minTap,
                                          AppSize.minTap,
                                        ),
                                        textStyle: AppText.body15.semibold
                                            .copyWith(
                                              decoration:
                                                  TextDecoration.underline,
                                            ),
                                      ),
                                      child: Text(action),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
