import 'package:flutter/widgets.dart';

import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_bars.dart';

/// "기기 등록 n/4" 상단 막대 + 단계 막대
class RegistrationHeader extends StatelessWidget {
  const RegistrationHeader({super.key, required this.step, this.total = 4});

  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BackTitleBar(
          title: '기기 등록',
          trailing: Text('$step/$total', style: AppText.body14.semibold.muted),
        ),
        StepProgress(total: total, current: step),
      ],
    );
  }
}
