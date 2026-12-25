import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../data/elder_phone_stores.dart';
import '../domain/elder_phone.dart';

/// `main.dart`가 폰에 저장하는 구현으로 바꾼다.
final elderPhoneStoreProvider = Provider<ElderPhoneStore>(
  (ref) => MemoryElderPhoneStore(),
);

/// 가구의 어르신 전화번호 (없으면 null)
final elderPhoneProvider = FutureProvider.autoDispose.family<String?, String>(
  (ref, householdId) => ref.watch(elderPhoneStoreProvider).read(householdId),
  retry: noRetry,
);

/// 어르신께 전화한다. 저장한 번호가 없으면 먼저 받아서 저장한다.
Future<void> callElder(
  BuildContext context, {
  required String householdId,
  required String alias,
}) async {
  // 번호를 넣는 동안 1분마다 다시 읽기로 버튼이 사라져도 전화는 걸리게 한다
  final root = Navigator.of(context, rootNavigator: true).context;
  final store = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(elderPhoneStoreProvider);
  String? phone;
  try {
    phone = await store.read(householdId);
  } catch (_) {
    // 읽지 못하면 다시 받는다
  }
  if (!root.mounted) return;
  if (phone case final saved?) {
    // 설정에는 보고 있는 가구만 나오므로, 틀린 번호는 어디서 걸든 여기서 바꾼다
    ScaffoldMessenger.of(root)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 15),
          persist: false,
          content: Text(
            '$alias 번호가 틀렸나요?',
            style: AppText.body15.withColor(AppColors.white),
          ),
          action: SnackBarAction(
            label: '번호 바꾸기',
            onPressed: () => showElderPhoneSheet(
              root,
              householdId: householdId,
              alias: alias,
              current: saved,
            ),
          ),
        ),
      );
  }
  phone ??= await showElderPhoneSheet(
    root,
    householdId: householdId,
    alias: alias,
    thenCall: true,
  );
  if (phone != null && root.mounted) await callNumber(root, phone);
}

/// 어르신 전화번호를 넣거나 바꾸는 시트. 저장한 번호를 돌려준다
/// (닫거나 번호를 지우면 null).
Future<String?> showElderPhoneSheet(
  BuildContext context, {
  required String householdId,
  required String alias,
  String? current,
  bool thenCall = false,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  useRootNavigator: true,
  backgroundColor: AppColors.background,
  builder: (_) => _ElderPhoneSheet(
    householdId: householdId,
    alias: alias,
    current: current,
    thenCall: thenCall,
  ),
);

class _ElderPhoneSheet extends ConsumerStatefulWidget {
  const _ElderPhoneSheet({
    required this.householdId,
    required this.alias,
    required this.current,
    required this.thenCall,
  });

  final String householdId;
  final String alias;
  final String? current;
  final bool thenCall;

  @override
  ConsumerState<_ElderPhoneSheet> createState() => _ElderPhoneSheetState();
}

class _ElderPhoneSheetState extends ConsumerState<_ElderPhoneSheet> {
  late final _phone = TextEditingController(
    text: widget.current == null ? '' : formatPhone(widget.current!),
  );
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save(String? phone) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(elderPhoneStoreProvider).write(widget.householdId, phone);
      ref.invalidate(elderPhoneProvider(widget.householdId));
      if (mounted) Navigator.of(context).pop(phone);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '저장하지 못했어요. 다시 눌러 주세요.';
        });
      }
    }
  }

  void _submit() {
    final phone = normalizePhone(_phone.text);
    if (phone == null) {
      setState(() => _error = '전화번호를 확인해 주세요. 예: 010-0000-0000');
      return;
    }
    _save(phone);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s20,
        AppSpace.s20,
        // 자판이나 휴대폰의 아래쪽 버튼 줄에 가리지 않게
        AppSpace.s20 +
            math.max(
              MediaQuery.viewInsetsOf(context).bottom,
              MediaQuery.viewPaddingOf(context).bottom,
            ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.s14,
        children: [
          Text('어르신 전화번호', style: AppText.title22),
          LabeledField(
            label: widget.alias,
            field: AppTextField(
              controller: _phone,
              hint: '010-0000-0000',
              icon: AppIcons.phone,
              keyboardType: TextInputType.phone,
              autofocus: true,
              maxLength: 20,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            help: '이 휴대폰에만 저장하고 서버로 보내지 않아요.',
            helpIcon: AppIcons.shieldCheck,
          ),
          if (_error case final e?)
            Text(e, style: AppText.body14.withColor(AppColors.red700)),
          AppButton(
            label: widget.thenCall ? '저장하고 전화 걸기' : '저장하기',
            onPressed: _busy ? null : _submit,
          ),
          if (widget.current != null)
            TextAction(
              label: '번호 지우기',
              onPressed: _busy ? null : () => _save(null),
            ),
        ],
      ),
    );
  }
}
