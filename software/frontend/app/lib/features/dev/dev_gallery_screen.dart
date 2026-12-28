import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/routes.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/app_actions.dart';
import '../../core/widgets/app_card.dart';
import '../alerts/data/mock_alert_repository.dart';
import '../auth/presentation/auth_providers.dart';
import '../home/data/mock_home_repository.dart';
import '../home/presentation/home_providers.dart';
import '../life_settings/data/mock_life_settings_repository.dart';
import '../life_settings/domain/life_settings.dart';
import '../life_settings/presentation/life_settings_providers.dart';
import '../push/presentation/push_providers.dart';
import '../voice_push/data/mock_voice_push_repository.dart';

/// 개발용 화면 목록. 디버그 빌드에서 A1 로고를 길게 누르면 열린다.
/// Figma 21장을 바로 열고, 홈 상태(정상·확인 중·끊김·알림·비상)를 바꿔 볼 수 있다.
class DevGalleryScreen extends ConsumerWidget {
  const DevGalleryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedHouseholdProvider);
    final push = ref.read(pushTokenSyncProvider);
    // 푸시가 안 올 때 원인을 폰에서 본다 (화면을 다시 열면 갱신)
    final pushStatus = push.registeredToken != null
        ? '서버에 토큰 등록됨'
        : push.lastError ?? '서버에 등록 안 됨 (로그인 전이거나 Supabase·Firebase 설정 없이 빌드)';

    void home(String householdId) {
      ref.read(selectedHouseholdProvider.notifier).select(householdId);
      context.go(Routes.home);
    }

    final items = <(String, VoidCallback)>[
      ('A0 글자 크기', () => context.push(Routes.textSize)),
      ('A1 로그인 · 이메일', () => context.go(Routes.login)),
      ('A2 로그인 · 코드 입력', () => context.push(Routes.loginCode)),
      ('A3 알림 권한', () => context.push(Routes.notifications)),
      ('A4 기기 등록 1/4 · QR', () => context.push(Routes.registerQr)),
      ('A5 기기 등록 2/4 · 가구 정보', () => context.push(Routes.registerInfo)),
      ('A6 기기 등록 3/4 · 와이파이', () => context.push(Routes.registerWifi)),
      ('A7 기기 등록 4/4 · 가족 음성', () => context.push(Routes.registerVoice)),
      ('A8 등록 완료', () => context.push(Routes.registerDone)),
      ('B1 홈 · 정상', () => home(MockHomeRepository.normalId)),
      ('B2 홈 · 확인 중', () => home(MockHomeRepository.checkingId)),
      ('B3 홈 · 연결 끊김', () => home(MockHomeRepository.offlineId)),
      (
        'B13 홈 · 외출 중 (가짜 데이터일 때 3일 외출로 바꿈)',
        () async {
          // 서버에 연결한 빌드에서는 가짜 가구를 서버에 저장하지 않는다
          final repo = ref.read(lifeSettingsRepositoryProvider);
          if (repo is MockLifeSettingsRepository) {
            final id = MockHomeRepository.normalId;
            final now = DateTime.now();
            await repo.save(
              id,
              (await repo.fetch(
                id,
              )).copyWith(awayUntil: AwayChoice.threeDays.untilFrom(now)),
            );
            ref.invalidate(lifeSettingsProvider(id));
          }
          home(MockHomeRepository.normalId);
        },
      ),
      ('홈 · 알림 (Figma 없음)', () => home(MockHomeRepository.alertId)),
      ('B9 홈 · 비상', () => home(MockHomeRepository.emergencyId)),
      ('B4 푸시 알림 (미리 보기)', () => context.push(Routes.devPush)),
      (
        'B5 알림 상세 · 대답 없음',
        () => context.go(Routes.alertDetail(MockAlertRepository.noResponseId)),
      ),
      (
        'B6 알림 상세 · 비상 버튼',
        () => context.go(Routes.alertDetail(MockAlertRepository.emergencyId)),
      ),
      (
        'B7 답 고르기 (B5에서 "답 고르고 알림 닫기")',
        () => context.go(Routes.alertDetail(MockAlertRepository.noResponseId)),
      ),
      (
        'B8 처리 완료',
        () => context.go(Routes.alertClosed(MockAlertRepository.noResponseId)),
      ),
      ('B10·B12 음성 보내기 (B12는 주무시는 시간에만)', () => context.push(Routes.voicePush)),
      (
        'B11 음성 보내기 · 전달 상태',
        () => context.push(
          Routes.voicePushSent(MockVoicePushRepository.sampleId),
        ),
      ),
      ('C1 알림 목록', () => context.go(Routes.alerts)),
      ('C2·C3 최근 활동 (오늘/7일)', () => context.go(Routes.activity)),
      ('C4 가족 음성', () => context.go(Routes.voice)),
      ('C5 설정', () => context.go(Routes.settings)),
      ('C6 생활 시간', () => context.go(Routes.settingsLife)),
    ];

    return Scaffold(
      appBar: AppBar(title: Text('화면 목록 (개발용)', style: AppText.title18)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpace.s16),
        children: [
          // 서버 없이 폰이 푸시를 받는지 본다: 토큰을 복사해 Firebase 콘솔
          // (Messaging → 테스트 메시지 전송)에 넣는다. README "Firebase 푸시".
          AppCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              title: Text('푸시 토큰 복사 (Firebase 시험 메시지용)', style: AppText.body14),
              subtitle: Text(pushStatus, style: AppText.caption12.muted),
              dense: true,
              onTap: () => _copyPushToken(context, ref),
            ),
          ),
          const SizedBox(height: AppSpace.s16),
          Text('지금 홈 가구: $selected', style: AppText.caption12.muted),
          const SizedBox(height: AppSpace.s8),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (label, onTap) in items)
                  ListTile(
                    title: Text(label, style: AppText.body14),
                    // 로그인 뒤 화면도 바로 열 수 있게 mock 로그인 상태로 만든다.
                    onTap: () {
                      ref.read(authSessionProvider.notifier).signIn();
                      onTap();
                    },
                    dense: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _copyPushToken(BuildContext context, WidgetRef ref) async {
  String? token;
  try {
    token = await ref.read(pushMessagingProvider).token();
  } catch (_) {
    token = null;
  }
  if (!context.mounted) return;
  if (token == null) {
    showAppMessage(context, '푸시 토큰이 없어요. google-services.json 없이 빌드했는지 보세요.');
    return;
  }
  await Clipboard.setData(ClipboardData(text: token));
  if (context.mounted) showAppMessage(context, '푸시 토큰을 복사했어요.');
}
