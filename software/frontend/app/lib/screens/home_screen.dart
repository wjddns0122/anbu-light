import 'package:flutter/material.dart';

import '../widgets/emergency_banner.dart';

/// 첫 화면. 가족 상태(F3)가 들어갈 자리이며 지금은 빈 틀이다.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('안부등')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.home_outlined, size: 64),
              const SizedBox(height: 16),
              Text('가족 상태', style: text.headlineSmall),
              const SizedBox(height: 8),
              Text(
                '화면 준비 중입니다.',
                style: text.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const EmergencyBanner(),
    );
  }
}
