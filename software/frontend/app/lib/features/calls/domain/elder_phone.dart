/// 어르신 전화번호. 서버에 두지 않고 보호자의 폰에만 저장한다 (I3 10절 1번).
library;

/// 가구마다 번호 하나
abstract interface class ElderPhoneStore {
  /// 저장한 번호(숫자만). 없으면 null.
  Future<String?> read(String householdId);

  /// null이면 지운다
  Future<void> write(String householdId, String? phone);
}

/// 숫자만 남긴 전화번호. 모양이 틀리면 null.
/// 서버의 보호자 연락처(`update_my_phone`)와 같은 규칙이다: 0으로 시작하는 9~11자리.
String? normalizePhone(String input) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  // 연락처 앱에서 붙여 넣은 +82 10-…
  if (input.trim().startsWith('+82')) {
    digits = digits.substring(2);
    if (!digits.startsWith('0')) digits = '0$digits';
  }
  return RegExp(r'^0\d{8,10}$').hasMatch(digits) ? digits : null;
}

/// "01012345678" → "010-1234-5678"
String formatPhone(String digits) {
  final area = digits.startsWith('02') ? 2 : 3;
  if (digits.length < area + 5) return digits;
  final last = digits.length - 4;
  return '${digits.substring(0, area)}-${digits.substring(area, last)}-'
      '${digits.substring(last)}';
}
