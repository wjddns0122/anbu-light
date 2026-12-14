import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/charts/chart_parts.dart';
import '../../../core/widgets/layout.dart';
import '../../voice/presentation/voice_providers.dart';
import 'widgets/registration_header.dart';

/// A7 기기 등록 4/4 · 가족 음성 (F9). 녹음은 화면만 (실제 녹음 X).
class VoiceRecordScreen extends ConsumerWidget {
  const VoiceRecordScreen({super.key, this.fromSettings = false});

  /// 설정 > 가족 음성 > 다시 녹음하기에서 연 경우 (등록 단계 표시 없음)
  final bool fromSettings;

  /// Figma 파형 높이 (56 기준). 뒤쪽 6은 아직 녹음 안 된 부분.
  static const _levels = [
    6,
    10,
    18,
    26,
    14,
    30,
    40,
    22,
    12,
    34,
    46,
    28,
    16,
    38,
    52,
    30,
    18,
    10,
    24,
    36,
    44,
    26,
    14,
    20,
    32,
    42,
    24,
    12,
    8,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
  ];
  static const _recorded = 28;
  static const _elapsed = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guide = ref.watch(recordingGuideProvider);
    void stop() =>
        fromSettings ? context.pop() : context.go(Routes.registerDone);

    return AppPage(
      bannerSide: AppSpace.s20,
      header: fromSettings
          ? const BackTitleBar(title: '다시 녹음')
          : const RegistrationHeader(step: 4),
      body: ScrollBody(
        padding: AppSpace.screenFlow,
        spacing: AppSpace.s14,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s6,
            children: [
              Text('어르신께 들려줄\n목소리를 녹음해요', style: AppText.title24),
              Text(
                '움직임이 오래 없을 때 기기가 이 목소리로 먼저 여쭤봐요.',
                style: AppText.body14.muted,
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(AppSpace.s16),
            decoration: BoxDecoration(
              color: AppColors.muted,
              borderRadius: BorderRadius.circular(AppRadius.xl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s6,
              children: [
                Text('이렇게 읽어 주세요', style: AppText.caption12.muted),
                Text(guide.phrase, style: AppText.title22),
                Text(guide.tip, style: AppText.caption12.muted),
              ],
            ),
          ),
          Waveform(
            levels: [for (final l in _levels) l / AppChart.h56],
            height: AppChart.h56,
            activeCount: _recorded,
            inactiveColor: AppColors.chart2,
          ),
          _TimerRow(elapsed: _elapsed, limit: guide.limitSeconds),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.tiny),
            child: LinearProgressIndicator(
              value: _elapsed / guide.limitSeconds,
              minHeight: AppSpace.s6,
              color: AppColors.red600,
              backgroundColor: AppColors.muted,
            ),
          ),
          const Spacer(),
          Column(
            spacing: AppSpace.s8,
            children: [
              Semantics(
                button: true,
                label: '녹음 멈추기',
                child: GestureDetector(
                  onTap: stop,
                  child: Container(
                    width: AppSize.recordButton,
                    height: AppSize.recordButton,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.red600,
                      shape: BoxShape.circle,
                    ),
                    child: Container(
                      width: AppSize.recordStop,
                      height: AppSize.recordStop,
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                    ),
                  ),
                ),
              ),
              Text('눌러서 멈추기', style: AppText.body14.semibold),
              Text(
                '${guide.limitSeconds}초가 되면 자동으로 멈춰요 · ${guide.format}로 바꿔 보내요',
                style: AppText.caption12.muted,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimerRow extends StatelessWidget {
  const _TimerRow({required this.elapsed, required this.limit});

  final int elapsed;
  final int limit;

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: AppSpace.s6,
      children: [
        // 글자를 키워도 한 줄에 들어가게 시간 부분을 줄인다.
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: AppSpace.s6,
              children: [
                Text(_fmt(elapsed), style: AppText.timer40),
                Text('/ ${_fmt(limit)}', style: AppText.body16.muted),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s10,
            vertical: AppSpace.s4,
          ),
          decoration: BoxDecoration(
            color: AppColors.red50,
            border: Border.all(color: AppColors.red200),
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpace.s6,
            children: [
              Container(
                width: AppSpace.s8,
                height: AppSpace.s8,
                decoration: const BoxDecoration(
                  color: AppColors.red600,
                  shape: BoxShape.circle,
                ),
              ),
              Text(
                '녹음 중',
                style: AppText.caption12.semibold.withColor(AppColors.red700),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
