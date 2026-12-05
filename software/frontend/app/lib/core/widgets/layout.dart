import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// 스크롤되는 본문. 내용이 짧으면 화면 높이를 채워서
/// `Spacer`로 버튼을 아래로 밀 수 있다 (Figma의 "간격 fh").
class ScrollBody extends StatelessWidget {
  const ScrollBody({
    super.key,
    required this.children,
    this.padding = AppSpace.screenTab,
    this.spacing = AppSpace.s12,
  });

  final List<Widget> children;
  final EdgeInsets padding;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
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

/// 위쪽 고정 영역 + 스크롤 본문으로 된 기본 화면 틀
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.body,
    this.header,
    this.backgroundColor = AppColors.background,
  });

  final Widget? header;
  final Widget body;
  final Color backgroundColor;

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
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// mock 저장소의 Future 결과를 보여 준다.
/// 디자인에 로딩·에러 화면이 없어서 가장 단순한 형태로 둔다.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: builder,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.s24),
          child: Text(
            '정보를 불러오지 못했어요.',
            style: AppText.body14.muted,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
