import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_colors.dart';

/// Figma의 icon/* 컴포넌트(lucide)를 SVG로 옮긴 것.
enum AppIcons {
  activity,
  arrowLeft('arrow-left'),
  bell,
  camera,
  check,
  chevronRight('chevron-right'),
  circleCheck('circle-check'),
  clock,
  droplets,
  eye,
  eyeOff('eye-off'),
  hourglass,
  house,
  info,
  lock,
  logOut('log-out'),
  mail,
  mic,
  moon,
  phone,
  play,
  qrCode('qr-code'),
  refreshCw('refresh-cw'),
  rotateCcw('rotate-ccw'),
  send,
  settings,
  shieldCheck('shield-check'),
  siren,
  squarePen('square-pen'),
  thermometer,
  triangleAlert('triangle-alert'),
  type,
  userRound('user-round'),
  users,
  wifi,
  wifiOff('wifi-off');

  const AppIcons([this._file]);
  final String? _file;

  String get asset => 'assets/icons/${_file ?? name}.svg';
}

class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size = 20,
    this.color = AppColors.foreground,
  });

  final AppIcons icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      icon.asset,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}
