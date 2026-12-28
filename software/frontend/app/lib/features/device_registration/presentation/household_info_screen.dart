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
/// QR로 왔으면 읽은 기기 번호를 보이고, 직접 입력이면 기기 번호와 등록 코드를 받는다.
class HouseholdInfoScreen extends ConsumerStatefulWidget {
  const HouseholdInfoScreen({super.key});

  @override
  ConsumerState<HouseholdInfoScreen> createState() =>
      _HouseholdInfoScreenState();
}

class _HouseholdInfoScreenState extends ConsumerState<HouseholdInfoScreen> {
  /// 별칭과 이름의 최대 글자 수 (I3 6절)
  static const _maxName = 30;

  late final DeviceClaim? _scanned = ref.read(scannedDeviceProvider);
  final _deviceId = TextEditingController();
  final _code = TextEditingController();
  final _alias = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;

  /// 등록을 마쳤는지, 그리고 위에 다른 화면(누른 알림)이 없는지
  bool _registered = false;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = ModalRoute.of(context)?.isCurrent ?? true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  void dispose() {
    _deviceId.dispose();
    _code.dispose();
    _alias.dispose();
    _name.dispose();
    super.dispose();
  }

  DeviceClaim? get _claim =>
      _scanned ?? DeviceClaim.fromInput(_deviceId.text, _code.text);

  Future<void> _submit(DeviceClaim claim) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(registrationActionsProvider)
          .register(claim, alias: _alias.text.trim(), name: _name.text.trim());
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showAppMessage(context, registrationErrorText(e));
      }
      return;
    }
    _registered = true;
    _next();
  }

  /// 등록을 마쳤으면 다음으로 간다. 알림이 위에 있으면 그것을 닫고 돌아왔을 때 간다.
  void _next() {
    if (!mounted || !_registered || !_visible) return;
    _registered = false;
    // 등록 코드는 한 번만 쓰므로 뒤로 가도 이 화면으로 돌아오지 않게 한다.
    context.go(Routes.registerWifi);
  }

  void _changed(String _) => setState(() {});

  @override
  Widget build(BuildContext context) {
    final claim = _claim;
    final ready = !_busy && claim != null && _alias.text.trim().isNotEmpty;
    return AppPage(
      bannerSide: AppSpace.s20,
      header: const RegistrationHeader(step: 2),
      body: ScrollBody(
        padding: AppSpace.screenFlow,
        spacing: AppSpace.s16,
        children: [
          if (_scanned case final c?)
            _ScannedDeviceCard(deviceId: c.deviceId)
          else ...[
            LabeledField(
              label: '기기 번호',
              field: AppTextField(
                controller: _deviceId,
                hint: 'anbu-005',
                exact: true,
                onChanged: _changed,
              ),
            ),
            LabeledField(
              label: '등록 코드',
              // 한 번만 쓰는 코드다. 키보드가 배우거나 고치지 않게 한다.
              field: AppTextField(
                controller: _code,
                hint: 'ABCD-EFGH-JKLM-NPQR',
                keyboardType: TextInputType.visiblePassword,
                exact: true,
                onChanged: _changed,
              ),
              help: '기기 바닥 QR 옆에 있는 글자 16개예요. 소문자로 써도 돼요',
              helpIcon: AppIcons.info,
            ),
          ],
          LabeledField(
            label: '가구 별칭',
            field: AppTextField(
              controller: _alias,
              hint: '하계동 E',
              maxLength: _maxName,
              onChanged: _changed,
            ),
            help: '실명·주소 대신 "동 이름 + 글자" 같은 별칭만 써 주세요',
            helpIcon: AppIcons.shieldCheck,
          ),
          LabeledField(
            label: '앱에 보일 내 이름 (선택)',
            field: AppTextField(
              controller: _name,
              hint: '보호자1',
              maxLength: _maxName,
            ),
            help: '실명 대신 별칭을 써 주세요. 비워 두면 바꾸지 않아요',
            helpIcon: AppIcons.shieldCheck,
          ),
          const Spacer(),
          AppButton(
            label: _busy ? '등록하고 있어요' : '기기 등록하기',
            onPressed: ready ? () => _submit(claim) : null,
          ),
        ],
      ),
    );
  }
}

/// 등록 전에는 서버가 기기 정보를 주지 않으므로 QR에서 읽은 번호만 보인다 (I3 6절).
class _ScannedDeviceCard extends StatelessWidget {
  const _ScannedDeviceCard({required this.deviceId});

  final String deviceId;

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
            child: Text('$deviceId QR을 읽었어요', style: AppText.body15.semibold),
          ),
        ],
      ),
    );
  }
}
