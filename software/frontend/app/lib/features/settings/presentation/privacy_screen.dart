import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/layout.dart';

/// 개인정보 · 수집 항목 (Figma 없음). 설정(C5) "기타"에서 연다.
/// 무엇을 모으고 누가 보는지는 서버의 표와 읽기 규칙(PRD 7장, D2·D13·D14, I3)을 옮긴 것이다.
/// 서버가 모으는 것이나 읽는 사람이 바뀌면 여기도 고친다.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) => const AppPage(
    header: BackTitleBar(title: '개인정보'),
    body: ScrollBody(
      spacing: AppSpace.s8,
      children: [
        _Section('어르신 댁 기기가 모으는 것', [
          _Item(AppIcons.activity, '움직임', '움직임이 감지된 시각'),
          _Item(AppIcons.thermometer, '온도와 습도', '기기를 둔 방의 온도와 습도'),
          _Item(AppIcons.bell, '버튼과 안부 확인', '버튼을 누른 시각과 기기가 안부를 여쭌 시각'),
          _Item(AppIcons.wifi, '기기 연결', '기기가 켜진 시각과 마지막으로 소식을 보낸 시각'),
          _Item(
            AppIcons.shieldCheck,
            '모으지 않는 것',
            '기기에는 카메라와 마이크가 없어요. 어르신은 보호자가 정한 별칭으로만 적고, 이름·주소·전화번호는 서버에 두지 않아요.',
          ),
        ]),
        _Section('보호자가 넣는 것', [
          _Item(AppIcons.mail, '이메일', '로그인할 때 써요. 다른 가족과 기관 담당자에게는 보이지 않아요.'),
          _Item(
            AppIcons.userRound,
            '이름과 연락처',
            '넣지 않아도 돼요. 이름은 함께 받는 가족과 담당자가 보고, 연락처는 담당자만 봐요.',
          ),
          _Item(
            AppIcons.mic,
            '녹음한 목소리',
            '어르신께 들려 드리는 데 써요. 가족 음성은 함께 받는 가족과 담당자가, 바로 보낸 음성은 가족만 들을 수 있어요.',
          ),
          _Item(
            AppIcons.clock,
            '생활 시간과 처리 기록',
            '주무시는 시간과 외출, 알림을 누가 언제 확인하고 끝냈는지 남아요.',
          ),
          _Item(
            AppIcons.send,
            '알림 받을 휴대폰',
            '이 휴대폰으로 알림을 보내는 데 써요. 별칭과 알림 내용이 구글의 알림 서비스를 거쳐 와요.',
          ),
        ]),
        _Section('기관과 운영팀이 넣는 것', [
          _Item(
            AppIcons.squarePen,
            '방문 결과',
            '담당자가 방문한 시각, 만난 사람, 까닭과 메모. 가족도 볼 수 있어요.',
          ),
          _Item(AppIcons.info, '특보 지역', '폭염·한파 특보를 보려고 "서울 동북권"처럼 넓은 지역만 적어요.'),
        ]),
        _Section('누가 볼 수 있나요', [
          _Item(
            AppIcons.users,
            '함께 받는 가족과 연결된 기관 담당자',
            '맡은 집의 움직임, 온도·습도, 알림과 처리 기록을 봐요. 다른 집의 가족은 볼 수 없어요.',
          ),
          _Item(
            AppIcons.settings,
            '안부등 운영팀',
            '서버를 관리하면서 기록을 볼 수 있고, 잘못 울리는 알림을 줄이는 데 써요.',
          ),
        ]),
        _Section('서버로 보내지 않는 것', [
          _Item(AppIcons.phone, '어르신 전화번호', '이 휴대폰에만 저장하고 전화를 걸 때만 써요.'),
          _Item(
            AppIcons.wifi,
            '집 와이파이 비밀번호',
            '어르신 댁 기기에만 보내고 이 휴대폰에는 남기지 않아요.',
          ),
          _Item(
            AppIcons.camera,
            '카메라 사진과 위치',
            '카메라는 기기의 QR을 읽을 때만 쓰고 사진을 남기지 않아요. 휴대폰의 위치는 모으지 않아요.',
          ),
        ]),
        _Section('얼마나 보관하나요', [
          _Item(
            AppIcons.hourglass,
            '시범 운영 동안 보관해요',
            '지금은 기록을 지우지 않아요. 보관 기간이 정해지면 여기에 적을게요.',
          ),
        ]),
      ],
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.items);

  final String title;
  final List<_Item> items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.s12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.s8,
      children: [
        Semantics(header: true, child: SectionLabel(title)),
        DividedCard(children: items),
      ],
    ),
  );
}

/// 아이콘 · 이름 · 설명. 화면 읽기는 이름과 설명을 한 번에 읽는다.
class _Item extends StatelessWidget {
  const _Item(this.icon, this.title, this.text);

  final AppIcons icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s12,
        children: [
          AppIcon(icon, size: AppIconSize.lg, color: AppColors.mutedForeground),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s4,
              children: [
                Text(title, style: AppText.body15.semibold),
                Text(text, style: AppText.body14.muted.paragraph),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
