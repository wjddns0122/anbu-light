import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_auth_repository.dart';
import '../domain/auth_repository.dart';

final authRepositoryProvider =
    Provider<AuthRepository>((ref) => const MockAuthRepository());

/// A1에서 입력한 이메일 (A2에서 가린 형태로 보여 준다)
class LoginEmail extends Notifier<String> {
  @override
  String build() => '';

  void set(String email) => state = email;
}

final loginEmailProvider =
    NotifierProvider<LoginEmail, String>(LoginEmail.new);
