import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import 'registration_providers.dart';
import 'widgets/registration_header.dart';
import 'widgets/wifi_widgets.dart';

/// A6 기기 등록 3/4 · 와이파이 (F10)
class WifiSetupScreen extends ConsumerWidget {
  const WifiSetupScreen({super.key, this.fromSettings = false});

  /// 설정 > 기기 와이파이 다시 설정에서 연 경우.
  /// 등록 단계 표시 없이 와이파이만 바꾸고 설정으로 돌아간다.
  final bool fromSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void next() =>
        fromSettings ? context.pop() : context.push(Routes.registerVoice);

    return AppPage(
      bannerSide: AppSpace.s20,
      header: fromSettings
          ? const BackTitleBar(title: '와이파이 다시 설정')
          : const RegistrationHeader(step: 3),
      body: AsyncBody(
        value: ref.watch(registrationInfoProvider),
        builder: (info) => ScrollBody(
          padding: AppSpace.screenFlow,
          spacing: AppSpace.s12,
          children: [
            Text('기기를 집 와이파이에 연결해요', style: AppText.title22),
            DividedCard(
              children: [
                for (var i = 0; i < info.setupSteps.length; i++)
                  SetupStepRow(number: i + 1, step: info.setupSteps[i]),
              ],
            ),
            DividedCard(
              header: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s14,
                  vertical: AppSpace.s10,
                ),
                child: Text('주변 와이파이', style: AppText.caption12.medium.muted),
              ),
              children: [
                for (final n in info.networks)
                  WifiRow(network: n, onConnect: next),
              ],
            ),
            const HelpLine(text: '기기는 2.4GHz 와이파이만 연결돼요', icon: AppIcons.info),
            const Spacer(),
            AppButton(
              label: '와이파이 설정 열기',
              icon: AppIcons.wifi,
              onPressed: next,
            ),
            TextAction(
              label: '연결이 안 되나요?',
              style: AppText.body13.semibold.muted.copyWith(
                decoration: TextDecoration.underline,
              ),
              onPressed: () => notReady(context),
            ),
          ],
        ),
      ),
    );
  }
}
