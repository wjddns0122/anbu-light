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
          _Item(
            AppIcons.bell,
            '버튼과 안부 확인',
            '버튼을 누른 시각, 기기가 안부를 여쭤본 시각과 대답하셨는지, 보낸 음성을 들으셨는지',
          ),
          _Item(AppIcons.wifi, '기기 연결', '기기가 켜진 시각과 마지막으로 소식을 보낸 시각'),
          _Item(
            AppIcons.shieldCheck,
            '모으지 않는 것',
            '기기에는 카메라와 마이크가 없어요. 어르신은 이름·주소 대신 별칭으로 적고, 전화번호는 서버에 두지 않아요.',
          ),
        ]),
        _Section('보호자가 넣는 것', [
          _Item(AppIcons.mail, '이메일', '로그인할 때 써요. 다른 가족과 기관 담당자에게는 보이지 않아요.'),
          _Item(
            AppIcons.userRound,
            '이름과 연락처',
            '넣지 않아도 돼요. 이름은 함께 받는 가족과 기관 담당자가 봐요. 연락처는 담당자가 급할 때 전화하려고 보고, 다른 가족에게는 보이지 않아요.',
          ),
          _Item(
            AppIcons.mic,
            '녹음한 목소리',
            '어르신께 들려 드리는 데 써요. 가족 음성은 함께 받는 가족과 기관 담당자가 들을 수 있어요. 바로 보낸 음성은 함께 받는 가족이 들을 수 있고, 담당자는 들을 수 없어요.',
          ),
          _Item(
            AppIcons.clock,
            '생활 시간',
            '주무시는 시간, 확인 시작, 외출과 이것을 누가 언제 바꿨는지 남아요.',
          ),
          _Item(
            AppIcons.circleCheck,
            '알림 처리 기록',
            '알림을 누가 언제 확인했고 어떤 이유(외출, 병원 등)로 닫았는지 남아요.',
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
            '담당자가 방문한 시각, 만난 사람, 이유와 메모. 가족도 볼 수 있어요.',
          ),
          _Item(AppIcons.info, '특보 지역', '폭염·한파 특보를 보려고 "서울 동북권"처럼 넓은 지역만 적어요.'),
        ]),
        _Section('누가 볼 수 있나요', [
          _Item(
            AppIcons.users,
            '함께 받는 가족, 연결된 기관 담당자',
            '연결된 집의 움직임, 온도·습도, 안부 확인, 기기 연결, 생활 시간, 알림과 처리 기록을 봐요. 연결되지 않은 집은 볼 수 없어요.',
          ),
          _Item(
            AppIcons.settings,
            '안부등 운영팀',
            '서버를 관리하므로 이메일, 연락처, 녹음까지 모두 볼 수 있어요. 잘못 울리는 알림을 줄이려고 기록을 내려받아 분석할 수도 있어요.',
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
            '보관 기간은 아직 정하지 않았어요',
            '정할 때까지 기록과 녹음은 지우지 않아요. 이름과 연락처는 내 정보에서 비우면 지워져요.',
          ),
          _Item(
            AppIcons.lock,
            '보관하는 곳',
            '서울에 있는 클라우드 서버(Supabase)에 보관해요. 가족 음성은 어르신 댁 기기에도 저장돼요.',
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
