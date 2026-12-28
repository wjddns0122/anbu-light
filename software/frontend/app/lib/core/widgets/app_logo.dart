import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// 로고 "집 + 빛" (Figma 로고 시안 3): teal 둥근 상자 안의 흰 집과 호박색 빛.
/// 앱 아이콘(`android/app/src/main/res`)과 같은 그림이다.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = AppSize.logo});

  /// 상자 한 변. 로고는 그 0.69배 (Figma A1: 52 상자에 36 로고), 모서리는 0.27배.
  final double size;

  static const asset = 'assets/brand/logo.svg';

  @override
  Widget build(BuildContext context) {
    final symbol = size * AppSize.logoSymbol / AppSize.logo;
    return Semantics(
      label: '안부등',
      image: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.brand,
          borderRadius: BorderRadius.circular(
            size * AppSpace.s14 / AppSize.logo,
          ),
        ),
        child: SvgPicture.asset(asset, width: symbol, height: symbol),
      ),
    );
  }
}
