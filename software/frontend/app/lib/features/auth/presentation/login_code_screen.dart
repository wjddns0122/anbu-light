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
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/layout.dart';
import '../domain/auth_repository.dart';
import 'auth_messages.dart';
import 'auth_providers.dart';
import 'widgets/code_input.dart';

/// A2 로그인 · 코드 입력 (F2)
class LoginCodeScreen extends ConsumerStatefulWidget {
  const LoginCodeScreen({super.key});

  @override
  ConsumerState<LoginCodeScreen> createState() => _LoginCodeScreenState();
}

class _LoginCodeScreenState extends ConsumerState<LoginCodeScreen> {
  static const _length = 6;
  String _code = '';
  bool _busy = false;
  bool _wrong = false;

  void _add(String d) {
    if (_code.length < _length) {
      setState(() {
        _code += d;
        _wrong = false;
      });
    }
  }

  void _delete() {
    if (_code.isNotEmpty) {
      setState(() => _code = _code.substring(0, _code.length - 1));
    }
  }

  Future<void> _confirm() async {
    setState(() => _busy = true);
    final email = ref.read(loginEmailProvider);
    final bool ok;
    try {
      ok = await ref.read(authRepositoryProvider).verifyCode(email, _code);
    } on AuthFailure catch (e) {
      if (mounted) showAppMessage(context, authFailureMessage(e.kind));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    // 맞든 틀리든 칸을 비운다. 다음 화면에서 돌아와 같은 코드로 또 넘어가지 않게.
    setState(() {
      _code = '';
      _wrong = !ok;
    });
    if (!ok) return;
    ref.read(authSessionProvider.notifier).signIn();
    context.push(Routes.notifications);
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(authRepositoryProvider);
    final masked = maskEmail(ref.watch(loginEmailProvider));
    final complete = _code.length == _length;

    return AppPage(
      bannerSide: AppSpace.s24,
      header: const BackTitleBar(title: '로그인'),
      body: ScrollBody(
        padding: AppSpace.screenLogin,
        spacing: 0,
        children: [
          Text('메일로 받은 코드\n6자리를 입력하세요', style: AppText.title24),
          const SizedBox(height: AppSpace.s8),
          Text(
            masked.isEmpty ? '메일로 보냈어요' : '$masked 으로 보냈어요',
            style: AppText.body14.muted,
          ),
          const SizedBox(height: AppSpace.s24),
          CodeBoxes(code: _code, length: _length),
          if (_wrong) ...[
            const SizedBox(height: AppSpace.s8),
            Text(
              '코드가 맞지 않거나 시간이 지났어요. 메일을 다시 확인해 주세요.',
              style: AppText.body14.medium.withColor(AppColors.red700),
            ),
          ],
          const SizedBox(height: AppSpace.s14),
          Row(
            spacing: AppSpace.s6,
            children: [
              const AppIcon(
                AppIcons.clock,
                size: AppIconSize.sm,
                color: AppColors.mutedForeground,
              ),
              Expanded(child: Text('1시간 안에 입력', style: AppText.body13.muted)),
              TextAction(
                label: '코드 다시 받기',
                center: false,
                style: AppText.body13.semibold.copyWith(
                  decoration: TextDecoration.underline,
                ),
                onPressed: () async {
                  var message = '코드를 다시 보냈어요.';
                  try {
                    await repo.requestCode(ref.read(loginEmailProvider));
                  } on AuthFailure catch (e) {
                    message = authFailureMessage(e.kind);
                  }
                  if (context.mounted) showAppMessage(context, message);
                },
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s20),
          AppButton(
            label: '확인',
            onPressed: complete && !_busy ? _confirm : null,
          ),
          const Spacer(),
          const SizedBox(height: AppSpace.s20),
          NumberKeypad(onDigit: _add, onDelete: _delete),
        ],
      ),
    );
  }
}
