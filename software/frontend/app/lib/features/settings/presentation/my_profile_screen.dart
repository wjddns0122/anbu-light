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
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../../calls/domain/elder_phone.dart';
import '../domain/settings_models.dart';
import 'settings_providers.dart';

/// 내 정보: 이름과 연락처 (Figma 없음, I3 6절)
class MyProfileScreen extends ConsumerWidget {
  const MyProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage(
    header: const BackTitleBar(title: '내 정보'),
    body: AsyncBody(
      value: ref.watch(myProfileProvider),
      builder: (p) => _ProfileForm(profile: p),
    ),
  );
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({required this.profile});

  final MyProfile profile;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _phone = TextEditingController(
    text: switch (widget.profile.phone) {
      final p? => formatPhone(p),
      null => '',
    },
  );
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final typed = _phone.text.trim();
    final phone = typed.isEmpty ? null : normalizePhone(typed);
    if (typed.isNotEmpty && phone == null) {
      setState(() => _error = '전화번호를 확인해 주세요. 예: 010-0000-0000');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(profileActionsProvider)
          .save(widget.profile, name: _name.text.trim(), phone: phone);
      if (!mounted) return;
      showAppMessage(context, '저장했어요.');
      context.go(Routes.settings);
    } catch (e) {
      if (mounted) setState(() => _error = profileErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      spacing: AppSpace.s16,
      children: [
        LabeledField(
          label: '이름',
          field: AppTextField(
            controller: _name,
            hint: '예: 큰딸',
            icon: AppIcons.userRound,
            maxLength: 30,
          ),
          help: '실명 대신 별칭을 써 주세요. 함께 받는 가족과 기관에 보여요.',
        ),
        LabeledField(
          label: '내 연락처',
          field: AppTextField(
            controller: _phone,
            hint: '010-0000-0000',
            icon: AppIcons.phone,
            keyboardType: TextInputType.phone,
            maxLength: 20,
          ),
          help: '연결된 기관 담당자가 급할 때 전화해요. 다른 가족에게는 보이지 않아요. 비워 두면 지워져요.',
        ),
        if (_error case final e?)
          Text(e, style: AppText.body14.withColor(AppColors.red700)),
        const Spacer(),
        AppButton(label: '저장하기', onPressed: _busy ? null : _save),
      ],
    );
  }
}
