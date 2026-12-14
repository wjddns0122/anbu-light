import '../../../core/domain/household_status.dart';

class SettingsData {
  const SettingsData({
    required this.guardianName,
    required this.maskedEmail,
    required this.householdAlias,
    required this.householdStatus,
    required this.familyCount,
    required this.notificationsOn,
    required this.nightSoundOn,
  });

  final String guardianName;
  final String maskedEmail;
  final String householdAlias;
  final HouseholdStatus householdStatus;
  final String familyCount;
  final bool notificationsOn;
  final bool nightSoundOn;

  /// 아바타 글자 (이름 첫 글자)
  String get initial => guardianName.isEmpty ? '' : guardianName.substring(0, 1);

  SettingsData copyWith({bool? notificationsOn, bool? nightSoundOn}) =>
      SettingsData(
        guardianName: guardianName,
        maskedEmail: maskedEmail,
        householdAlias: householdAlias,
        householdStatus: householdStatus,
        familyCount: familyCount,
        notificationsOn: notificationsOn ?? this.notificationsOn,
        nightSoundOn: nightSoundOn ?? this.nightSoundOn,
      );
}
