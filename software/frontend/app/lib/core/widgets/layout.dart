import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'emergency_banner.dart';

/// 스크롤되는 본문. 내용이 짧으면 화면 높이를 채워서
/// `Spacer`로 버튼을 아래로 밀 수 있다 (Figma의 "간격 fh").
class ScrollBody extends StatelessWidget {
  const ScrollBody({
    super.key,
    required this.children,
    this.padding = AppSpace.screenTab,
    this.spacing = AppSpace.s12,
    this.header,
  });

  /// 본문과 함께 스크롤되는 머리. 글자를 키운 작은 폰에서 본문 자리를 뺏지 않는다.
  final Widget? header;
  final List<Widget> children;
  final EdgeInsets padding;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        if (header case final h?) SliverToBoxAdapter(child: h),
        SliverPadding(
          padding: padding,
          sliver: SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: spacing,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

/// 위쪽 고정 영역 + 스크롤 본문으로 된 기본 화면 틀.
/// 알림이 진행 중인 화면은 아래에 "위급하면 119"를 고정한다 ([emergencyBanner]).
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.body,
    this.header,
    this.backgroundColor = AppColors.background,
    this.emergencyBanner = false,
    this.bannerSide = AppSpace.s16,
  });

  final Widget? header;
  final Widget body;
  final Color backgroundColor;

  /// 위급할 때만 켠다 (F7): 진행 중인 알림의 상세, 상태를 읽지 못한 상세·홈.
  /// 알림 상태의 홈은 [EmergencyFooter]를 직접 쓴다.
  final bool emergencyBanner;

  /// 119 띠 좌우 여백. 본문 좌우 여백과 맞춘다.
  final double bannerSide;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,
      // 하단 탭 안에서는 AppShell의 Scaffold가 아래 여백을 이미 빼 주므로
      // 여기서는 늘 SafeArea를 둔다 (탭 없는 화면의 시스템 내비게이션 바 대비).
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?header,
            Expanded(
              child: EmergencyFooter(
                show: emergencyBanner,
                side: bannerSide,
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 본문 아래에 "위급하면 119"를 고정한다 (F7). 위급할 때만 보인다:
/// 진행 중인 알림의 상세(B5·온도·끊김)와 알림 상태의 홈. 비상(B6·B9)은 큰 119 버튼을 쓴다.
/// 스크롤해도 가려지지 않게 본문 밖에 둔다.
class EmergencyFooter extends StatelessWidget {
  const EmergencyFooter({
    super.key,
    required this.child,
    this.show = true,
    this.side = AppSpace.s16,
  });

  final Widget child;
  final bool show;

  /// 좌우 여백. 본문 좌우 여백과 맞춘다.
  final double side;

  @override
  Widget build(BuildContext context) {
    // 키보드가 올라와 있을 때는 입력칸 자리를 위해 잠시 숨긴다.
    if (!show || MediaQuery.viewInsetsOf(context).bottom > 0) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: child),
        Padding(
          padding: EdgeInsets.fromLTRB(side, AppSpace.s8, side, AppSpace.s12),
          child: const EmergencyBanner(),
        ),
      ],
    );
  }
}

/// 줄 안의 시각 (보통 오른쪽 끝). 날짜가 붙거나 글자를 키워 길어지면 줄을 바꾼다.
class TrailingTime extends StatelessWidget {
  const TrailingTime(
    this.text, {
    super.key,
    required this.style,
    this.textAlign = TextAlign.end,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: AppSize.trailingTime),
    child: Text(text, style: style, textAlign: textAlign),
  );
}

/// mock 저장소의 Future 결과를 보여 준다.
/// 디자인에 로딩·에러 화면이 없어서 가장 단순한 형태로 둔다.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.value,
    required this.builder,
    this.errorText,
    this.errorAction,
  });

  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  /// 오류마다 보일 글. null을 돌려주면 기본 글을 보인다.
  final String? Function(Object error)? errorText;

  /// 오류 글 아래에 둘 버튼
  final Widget? Function(Object error)? errorAction;

  @override
  Widget build(BuildContext context) {
    // 다시 읽기(1분마다)가 실패해도 받아 둔 화면을 두고, 옛 값일 수 있다고 알린다.
    // 따로 보일 글이 있는 오류(예: 연결된 가구 없음)는 받아 둔 화면이 이제 틀린 것이라 알린다.
    final error = value.error;
    return value.when(
      skipError: error == null || errorText?.call(error) == null,
      // 안내가 생기고 없어져도 본문의 자리를 그대로 둔다 (쓰던 글이 지워지지 않게)
      data: (data) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null)
            Container(
              color: AppColors.amber100,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s20,
                vertical: AppSpace.s8,
              ),
              child: Text(
                '새로 불러오지 못했어요. 지금과 다를 수 있어요.',
                style: AppText.body13.medium.withColor(AppColors.amber800),
              ),
            ),
          Expanded(key: const ValueKey('body'), child: builder(data)),
        ],
      ),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpace.s16,
            children: [
              Text(
                errorText?.call(e) ?? '정보를 불러오지 못했어요.',
                style: AppText.body14.muted,
                textAlign: TextAlign.center,
              ),
              ?errorAction?.call(e),
            ],
          ),
        ),
      ),
    );
  }
}
