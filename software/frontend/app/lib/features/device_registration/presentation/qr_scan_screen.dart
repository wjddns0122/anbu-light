import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../domain/registration_models.dart';
import 'registration_providers.dart';
import 'widgets/qr_viewfinder.dart';
import 'widgets/registration_header.dart';

/// A4 기기 등록 1/4 · QR (F10)
class QrScanScreen extends ConsumerStatefulWidget {
  const QrScanScreen({super.key});

  @override
  ConsumerState<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends ConsumerState<QrScanScreen> {
  /// 다음 화면이 위에 있는 동안 카메라를 끈다 (계속 읽어 화면이 겹쳐 열리지 않게)
  bool _left = false;

  /// 안부등 것이 아니라고 이미 알린 QR. 비추는 동안 안내를 되풀이하지 않는다.
  String? _rejected;

  /// 다음 화면이나 푸시로 연 알림이 위에 있으면 카메라를 끈다
  bool get _covered => _left || !(ModalRoute.of(context)?.isCurrent ?? true);

  void _onCode(String raw) {
    if (_covered) return;
    final claim = DeviceClaim.fromQr(raw);
    if (claim == null) {
      if (raw != _rejected) {
        _rejected = raw;
        showAppMessage(context, '안부등 QR 코드가 아니에요. 기기 바닥의 QR을 비춰 주세요.');
      }
      return;
    }
    _next(claim);
  }

  Future<void> _next(DeviceClaim? claim) async {
    if (_left) return;
    setState(() => _left = true);
    ref.read(scannedDeviceProvider.notifier).set(claim);
    await context.push(Routes.registerInfo);
    if (mounted) {
      setState(() {
        _left = false;
        _rejected = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      bannerSide: AppSpace.s20,
      header: const RegistrationHeader(step: 1),
      body: ScrollBody(
        padding: AppSpace.screenFlow,
        spacing: AppSpace.s14,
        children: [
          Text('기기 바닥의 QR 코드를\n비춰 주세요', style: AppText.title24),
          if (_covered)
            const QrViewfinder()
          else
            ref.watch(qrScannerProvider)(_onCode),
          HelpLine(
            text: 'QR 옆에 기기 번호(anbu-005 등)와 등록 코드가 있어요',
            icon: AppIcons.info,
            iconSize: AppIconSize.md,
            style: AppText.body13.muted,
          ),
          const Spacer(),
          AppButton(
            label: '번호 직접 입력',
            icon: AppIcons.squarePen,
            variant: AppButtonVariant.outline,
            size: AppButtonSize.md,
            onPressed: () => _next(null),
          ),
          TextAction(
            label: '나중에 등록할게요',
            onPressed: () => context.go(Routes.home),
          ),
        ],
      ),
    );
  }
}
