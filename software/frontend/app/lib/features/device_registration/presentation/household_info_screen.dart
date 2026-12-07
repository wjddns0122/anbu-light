import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../domain/registration_models.dart';
import 'registration_providers.dart';
import 'widgets/registration_header.dart';

/// A5 기기 등록 2/4 · 가구 정보 (F10)
class HouseholdInfoScreen extends ConsumerWidget {
  const HouseholdInfoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      bannerSide: AppSpace.s20,
      header: const RegistrationHeader(step: 2),
      body: AsyncBody(
        value: ref.watch(registrationInfoProvider),
        builder: (info) => _HouseholdInfoForm(info: info),
      ),
    );
  }
}

class _HouseholdInfoForm extends StatefulWidget {
  const _HouseholdInfoForm({required this.info});

  final RegistrationInfo info;

  @override
  State<_HouseholdInfoForm> createState() => _HouseholdInfoFormState();
}

class _HouseholdInfoFormState extends State<_HouseholdInfoForm> {
  late final _alias = TextEditingController(text: widget.info.defaultAlias);
  late final _name = TextEditingController(text: widget.info.guardianName);
  int _relation = 0;

  @override
  void dispose() {
    _alias.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    return ScrollBody(
      padding: AppSpace.screenFlow,
      spacing: AppSpace.s16,
      children: [
        _FoundDeviceCard(device: info.device),
        LabeledField(
          label: '가구 별칭',
          field: AppTextField(controller: _alias),
          help: '실명·주소 대신 "동 이름 + 글자" 같은 별칭만 써 주세요',
          helpIcon: AppIcons.shieldCheck,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpace.s8,
          children: [
            Text('어르신과의 관계', style: AppText.body14.semibold),
            Wrap(
              spacing: AppSpace.s6,
              runSpacing: AppSpace.s6,
              children: [
                for (var i = 0; i < info.relations.length; i++)
                  ChoicePill(
                    label: info.relations[i],
                    selected: i == _relation,
                    onTap: () => setState(() => _relation = i),
                  ),
              ],
            ),
          ],
        ),
        LabeledField(
          label: '앱에 보일 내 이름',
          field: AppTextField(controller: _name),
        ),
        AppCard(
          padding: const EdgeInsets.all(AppSpace.s14),
          onTap: () => notReady(context),
          child: Row(
            spacing: AppSpace.s12,
            children: [
              const AppIcon(
                AppIcons.users,
                size: AppIconSize.lg,
                color: AppColors.mutedForeground,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpace.s2,
                  children: [
                    Text('함께 받을 가족 초대', style: AppText.body15.semibold),
                    Text('나중에 설정에서도 할 수 있어요', style: AppText.caption12.muted),
                  ],
                ),
              ),
              const AppIcon(
                AppIcons.chevronRight,
                size: AppIconSize.lg,
                color: AppColors.mutedForeground,
              ),
            ],
          ),
        ),
        const Spacer(),
        AppButton(
          label: '다음',
          onPressed: () => context.push(Routes.registerWifi),
        ),
      ],
    );
  }
}

class _FoundDeviceCard extends StatelessWidget {
  const _FoundDeviceCard({required this.device});

  final FoundDevice device;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.green50,
      borderColor: AppColors.green200,
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Row(
        spacing: AppSpace.s12,
        children: [
          const IconCircle(
            size: AppSize.circle32,
            color: AppColors.green100,
            child: AppIcon(
              AppIcons.check,
              size: AppIconSize.md,
              color: AppColors.green700,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s2,
              children: [
                Text(
                  '${device.deviceId} 기기를 찾았어요',
                  style: AppText.body15.semibold,
                ),
                Text(device.detail, style: AppText.caption12.muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
