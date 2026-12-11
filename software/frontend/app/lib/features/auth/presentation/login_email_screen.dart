import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../domain/auth_repository.dart';
import 'auth_messages.dart';
import 'auth_providers.dart';
import 'widgets/login_preview_card.dart';

/// A1 로그인 · 이메일 (F2)
class LoginEmailScreen extends ConsumerStatefulWidget {
  const LoginEmailScreen({super.key});

  @override
  ConsumerState<LoginEmailScreen> createState() => _LoginEmailScreenState();
}

class _LoginEmailScreenState extends ConsumerState<LoginEmailScreen> {
  final _email = TextEditingController();

  /// 메일 주소 꼴인지만 본다 (실제 확인은 서버가 코드를 보낼 때).
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  /// 코드를 보내는 중에는 버튼을 꺼서 A2가 두 번 쌓이지 않게 한다.
  bool _busy = false;

  Future<void> _requestCode() async {
    final email = _email.text.trim();
    ref.read(loginEmailProvider.notifier).set(email);
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).requestCode(email);
    } on AuthFailure catch (e) {
      if (mounted) showAppMessage(context, authFailureMessage(e.kind));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) context.push(Routes.loginCode);
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      bannerSide: AppSpace.s24,
      body: ScrollBody(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s24,
          AppSpace.s36,
          AppSpace.s24,
          AppSpace.s16,
        ),
        spacing: 0,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              // 개발용: 로고를 길게 누르면 화면 목록
              onLongPress: kDebugMode ? () => context.push(Routes.dev) : null,
              child: Container(
                width: AppSize.logo,
                height: AppSize.logo,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppSpace.s14),
                ),
                alignment: Alignment.center,
                child: const AppIcon(
                  AppIcons.bell,
                  size: AppIconSize.hero,
                  color: AppColors.primaryForeground,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s20),
          Text('안부등', style: AppText.title30),
          const SizedBox(height: AppSpace.s6),
          Text(
            '혼자 계신 부모님의 하루를 조용히 지켜보고, 이상할 때만 알려 드려요.',
            style: AppText.body15.muted.paragraph,
          ),
          const SizedBox(height: AppSpace.s20),
          const LoginPreviewCard(preview: loginPreviewExample),
          const SizedBox(height: AppSpace.s28),
          LabeledField(
            label: '이메일',
            field: AppTextField(
              controller: _email,
              hint: 'name@example.com',
              icon: AppIcons.mail,
              keyboardType: TextInputType.emailAddress,
            ),
            help: '비밀번호 없이, 메일로 받은 6자리 코드로 로그인해요.',
          ),
          const Spacer(),
          const SizedBox(height: AppSpace.s24),
          // 메일 주소 꼴이 아니면 A2 코드 칸과 같이 버튼을 꺼 둔다.
          ValueListenableBuilder(
            valueListenable: _email,
            builder: (_, value, _) => AppButton(
              label: '코드 받기',
              onPressed: _emailPattern.hasMatch(value.text.trim()) && !_busy
                  ? _requestCode
                  : null,
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          Text(
            '처음이면 같은 방법으로 가입돼요.',
            style: AppText.body13.muted,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
