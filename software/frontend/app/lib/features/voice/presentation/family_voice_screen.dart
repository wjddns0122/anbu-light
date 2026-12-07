import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/charts/chart_parts.dart';
import '../../../core/widgets/layout.dart';
import '../domain/voice_models.dart';
import 'voice_providers.dart';

/// C4 가족 음성 (F9)
class FamilyVoiceScreen extends ConsumerWidget {
  const FamilyVoiceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      header: const BackTitleBar(title: '가족 음성'),
      body: AsyncBody(
        value: ref.watch(familyVoiceProvider),
        builder: (v) => ScrollBody(
          spacing: AppSpace.s10,
          children: [
            _CurrentVoiceCard(voice: v),
            _ScheduleCard(items: v.schedule),
            _HistoryCard(items: v.history),
            const Spacer(),
            AppButton(
              label: '다시 녹음하기',
              icon: AppIcons.mic,
              size: AppButtonSize.md,
              onPressed: () => context.push(Routes.voiceRecord),
            ),
          ],
        ),
      ),
    );
  }
}

class _CurrentVoiceCard extends StatelessWidget {
  const _CurrentVoiceCard({required this.voice});

  final FamilyVoice voice;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.s12,
        children: [
          CardHeader(
            title: '지금 기기에서 나오는 목소리',
            subtitle: voice.recordedNote,
            large: true,
            trailing: voice.savedOnDevice
                ? const PillBadge(
                    label: '기기에 저장됨',
                    icon: AppIcons.circleCheck,
                    tone: BadgeTone.green,
                  )
                : null,
          ),
          Row(
            spacing: AppSpace.s12,
            children: [
              Semantics(
                button: true,
                label: '지금 목소리 듣기',
                child: Material(
                  color: AppColors.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => notReady(context),
                    child: const SizedBox.square(
                      dimension: AppSize.minTap,
                      child: Center(
                        child: AppIcon(
                          AppIcons.play,
                          size: AppIconSize.xl,
                          color: AppColors.primaryForeground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Waveform(
                  levels: voice.waveform,
                  height: AppChart.h36,
                  activeCount: voice.playedBars,
                ),
              ),
              Text(voice.duration, style: AppText.body13.medium.muted),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(AppSpace.s12),
            decoration: BoxDecoration(
              color: AppColors.muted,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s4,
              children: [
                Text('들려줄 말', style: AppText.caption11.muted),
                Text(voice.phrase, style: AppText.body15.semibold),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({required this.items});

  final List<VoiceSchedule> items;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s10,
        children: [
          Text('언제 들려주나요?', style: AppText.body15.semibold),
          for (final s in items)
            Row(
              spacing: AppSpace.s10,
              children: [
                const IconCircle(
                  size: AppSize.circle28,
                  color: AppColors.blue50,
                  child: AppIcon(
                    AppIcons.mic,
                    size: AppIconSize.sm,
                    color: AppColors.blue700,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpace.s1,
                    children: [
                      Text(s.title, style: AppText.body14.medium),
                      Text(s.detail, style: AppText.caption12.muted),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.items});

  final List<VoiceHistoryEntry> items;

  @override
  Widget build(BuildContext context) {
    return DividedCard(
      header: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s14,
          vertical: AppSpace.s12,
        ),
        child: Text('바꾼 기록', style: AppText.body13.semibold),
      ),
      children: [
        for (final h in items)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s14,
              vertical: AppSpace.s10,
            ),
            child: Row(
              spacing: AppSpace.s10,
              children: [
                Text(h.at, style: AppText.caption12.medium.muted),
                Expanded(child: Text(h.description, style: AppText.body13)),
                Flexible(child: Text(h.by, style: AppText.caption12.muted)),
              ],
            ),
          ),
      ],
    );
  }
}
