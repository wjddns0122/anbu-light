/// 서버(I3 5절)가 주는 알림·처리 기록·기기 상태를 그대로 담는다.
/// 화면 글자는 `alert_presenter.dart`가 만든다.
library;

/// `alerts` 한 행과 그 가구 별칭, 처리 기록
class AlertRow {
  const AlertRow({
    required this.id,
    required this.alertNo,
    required this.householdId,
    required this.alias,
    required this.kind,
    required this.stage,
    required this.state,
    required this.testMode,
    required this.createdAt,
    this.occurredAt,
    this.closedAt,
    this.closeReason,
    this.lastMotionAt,
    this.checkStartedAt,
    this.actions = const [],
    this.visit,
  });

  factory AlertRow.fromJson(Map<String, dynamic> j) => AlertRow(
    id: j['id'] as String,
    alertNo: (j['alert_no'] as num?)?.toInt(),
    householdId: j['household_id'] as String,
    alias: (j['household'] as Map<String, dynamic>?)?['alias'] as String?,
    kind: j['kind'] as String,
    stage: j['stage'] as String,
    state: j['state'] as String,
    testMode: j['test_mode'] as bool? ?? false,
    createdAt: _time(j['created_at'])!,
    occurredAt: _time(j['occurred_at']),
    closedAt: _time(j['closed_at']),
    closeReason: j['close_reason'] as String?,
    lastMotionAt: _time(j['last_motion_at']),
    checkStartedAt: _time(j['check_started_at']),
    actions: [
      for (final a in (j['alert_actions'] as List<dynamic>? ?? const []))
        ActionRow.fromJson(a as Map<String, dynamic>),
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
  );

  final String id;
  final int? alertNo;
  final String householdId;
  final String? alias;

  /// `emergency` · `no_response` · `temp_high` · `temp_low` · `offline`
  final String kind;

  /// `guardian` · `agency`
  final String stage;

  /// `open` · `acknowledged` · `visit_requested` · `closed`
  final String state;
  final bool testMode;
  final DateTime createdAt;
  final DateTime? occurredAt;
  final DateTime? closedAt;
  final String? closeReason;
  final DateTime? lastMotionAt;
  final DateTime? checkStartedAt;

  /// 시각 순
  final List<ActionRow> actions;

  /// 방문 결과. 상세·처리 완료에서만 읽는다.
  final VisitRow? visit;

  AlertRow withVisit(VisitRow? visit) => AlertRow(
    id: id,
    alertNo: alertNo,
    householdId: householdId,
    alias: alias,
    kind: kind,
    stage: stage,
    state: state,
    testMode: testMode,
    createdAt: createdAt,
    occurredAt: occurredAt,
    closedAt: closedAt,
    closeReason: closeReason,
    lastMotionAt: lastMotionAt,
    checkStartedAt: checkStartedAt,
    actions: actions,
    visit: visit,
  );

  /// 화면에 보일 발생 시각 (I3 5절: `occurred_at`이 있으면 그것).
  /// 기기 시계가 틀렸으면(받기 72시간 전 ~ 5분 뒤 밖) 서버처럼 받은 시각을 쓴다 (I3 4절).
  /// `offline`의 값은 서버가 적은 마지막 수신 시각이라 그대로 믿는다.
  DateTime get shownAt {
    final at = occurredAt;
    if (at == null) return createdAt;
    if (kind == 'offline') return at;
    final early = createdAt.difference(at);
    return early > const Duration(hours: 72) ||
            early < const Duration(minutes: -5)
        ? createdAt
        : at;
  }

  /// 사람이 처음 확인·방문 요청·종료한 기록 (확인까지 걸린 시간, I3 5절)
  ActionRow? get firstHumanResponse {
    for (final a in actions) {
      if (a.isMember &&
          (a.type == 'acknowledged' ||
              a.type == 'visit_requested' ||
              a.type == 'closed')) {
        return a;
      }
    }
    return null;
  }

  /// 보호자가 처음 확인·방문 요청·종료한 기록 (보호자 확인 시간, I3 5절)
  ActionRow? get firstGuardianResponse {
    for (final a in actions) {
      if (a.isMember &&
          a.role == 'guardian' &&
          (a.type == 'acknowledged' ||
              a.type == 'visit_requested' ||
              a.type == 'closed')) {
        return a;
      }
    }
    return null;
  }

  /// [type]의 마지막 기록 (예: `reconnected`, `temp_normal`)
  ActionRow? last(String type) {
    ActionRow? found;
    for (final a in actions) {
      if (a.type == type) found = a;
    }
    return found;
  }

  /// 사람이 처음 확인한 기록
  ActionRow? get firstAcknowledged {
    for (final a in actions) {
      if (a.isMember && a.type == 'acknowledged') return a;
    }
    return null;
  }
}

/// `alert_actions` 한 행과 처리한 사람
class ActionRow {
  const ActionRow({
    required this.actor,
    required this.type,
    required this.createdAt,
    this.memberId,
    this.memberLoaded = false,
    this.displayName,
    this.role,
  });

  factory ActionRow.fromJson(Map<String, dynamic> j) {
    final member = j['member'] as Map<String, dynamic>?;
    return ActionRow(
      actor: j['actor'] as String,
      type: j['type'] as String,
      createdAt: _time(j['created_at'])!,
      memberId: j['member_id'] as String?,
      memberLoaded: member != null,
      displayName: member?['display_name'] as String?,
      role: member?['role'] as String?,
    );
  }

  /// `member` · `system`
  final String actor;
  final String type;
  final DateTime createdAt;
  final String? memberId;

  /// 처리한 사람의 `members` 행을 읽을 수 있었는지 (I3 5절 "이전 구성원")
  final bool memberLoaded;
  final String? displayName;

  /// `guardian` · `staff`
  final String? role;

  bool get isMember => actor == 'member';
}

/// `visit_results` 한 행 (I3 5절)
class VisitRow {
  const VisitRow({
    required this.visitedAt,
    required this.metWith,
    required this.reason,
    this.memo,
    this.displayName,
  });

  factory VisitRow.fromJson(Map<String, dynamic> j) => VisitRow(
    visitedAt: _time(j['visited_at'])!,
    metWith: j['met_with'] as String,
    reason: j['reason'] as String,
    memo: j['memo'] as String?,
    displayName:
        (j['member'] as Map<String, dynamic>?)?['display_name'] as String?,
  );

  final DateTime visitedAt;

  /// `self` · `family` · `neighbor` · `none`
  final String metWith;
  final String reason;
  final String? memo;
  final String? displayName;
}

/// `device_status` 한 행 (I3 4절)
class DeviceNow {
  const DeviceNow({
    this.lastSeenAt,
    this.lastMotionAt,
    this.tempC,
    this.humidity,
    this.envAt,
    this.envSimulated = false,
    this.askTimes = const [],
  });

  factory DeviceNow.fromJson(Map<String, dynamic> j) => DeviceNow(
    lastSeenAt: _time(j['last_seen_at']),
    lastMotionAt: _time(j['last_motion_at']),
    tempC: (j['temp_c'] as num?)?.toDouble(),
    humidity: (j['humidity'] as num?)?.toDouble(),
    envAt: _time(j['env_at']),
    envSimulated: j['env_simulated'] as bool? ?? false,
    askTimes: [
      for (final t in (j['ask_times'] as List<dynamic>? ?? const [])) _time(t)!,
    ],
  );

  final DateTime? lastSeenAt;
  final DateTime? lastMotionAt;
  final double? tempC;
  final double? humidity;
  final DateTime? envAt;

  /// 흉내 온도(시험 명령)인지. 화면은 "시험"으로 표시한다 (I3 4절)
  final bool envSimulated;
  final List<DateTime> askTimes;
}

/// `hourly_activity`의 한 시간 칸 (A1)
class HourMotion {
  const HourMotion(this.hour, this.motion);

  /// `covered_min`이 0이면 기록이 없는 시간이라 0으로 그리지 않는다 (I3 7절)
  factory HourMotion.fromJson(Map<String, dynamic> j) => HourMotion(
    _time(j['hour'])!,
    ((j['covered_min'] as num?) ?? 0) > 0
        ? (j['motion'] as num?)?.toInt()
        : null,
  );

  /// 그 시간이 시작되는 순간
  final DateTime hour;

  /// 기록이 없는 시간이면 null
  final int? motion;
}

DateTime? _time(Object? v) => v == null ? null : DateTime.parse(v as String);
