class FoundDevice {
  const FoundDevice({required this.deviceId, required this.detail});

  final String deviceId;

  /// "펌웨어 0.3.0 · 처음 등록하는 기기"
  final String detail;
}

enum SetupStepState { done, current, todo }

class SetupStep {
  const SetupStep({
    required this.title,
    required this.detail,
    required this.state,
  });

  final String title;
  final String detail;
  final SetupStepState state;
}

class WifiNetwork {
  const WifiNetwork({
    required this.ssid,
    this.isDevice = false,
    this.unsupported = false,
  });

  final String ssid;

  /// 안부등 기기의 임시 와이파이
  final bool isDevice;

  /// 5GHz 등 기기가 못 쓰는 망
  final bool unsupported;
}

class CompletionItem {
  const CompletionItem(this.label, this.value);
  final String label;
  final String value;
}

enum WatchStepKind { motion, voice, guardian, agency }

class WatchStep {
  const WatchStep(this.kind, this.label);
  final WatchStepKind kind;
  final String label;
}

/// 기기 등록 4단계에 쓰는 값 묶음
class RegistrationInfo {
  const RegistrationInfo({
    required this.device,
    required this.defaultAlias,
    required this.relations,
    required this.guardianName,
    required this.setupSteps,
    required this.networks,
    required this.completion,
    required this.watchSteps,
  });

  final FoundDevice device;
  final String defaultAlias;
  final List<String> relations;
  final String guardianName;
  final List<SetupStep> setupSteps;
  final List<WifiNetwork> networks;
  final List<CompletionItem> completion;
  final List<WatchStep> watchSteps;
}
