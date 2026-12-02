import 'package:flutter/material.dart';

/// 모든 화면 아래에 두는 "위급하면 119" 안내 (PRD F7, 7장 안전).
///
/// 색만으로 구분하지 않도록 아이콘과 글자를 함께 쓴다.
class EmergencyBanner extends StatelessWidget {
  const EmergencyBanner({super.key});

  static const title = '위급하면 119';
  static const detail = '이 앱은 응급 구조 서비스가 아닙니다.';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Material(
      color: colors.errorContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.local_hospital, color: colors.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.titleMedium?.copyWith(
                        color: colors.onErrorContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      detail,
                      style: text.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
