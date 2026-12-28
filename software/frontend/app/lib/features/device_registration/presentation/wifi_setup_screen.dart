import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/system_settings.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import '../domain/device_wifi_client.dart';
import 'registration_providers.dart';
import 'widgets/registration_header.dart';
import 'widgets/setup_step_row.dart';

/// 보내지 못했거나 기기가 붙지 못한 까닭. [password]면 비밀번호 칸을 빨갛게 한다.
typedef _Problem = ({String title, String? detail, bool password});

enum _Step {
  intro,
  manual,
  joining,
  joinFailed,
  wrongDevice,
  pick,
  password,
  trying,
  done,
  unknown,
}

/// A6 기기 등록 3/4 · 와이파이 (F10)
/// 앱이 기기의 설정용 와이파이에 붙어 집 와이파이를 보낸다.
/// 붙지 못하는 폰은 휴대폰 설정으로 직접 연결한다 (`hardware/README.md` "Wi-Fi 설정").
/// 와이파이 이름과 비밀번호는 로그에 남기지 않는다.
class WifiSetupScreen extends ConsumerStatefulWidget {
  const WifiSetupScreen({super.key, this.fromSettings = false});

  /// 설정 > 기기 와이파이 다시 설정에서 연 경우.
  /// 등록 단계 표시 없이 와이파이만 바꾸고 설정으로 돌아간다.
  final bool fromSettings;

  @override
  ConsumerState<WifiSetupScreen> createState() => _WifiSetupScreenState();
}

class _WifiSetupScreenState extends ConsumerState<WifiSetupScreen> {
  /// 기기가 목록을 다 찾을 때까지 다시 묻는 간격
  static const _scanEvery = Duration(milliseconds: 1500);
  static const _scanTries = 15;

  /// 결과를 묻는 횟수 (1초마다). 기기는 20초쯤 시도한다.
  static const _statusTries = 30;

  /// 기기가 집 와이파이의 채널로 옮기면 잠깐 끊길 수 있어, 이만큼 이어서 실패해야 끊긴 것으로 본다.
  static const _maxStatusErrors = 5;

  late final DeviceWifiClient _client;
  final _ssid = TextEditingController();
  final _password = TextEditingController();

  _Step _step = _Step.intro;
  bool? _supported;
  String? _deviceId;

  /// 하던 요청을 버릴 때마다 올린다.
  int _run = 0;

  List<DeviceNetwork> _networks = const [];
  bool _scanning = false;
  bool _scanFailed = false;

  /// 목록에서 고른 망. null이면 이름을 직접 넣는다.
  DeviceNetwork? _picked;
  bool _showPassword = false;
  _Problem? _error;

  @override
  void initState() {
    super.initState();
    _client = ref.read(deviceWifiClientProvider);
    _client.supported().then((value) {
      if (mounted) setState(() => _supported = value);
    });
  }

  @override
  void dispose() {
    _run++;
    _client.leave();
    _ssid.dispose();
    _password.dispose();
    super.dispose();
  }

  bool _stale(int run) => !mounted || run != _run;

  void _go(_Step step) => setState(() => _step = step);

  /// 기기 와이파이에서 떨어지고 [step]을 보인다.
  void _leaveTo(_Step step) {
    _run++;
    _client.leave();
    _go(step);
  }

  void _next() {
    // 다음 화면에서 돌아왔을 때 끊긴 연결의 화면이 남지 않게 한다.
    if (_step != _Step.done && _step != _Step.manual) {
      _leaveTo(_Step.intro);
    } else {
      _run++;
      _client.leave();
    }
    widget.fromSettings ? context.pop() : context.push(Routes.registerVoice);
  }

  Future<void> _connect(String deviceId) async {
    final run = ++_run;
    setState(() {
      _deviceId = deviceId;
      _step = _Step.joining;
      _error = null;
    });
    final joined = await _client.join('AnbuLight-$deviceId');
    if (_stale(run)) return;
    if (!joined) return _leaveTo(_Step.joinFailed);
    final DeviceInfo info;
    try {
      info = await _client.info();
    } on DeviceWifiException {
      if (!_stale(run)) _leaveTo(_Step.joinFailed);
      return;
    }
    if (_stale(run)) return;
    if (info.deviceId != deviceId) return _leaveTo(_Step.wrongDevice);
    setState(() {
      _step = _Step.pick;
      _networks = const [];
    });
    await _scan();
  }

  Future<void> _scan({bool rescan = false}) async {
    final run = _run;
    setState(() {
      _scanning = true;
      _scanFailed = false;
    });
    var ask = rescan;
    var errors = 0;
    for (var i = 0; i < _scanTries; i++) {
      try {
        final scan = await _client.networks(rescan: ask);
        if (_stale(run)) return;
        ask = false;
        errors = 0;
        if (!scan.scanning || scan.networks.isNotEmpty) {
          setState(() => _networks = scan.networks);
        }
        if (!scan.scanning) break;
      } on DeviceWifiException catch (e) {
        if (_stale(run)) return;
        if (++errors >= 3) {
          // 기기 와이파이에서 떨어졌으면 새로 고쳐도 받지 못한다.
          if (e.code == 'not_joined') return _leaveTo(_Step.joinFailed);
          setState(() => _scanFailed = true);
          break;
        }
      }
      await Future<void>.delayed(_scanEvery);
      if (_stale(run)) return;
    }
    setState(() => _scanning = false);
  }

  void _pick(DeviceNetwork? network) {
    setState(() {
      _picked = network;
      _step = _Step.password;
      _error = null;
      _showPassword = false;
      _ssid.clear();
      _password.clear();
    });
  }

  Future<void> _send() async {
    final ssid = _picked?.ssid ?? _ssid.text;
    final password = (_picked?.open ?? false) ? '' : _password.text;
    final run = ++_run;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = _Step.trying;
      _scanning = false;
      _error = null;
    });
    try {
      await _client.send(ssid, password);
    } on DeviceWifiException catch (e) {
      if (_stale(run)) return;
      return switch (e.code) {
        'invalid_ssid' => _retry((
          title: '와이파이 이름을 확인해 주세요',
          detail: null,
          password: false,
        )),
        'invalid_password' => _retry((
          title: '비밀번호는 8~63자여야 해요',
          detail: null,
          password: true,
        )),
        'busy' => _retry((
          title: '기기가 아직 연결해 보고 있어요',
          detail: '잠시 뒤 다시 보내 주세요.',
          password: false,
        )),
        'not_joined' => _leaveTo(_Step.joinFailed),
        _ => _leaveTo(_Step.unknown),
      };
    }
    var errors = 0;
    for (var i = 0; i < _statusTries && errors < _maxStatusErrors; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (_stale(run)) return;
      try {
        final status = await _client.status();
        if (_stale(run)) return;
        errors = 0;
        if (status.state == DeviceWifiState.ok) return _leaveTo(_Step.done);
        if (status.state == DeviceWifiState.fail) {
          return _retry(_failText(status.reason));
        }
      } on DeviceWifiException {
        if (_stale(run)) return;
        errors++;
      }
    }
    _leaveTo(_Step.unknown);
  }

  /// 넣은 이름을 둔 채 비밀번호만 비우고 다시 받는다.
  void _retry(_Problem problem) {
    setState(() {
      _step = _Step.password;
      _error = problem;
      _password.clear();
    });
  }

  static _Problem _failText(int reason) => switch (reason) {
    15 || 202 => (
      title: '비밀번호가 맞지 않아요',
      detail: '다시 넣어 주세요. 와이파이 이름은 그대로 둘게요.',
      password: true,
    ),
    201 => (
      title: '와이파이를 찾지 못했어요',
      detail: '기기를 공유기 가까이 옮겨 주세요.',
      password: false,
    ),
    _ => (title: '연결하지 못했어요', detail: '잠시 뒤 다시 해 주세요.', password: false),
  };

  @override
  Widget build(BuildContext context) {
    // 기기 와이파이에 붙으면 인터넷이 끊길 수 있어 붙기 전에 읽어 둔다.
    final household = ref.watch(registeredHouseholdProvider);
    final id = _deviceId ?? household.value?.deviceId;
    final manual =
        _step == _Step.intro &&
        (_supported == false || (id == null && !household.isLoading));
    final step = manual ? _Step.manual : _step;
    // 와이파이 고르기(A6)·비밀번호(A6-2)는 Figma의 간격을 따로 둔다
    final figma = step == _Step.pick || step == _Step.password;

    return AppPage(
      bannerSide: AppSpace.s20,
      header: widget.fromSettings
          ? const BackTitleBar(title: '와이파이 다시 설정')
          : const RegistrationHeader(step: 3),
      body: ScrollBody(
        // 단계가 바뀌면 맨 위부터 보인다.
        key: ValueKey(_step),
        padding: AppSpace.screenFlow,
        spacing: figma ? 0 : AppSpace.s12,
        children: [
          Text(switch (step) {
            _Step.password when _picked == null => '와이파이 이름과 비밀번호를 넣어 주세요',
            _Step.password when _picked!.open => '이 와이파이에 연결할까요?',
            _Step.password => '비밀번호를 넣어 주세요',
            _ => '기기를 집 와이파이에 연결해요',
          }, style: AppText.title22),
          ...switch (step) {
            _Step.intro => _intro(id),
            _Step.manual => _manual(id),
            _Step.joining => _waiting(
              '기기와 연결하는 중이에요',
              '휴대폰에 확인 창이 뜨면 "연결"을 눌러 주세요',
            ),
            _Step.joinFailed => _joinFailed(
              id!,
              '기기와 연결하지 못했어요',
              '기기에 보라색 불이 켜져 있어야 해요. ${_powerHint()}',
            ),
            _Step.wrongDevice => _joinFailed(
              id!,
              '등록한 기기가 아니에요',
              '$id 기기를 켜고 다시 해 주세요. 다른 안부등은 전원을 빼 두세요',
            ),
            _Step.pick => _pickNetwork(),
            _Step.password => _enterPassword(),
            _Step.trying => _waiting('집 와이파이에 연결하는 중이에요', '20초쯤 걸려요'),
            _Step.done => _done(),
            _Step.unknown => _unknown(id!),
          },
        ],
      ),
    );
  }

  String _powerHint() =>
      widget.fromSettings ? '전원을 뺐다 다시 꽂고 1분쯤 기다려 주세요' : '콘센트에 꽂고 1분쯤 기다려 주세요';

  static const _band = HelpLine(
    text: '기기는 2.4GHz 와이파이만 연결돼요. 이름에 5G가 붙은 것은 고르지 마세요',
    icon: AppIcons.info,
  );

  Widget _finished({AppButtonVariant variant = AppButtonVariant.outline}) =>
      AppButton(label: '연결을 마쳤어요', variant: variant, onPressed: _next);

  List<Widget> _intro(String? id) {
    final ready = _supported == true && id != null;
    return [
      DividedCard(
        children: [
          SetupStepRow(
            number: 1,
            title: widget.fromSettings ? '기기 전원을 뺐다 다시 꽂아요' : '기기를 콘센트에 꽂아요',
            detail: widget.fromSettings
                ? '전에 쓰던 와이파이에 연결되지 않으면 1분쯤 뒤 보라색 불이 켜져요. 보라색이 아니면 이미 연결된 거예요'
                : '1분쯤 안에 보라색 불이 켜져요. 켜지지 않으면 이미 연결된 거예요. "연결을 마쳤어요"를 눌러 주세요',
          ),
          SetupStepRow(
            number: 2,
            title: '아래 "기기와 연결하기"를 눌러요',
            detail: id == null
                ? '기기 정보를 확인하고 있어요'
                : '휴대폰에 AnbuLight-$id 확인 창이 뜨면 "연결"을 눌러요',
          ),
        ],
      ),
      _band,
      const Spacer(),
      AppButton(
        label: '기기와 연결하기',
        icon: AppIcons.wifi,
        onPressed: ready ? () => _connect(id) : null,
      ),
      _finished(),
    ];
  }

  List<Widget> _manual(String? id) => [
    DividedCard(
      children: [
        SetupStepRow(
          number: 1,
          title: widget.fromSettings ? '기기 전원을 뺐다 다시 꽂아요' : '기기를 콘센트에 꽂아요',
          detail: widget.fromSettings
              ? '전에 쓰던 와이파이에 연결되지 않으면 1분쯤 뒤 보라색 불이 켜져요. 보라색이 아니면 이미 연결된 거예요'
              : '1분쯤 안에 보라색 불이 켜져요. 켜지지 않으면 이미 연결된 거예요. "연결을 마쳤어요"를 눌러 주세요',
        ),
        SetupStepRow(
          number: 2,
          title: '${id == null ? 'AnbuLight로 시작하는' : 'AnbuLight-$id'} 와이파이에 연결',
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
    _band,
    const Spacer(),
    AppButton(
      label: '와이파이 설정 열기',
      icon: AppIcons.wifi,
      onPressed: () => openWifiSettings(context),
    ),
    _finished(),
  ];

  List<Widget> _waiting(String title, String detail) => [
    const SizedBox(height: AppSpace.s24),
    const Center(child: CircularProgressIndicator()),
    Text(title, style: AppText.body16.semibold, textAlign: TextAlign.center),
    Text(detail, style: AppText.body14.muted, textAlign: TextAlign.center),
  ];

  List<Widget> _message(String title, String detail) => [
    Text(title, style: AppText.body16.semibold),
    Text(detail, style: AppText.body14.muted.paragraph),
  ];

  List<Widget> _joinFailed(String id, String title, String detail) => [
    ..._message(title, detail),
    const Spacer(),
    AppButton(label: '다시 시도', onPressed: () => _connect(id)),
    AppButton(
      label: '직접 연결하기',
      variant: AppButtonVariant.outline,
      onPressed: () => _leaveTo(_Step.manual),
    ),
  ];

  List<Widget> _pickNetwork() => [
    const SizedBox(height: AppSpace.s14),
    _JoinedCard(deviceId: _deviceId ?? ''),
    const SizedBox(height: AppSpace.s20),
    Text('집 와이파이를 골라 주세요', style: AppText.body15.semibold),
    const SizedBox(height: AppSpace.s8),
    if (_networks.isNotEmpty) ...[
      DividedCard(
        children: [
          for (final n in _networks)
            _NetworkRow(network: n, onTap: () => _pick(n)),
        ],
      ),
      const SizedBox(height: AppSpace.s10),
    ],
    if (_scanning)
      const HelpLine(text: '와이파이를 찾고 있어요', icon: AppIcons.hourglass)
    else if (_scanFailed)
      const HelpLine(
        text: '목록을 받지 못했어요. 새로 고침을 눌러 주세요',
        icon: AppIcons.triangleAlert,
      )
    else if (_networks.isEmpty)
      const HelpLine(text: '찾은 와이파이가 없어요', icon: AppIcons.wifiOff),
    if (_scanning || _scanFailed || _networks.isEmpty)
      const SizedBox(height: AppSpace.s10),
    const HelpLine(
      text: '기기는 2.4GHz 와이파이만 연결돼요. 기기가 찾은 것만 보여요',
      icon: AppIcons.info,
    ),
    const Spacer(),
    const SizedBox(height: AppSpace.s24),
    AppButton(
      label: '목록 새로 고침',
      icon: AppIcons.refreshCw,
      variant: AppButtonVariant.outline,
      size: AppButtonSize.md,
      onPressed: _scanning ? null : () => _scan(rescan: true),
    ),
    const SizedBox(height: AppSpace.s12),
    TextAction(
      label: '목록에 없어요 (이름 직접 입력)',
      style: AppText.body13.medium.muted,
      onPressed: () => _pick(null),
    ),
  ];

  List<Widget> _enterPassword() {
    final picked = _picked;
    final open = picked?.open ?? false;
    final error = _error;
    // 기기와 같이 글자 수가 아니라 바이트로 센다.
    final ssidBytes = utf8.encode(picked?.ssid ?? _ssid.text).length;
    final length = utf8.encode(_password.text).length;
    final passwordOk =
        open ||
        (length >= 8 && length <= 63) ||
        (picked == null && length == 0); // 직접 넣은 망은 비밀번호가 없을 수 있다
    final ready = ssidBytes >= 1 && ssidBytes <= 32 && passwordOk;
    void changed(String _) => setState(() {});
    return [
      const SizedBox(height: AppSpace.s6),
      Text('기기가 먼저 붙어 보고, 맞을 때만 저장해요.', style: AppText.body14.muted.paragraph),
      const SizedBox(height: AppSpace.s18),
      // 비밀번호 탓이 아니면 표시할 칸이 없으므로 위에서 먼저 알린다
      if (error != null && !error.password) ...[
        _ProblemCard(problem: error),
        const SizedBox(height: AppSpace.s14),
      ],
      if (picked == null)
        LabeledField(
          label: '와이파이 이름',
          field: AppTextField(
            controller: _ssid,
            exact: true,
            onChanged: changed,
          ),
          help: ssidBytes > 32 ? '이름이 너무 길어요' : '대문자·소문자까지 똑같이 써 주세요',
          helpIcon: AppIcons.info,
        )
      else
        LabeledField(
          label: '와이파이 이름',
          field: ReadOnlyField(picked.ssid),
          help: '기기가 찾은 와이파이예요',
          helpIcon: AppIcons.info,
        ),
      const SizedBox(height: AppSpace.s14),
      if (open)
        const HelpLine(text: '비밀번호가 없는 와이파이예요', icon: AppIcons.info)
      else
        LabeledField(
          label: '비밀번호',
          field: AppTextField(
            controller: _password,
            obscureText: !_showPassword,
            exact: true,
            keyboardType: TextInputType.visiblePassword,
            onChanged: changed,
            error: error?.password ?? false,
            suffix: IconButton(
              tooltip: _showPassword ? '비밀번호 숨기기' : '비밀번호 보기',
              onPressed: () => setState(() => _showPassword = !_showPassword),
              icon: AppIcon(
                _showPassword ? AppIcons.eyeOff : AppIcons.eye,
                size: AppIconSize.lg,
                color: AppColors.mutedForeground,
              ),
            ),
          ),
          help: picked == null ? '8~63자예요. 비밀번호가 없으면 비워 두세요' : '8~63자예요',
          helpIcon: AppIcons.info,
        ),
      if (error != null && error.password) ...[
        const SizedBox(height: AppSpace.s14),
        _ProblemCard(problem: error),
      ],
      // 직접 넣는 이름은 5G 망일 수 있다
      if (picked == null) ...[const SizedBox(height: AppSpace.s14), _band],
      const Spacer(),
      const SizedBox(height: AppSpace.s24),
      AppButton(label: '연결하기', onPressed: ready ? _send : null),
      const SizedBox(height: AppSpace.s12),
      TextAction(
        label: '다른 와이파이 고르기',
        style: AppText.body13.medium.muted,
        onPressed: () {
          _go(_Step.pick);
          if (!_scanning && _networks.isEmpty) _scan(rescan: true);
        },
      ),
    ];
  }

  List<Widget> _done() => [
    ..._message('연결됐어요', '기기의 보라색 불이 곧 꺼져요'),
    const Spacer(),
    AppButton(label: '계속하기', onPressed: _next),
  ];

  List<Widget> _unknown(String id) => [
    ..._message(
      '기기와 연결이 끊겼어요',
      '기기의 불을 확인해 주세요. 초록색이거나 꺼져 있으면 연결된 거예요. 보라색이면 다시 해 주세요',
    ),
    const Spacer(),
    _finished(variant: AppButtonVariant.primary),
    AppButton(
      label: '다시 시도',
      variant: AppButtonVariant.outline,
      onPressed: () => _connect(id),
    ),
  ];
}

/// A6 기기와 연결됨 (초록 카드)
class _JoinedCard extends StatelessWidget {
  const _JoinedCard({required this.deviceId});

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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s2,
              children: [
                Text('$deviceId 기기와 연결됐어요', style: AppText.body15.semibold),
                Text('이제 집 와이파이를 보낼 수 있어요', style: AppText.caption12.muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A6-2 비밀번호 틀림 같은 오류 (빨간 카드)
class _ProblemCard extends StatelessWidget {
  const _ProblemCard({required this.problem});

  final _Problem problem;

  @override
  Widget build(BuildContext context) {
    const fg = AppColors.red700;
    // 20초쯤 기다린 뒤 나오므로 화면을 보지 않아도 알게 읽어 준다
    return Semantics(
      liveRegion: true,
      child: AppCard(
        color: AppColors.red50,
        borderColor: AppColors.red200,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s14,
          vertical: AppSpace.s12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpace.s10,
          children: [
            const AppIcon(
              AppIcons.triangleAlert,
              size: AppIconSize.lg,
              color: fg,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpace.s2,
                children: [
                  Text(
                    problem.title,
                    style: AppText.body15.semibold.withColor(fg),
                  ),
                  if (problem.detail case final detail?)
                    Text(detail, style: AppText.body13.paragraph.withColor(fg)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NetworkRow extends StatelessWidget {
  const _NetworkRow({required this.network, required this.onTap});

  final DeviceNetwork network;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final signal = switch (network.rssi) {
      >= -60 => '신호 강함',
      >= -72 => '신호 보통',
      _ => '신호 약함',
    };
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSize.minTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s14,
            vertical: AppSpace.s12,
          ),
          child: Row(
            spacing: AppSpace.s12,
            children: [
              const AppIcon(AppIcons.wifi, size: AppIconSize.xl),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpace.s2,
                  children: [
                    Text(network.ssid, style: AppText.body15.semibold),
                    Text(
                      '$signal · ${network.open ? '비밀번호 없음' : '비밀번호 있음'}',
                      style: AppText.caption12.muted,
                    ),
                  ],
                ),
              ),
              if (!network.open)
                const AppIcon(
                  AppIcons.lock,
                  size: AppIconSize.md,
                  color: AppColors.mutedForeground,
                ),
              const AppIcon(
                AppIcons.chevronRight,
                size: AppIconSize.md,
                color: AppColors.mutedForeground,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
