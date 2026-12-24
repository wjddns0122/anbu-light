import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/alert_models.dart';

/// 기관 담당자가 다녀온 결과 (F4). 메모는 담당자가 쓴 그대로 보인다.
class VisitResultCard extends StatelessWidget {
  const VisitResultCard({super.key, required this.visit});

  final VisitResult visit;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpace.s6,
      children: [
        CardHeader(
          title: '방문 결과',
          subtitle: '${visit.visitedAt} 방문 · ${visit.by}',
          large: true,
        ),
        Text(
          '${visit.metWith} · ${visit.reason}',
          style: AppText.body15.semibold,
        ),
        if (visit.memo case final memo?)
          Text(memo, style: AppText.body14.paragraph),
      ],
    ),
  );
}
