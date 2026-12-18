import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/noop_push.dart';
import '../domain/push_service.dart';

/// Firebase 설정이 있으면 `main.dart`가 FCM 구현으로 바꾼다.
final pushMessagingProvider = Provider<PushMessaging>(
  (ref) => const NoopPushMessaging(),
);

/// Supabase 주소·키가 있으면 `main.dart`가 Supabase 구현으로 바꾼다.
final pushTokenRegistryProvider = Provider<PushTokenRegistry>(
  (ref) => const NoopPushTokenRegistry(),
);

/// 이 폰의 토큰을 서버에 등록해 둔다. 로그인 상태에 맞춰 `app.dart`가 켜고 끈다.
/// (로그인 상태를 여기서 watch하면 로그아웃(`AuthSession.signOut`)이 이것을 부를 때 순환한다)
final pushTokenSyncProvider = Provider<PushTokenSync>((ref) {
  final sync = PushTokenSync(
    ref.watch(pushMessagingProvider),
    ref.watch(pushTokenRegistryProvider),
  );
  ref.onDispose(sync.stop);
  return sync;
});

/// 등록이 실패해도(인터넷 끊김 등) 앱을 막지 않는다. 다음에 앱을 열 때 다시 등록한다.
class PushTokenSync {
  PushTokenSync(this._messaging, this._registry);

  final PushMessaging _messaging;
  final PushTokenRegistry _registry;

  bool _active = false;
  String? _registered;
  StreamSubscription<String>? _refreshes;

  /// 서버로 가는 중인 등록 요청. 해제는 이것이 끝난 뒤에 보낸다
  /// (먼저 보내면 서버가 해제 → 등록 순으로 처리해 토큰이 남을 수 있다).
  Future<void>? _registering;

  /// 서버에 마지막으로 등록한 토큰
  String? get registeredToken => _registered;

  /// 마지막 등록 실패 이유 (성공하면 비운다). 개발용 화면 목록이 보여 준다.
  String? get lastError => _lastError;
  String? _lastError;

  Future<void> start() async {
    if (_active) return;
    _active = true;
    _lastError = null;
    _refreshes = _messaging.tokenRefreshes.listen(
      _register,
      onError: (Object e) => _fail('바뀐 토큰을 받지 못함', e),
    );
    try {
      final token = await _messaging.token();
      if (token != null) await _register(token);
    } catch (e) {
      _fail('토큰을 받지 못함', e);
    }
  }

  void _fail(String what, Object e) {
    _lastError = '$what: $e';
    debugPrint('푸시 $_lastError');
  }

  void stop() {
    _active = false;
    _refreshes?.cancel();
    _refreshes = null;
  }

  Future<void> _register(String token) async {
    if (!_active) return;
    final request = _registry.register(token);
    _registering = request.then((_) {}, onError: (_) {});
    try {
      await request;
      if (!_active) return; // 그사이 로그아웃함 (해제가 이 토큰을 지운다)
      _registered = token;
      _lastError = null;
    } catch (e) {
      _fail('서버 등록 실패', e);
    }
  }

  /// 로그아웃하기 전에 부른다 (서버에 로그인해 있어야 지울 수 있다).
  /// 실패해도 로그아웃은 계속한다. 남은 토큰은 다른 계정이 이 폰에서 로그인하면
  /// 그 계정으로 옮겨지고, 앱을 지우면 FCM이 무효로 알려 서버가 지운다.
  Future<void> unregister({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    stop();
    final registered = _registered;
    _registered = null;
    Future<void> run() async {
      await _registering;
      // 이번 실행에서 등록하지 못했어도(오프라인으로 열었음) 예전 실행에서 등록한
      // 같은 토큰이 서버에 남아 있을 수 있으므로 폰의 지금 토큰을 해제한다.
      final token = registered ?? await _messaging.token();
      if (token != null) await _registry.unregister(token);
    }

    try {
      // 오프라인이면 토큰 묻기부터 오래 걸릴 수 있다. 로그아웃을 오래 막지 않는다.
      await run().timeout(timeout);
    } catch (e) {
      debugPrint('푸시 토큰 해제 실패: $e');
    }
  }
}
