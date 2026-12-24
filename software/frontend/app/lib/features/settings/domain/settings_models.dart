/// 로그인한 보호자 자신의 정보 (설정 C5)
class MyProfile {
  const MyProfile({required this.name, required this.maskedEmail, this.phone});

  /// 가족과 기관에 보이는 이름. 아직 없으면 빈 문자열.
  final String name;
  final String maskedEmail;

  /// 보호자 연락처(숫자만). 본인과 배정된 기관 담당자만 읽는다 (I3 10절 1번).
  final String? phone;
}
