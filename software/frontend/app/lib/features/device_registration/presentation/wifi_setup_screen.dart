import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/system_settings.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import 'registration_providers.dart';
import 'widgets/registration_header.dart';
import 'widgets/setup_step_row.dart';

/// A6 기기 등록 3/4 · 와이파이 (F10)
/// 순서와 글은 기기의 실제 동작에 맞춘다 (`hardware/README.md` "Wi-Fi 설정").
class WifiSetupScreen extends ConsumerWidget {
  const WifiSetupScreen({super.key, this.fromSettings = false});

  /// 설정 > 기기 와이파이 다시 설정에서 연 경우.
  /// 등록 단계 표시 없이 와이파이만 바꾸고 설정으로 돌아간다.
  final bool fromSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void next() =>
        fromSettings ? context.pop() : context.push(Routes.registerVoice);

    // 기기 와이파이에 붙으면 인터넷이 끊긴다. 읽지 못해도 안내는 그대로 보인다.
    final id = ref.watch(registeredHouseholdProvider).value?.deviceId;

    return AppPage(
      bannerSide: AppSpace.s20,
      header: fromSettings
          ? const BackTitleBar(title: '와이파이 다시 설정')
          : const RegistrationHeader(step: 3),
      body: ScrollBody(
        padding: AppSpace.screenFlow,
        spacing: AppSpace.s12,
        children: [
          Text('기기를 집 와이파이에 연결해요', style: AppText.title22),
          DividedCard(
            children: [
              SetupStepRow(
                number: 1,
                title: fromSettings ? '기기 전원을 뺐다 다시 꽂아요' : '기기를 콘센트에 꽂아요',
                detail: fromSettings
                    ? '전에 쓰던 와이파이에 연결되지 않으면 1분쯤 뒤 보라색 불이 켜져요. 보라색이 아니면 이미 연결된 거예요'
                    : '1분쯤 안에 보라색 불이 켜져요. 켜지지 않으면 이미 연결된 거예요. "연결을 마쳤어요"를 눌러 주세요',
              ),
              SetupStepRow(
                number: 2,
                title:
                    '${id == null ? 'AnbuLight로 시작하는' : 'AnbuLight-$id'} 와이파이에 연결',
                detail: '휴대폰 와이파이 목록에서 골라요. 비밀번호는 없어요',
              ),
              const SetupStepRow(
                number: 3,
                title: '집 와이파이를 고르고 비밀번호 입력',
                detail: '설정 화면이 저절로 열려요. 안 열리면 인터넷 주소창에 192.168.4.1을 넣어요',
              ),
              const SetupStepRow(
                number: 4,
                title: '보라색 불이 꺼지면 끝',
                detail: '낮에는 초록색으로 바뀌고, 밤에는 불이 꺼져요',
              ),
            ],
          ),
          const HelpLine(
            text: '기기는 2.4GHz 와이파이만 연결돼요. 이름에 5G가 붙은 것은 고르지 마세요',
            icon: AppIcons.info,
          ),
          const Spacer(),
          AppButton(
            label: '와이파이 설정 열기',
            icon: AppIcons.wifi,
            onPressed: () => openWifiSettings(context),
          ),
          AppButton(
            label: '연결을 마쳤어요',
            variant: AppButtonVariant.outline,
            onPressed: next,
          ),
        ],
      ),
    );
  }
}
