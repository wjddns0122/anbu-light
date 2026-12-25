import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/platform/system_settings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../domain/registration_models.dart';
import 'qr_viewfinder.dart';

/// 실제 카메라로 QR을 읽는 칸. 누르면 플래시를 켜고 끈다.
class CameraQrScanner extends StatefulWidget {
  const CameraQrScanner({super.key, required this.onCode});

  final ValueChanged<String> onCode;

  @override
  State<CameraQrScanner> createState() => _CameraQrScannerState();
}

class _CameraQrScannerState extends State<CameraQrScanner>
    with WidgetsBindingObserver {
  late MobileScannerController? _camera = _open();

  /// 카메라를 열지 못했는지
  bool _failed = false;

  MobileScannerController _open() =>
      MobileScannerController(formats: const [BarcodeFormat.qrCode])
        ..addListener(_watch);

  /// 카메라는 화면을 그리는 도중에도 상태를 바꾸므로, 오류 여부가 바뀔 때만 다시 그린다.
  void _watch() {
    final failed = _camera?.value.error != null;
    if (mounted && failed != _failed) setState(() => _failed = failed);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  /// 다른 앱으로 가면 카메라를 놓고, 돌아오면 다시 연다 (설정에서 권한을 켜고 온 경우 포함).
  /// 권한을 묻는 창은 paused가 되지 않으므로 다시 묻기를 되풀이하지 않는다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _camera != null) {
      final old = _camera;
      setState(() {
        _camera = null;
        _failed = false;
      });
      unawaited(old?.dispose());
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      setState(() => _camera = _open());
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _camera?.toggleTorch();
    } on MobileScannerException {
      // 카메라가 아직 열리지 않았거나 플래시가 없는 폰
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    if (camera == null) return const QrViewfinder(camera: SizedBox.expand());
    return QrViewfinder(
      guide: !_failed,
      camera: Semantics(
        button: _failed ? null : true,
        label: _failed ? null : '플래시 켜고 끄기',
        child: GestureDetector(
          onTap: _failed ? null : _toggleTorch,
          child: MobileScanner(
            key: ObjectKey(camera),
            controller: camera,
            onDetect: (capture) {
              final code = DeviceClaim.pickQr(
                capture.barcodes.map((b) => b.rawValue).nonNulls,
              );
              if (code != null) widget.onCode(code);
            },
            errorBuilder: (_, e) => _CameraError(
              denied: e.errorCode == MobileScannerErrorCode.permissionDenied,
            ),
          ),
        ),
      ),
    );
  }
}

class _CameraError extends StatelessWidget {
  const _CameraError({required this.denied});

  final bool denied;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.zinc900,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.s24),
          child: Column(
            spacing: AppSpace.s12,
            children: [
              Text(
                denied
                    ? '카메라 권한이 꺼져 있어요.\n켜거나 아래에서 번호를 직접 넣어 주세요.'
                    : '카메라를 열지 못했어요.\n아래에서 번호를 직접 넣어 주세요.',
                style: AppText.body15.withColor(AppColors.white),
                textAlign: TextAlign.center,
              ),
              if (denied)
                AppButton(
                  label: '설정 열기',
                  size: AppButtonSize.sm,
                  variant: AppButtonVariant.outline,
                  expand: false,
                  onPressed: () => openAppSettings(context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
