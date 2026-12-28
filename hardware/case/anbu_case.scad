// 안부등 케이스 — OpenSCAD 모델
//
// 기준: hardware/case/preview/index.html 의 치수표 기본값과 layout() 계산을 그대로 옮겼다.
//       (node로 미리보기 layout()을 돌려 위치값을 대조함)
// 좌표: X = 가로(오른쪽 +), Y = 깊이(앞 -, 뒤 +), Z = 높이(바닥 0).
//       미리보기(three.js) 좌표 (x, y, z) → 여기 (x, -z, y).
// 표시: [실측] 12.03 실측 · [참고] README 참고값 · [가정] 실측 전 가정
//       [정함] 팀 결정 · [제안] 이 파일에서 더한 것 (미리보기에 없던 고정부)
//
// STL 내보내기 (부품마다 출력 방향으로 눕혀서 나온다):
//   openscad -D 'part="body"' -o body.stl anbu_case.scad
//   part: body | lid | pod | diffuser | test_front | test_lid
// 한 번에: for p in body lid pod diffuser test_front test_lid; do
//            openscad -D "part=\"$p\"" -o stl/$p.stl anbu_case.scad; done
// 그림: part = "assembly" (조립), "plate" (출력물 한 벌 배치)

/* [보기] */
part = "assembly"; // [assembly, body, lid, pod, diffuser, test_front, test_lid, plate]
plan = "B";        // [A, B] A안은 W=132, D=97, H=131 로 바꿔야 맞는다 (미리보기 자동 계산 + 5)
xray = false;      // 본체·뚜껑 반투명
lift = 0;          // 조립 그림에서 뚜껑을 띄우는 높이 (mm)
show_lid = true;   // 뚜껑 보이기 (끄면 안쪽 배치가 보인다)
show_parts = true; // 안쪽 부품 모형 보이기

/* [케이스] */
W = 123;       // 가로 [가정] B안 최소 118 + 5
D = 102;       // 깊이 [가정] 97 + 5
H = 85;        // 높이, 뚜껑 포함 [가정] 80 + 5
t = 2.4;       // 벽 두께 [가정] 0.4 노즐 6줄
lidT = 3;      // 뚜껑 두께 [가정]
corner_r = 3;  // 바깥 모서리 둥글기 [제안]
fit_c = 0.3;   // 끼움 여유 [가정] 프린터마다 0.2~0.4, 시험편으로 확인

/* [부품 치수] */
ringOut = 45;   // LED 링 바깥 Ø [실측]
ringIn = 31.7;  // LED 링 안쪽 Ø [실측 필요]
pirW = 35;      // PIR 기판 긴 변 [실측]
pirH = 24;      // PIR 기판 짧은 변 [참고]
pirLens = 23;   // PIR 렌즈 Ø [참고]
shtW = 19;      // SHT31 기판 가로 [참고]
shtH = 16;      // SHT31 기판 세로 [참고]
btnCap = 60;    // 버튼 지름 [실측]
btnTotal = 65;  // 버튼 전체 높이 [실측]
btnDepth = 45;  // 그중 뚜껑 아래 길이 [실측 필요]
btnWire = 10;   // 버튼 아래 단자·선 여유 [가정]
btnHole = 30;   // 버튼 장착 구멍 Ø [실측 필요]
btnBody = 28;   // 버튼 몸통 Ø [실측 필요]
shieldW = 85;   // 확장 쉴드 긴 변 [실측]
shieldD = 55;   // 확장 쉴드 짧은 변 [실측]
stackH = 30;    // 쉴드+ESP32 높이, 받침 제외 [실측]
espW = 54;      // ESP32 DevKitC [확인함]
espD = 28;
ampW = 25;      // 앰프 MAX98357A [확인함]
ampD = 20;
spkW = 70;      // 스피커 [실측]
spkH = 35;
spkT = 18;      // 스피커 두께 [실측 필요]
usbW = 20;      // USB 출구 홈 [정함]
usbH = 12;

/* [Hidden] */
$fn = 64;
e = 0.01;

// ───────────── 배치 계산 (미리보기 layout()과 같은 식) ─────────────
isB = plan == "B";
Hb = H - lidT;                       // 본체 높이
ix0 = -W/2 + t;  ix1 = W/2 - t;      // 안쪽 (three 좌표)
iz0 = -D/2 + t;  iz1 = D/2 - t;
boss = 8 + 3;
side = isB ? 1 : -1;
win = ringOut/2 + 1;
ring = [side * (W/2 - 14 - win), Hb - 6 - win];                // [x, 높이]
pirHole = pirLens/2 + 0.5;
pirHalf = max(pirW/2, pirHole);
pir = [-side * (W/2 - t - boss - pirHalf), t + 6 + max(pirH/2, pirHole)];
sx = isB ? shieldD : shieldW;
sz = isB ? shieldW : shieldD;
S_x0 = isB ? ix1 - 10 - sx : ix0 + 10;
S_z0 = iz0 + (isB ? 4 : 10);
S_x1 = S_x0 + sx;  S_z1 = S_z0 + sz;
S_xc = (S_x0 + S_x1)/2;  S_zc = (S_z0 + S_z1)/2;
S_y = t + 5;                         // 쉴드 기판 밑면 (받침 5 mm)
hdr = max(2, stackH - 6.4);
shieldTop = S_y + stackH;
spk_wall = isB ? -1 : 1;             // -1 왼쪽 벽, 1 오른쪽 벽
spk_sy = isB ? spkW : spkH;          // 세로 길이
spk_sz = isB ? spkH : spkW;          // 깊이 방향 길이
spk_y = isB ? Hb - 4 - spkW/2 : Hb - 8 - spkH/2;
spk_z = iz0 + 9 + spk_sz/2;
amp = isB ? [ix0 + spkT + 3 + ampW/2, iz0 + 9 + ampD/2]
          : [S_x1 + 2 + ampW/2, iz0 + 10 + ampD/2];
amp_y = t + 4;
btn = isB
  ? [max(-W/2 + 2 + btnCap/2, ix0 + spkT + 2 + btnBody/2), min(0, iz1 - 16 - btnBody/2)]
  : [min(max(S_xc + 20, -W/2 + 2 + btnCap/2), W/2 - 2 - btnCap/2),
     min(max(S_zc + 10, -D/2 + 2 + btnCap/2), D/2 - 2 - btnCap/2)];
btnLow = Hb - btnDepth - btnWire;
vlen = max(10, min(28, sz - 12));
vent_c = [for (x = [S_x0 + 4 : 6 : S_x1 - 4])
  if (!(abs(x - btn[0]) < btnCap/2 + 3 && abs(S_zc - btn[1]) < btnCap/2 + vlen/2)
      && abs(x) <= W/2 - t - 3) x];
vents = [for (i = [0 : min(4, len(vent_c) - 1)]) vent_c[i]];
bx = W/2 - t - 4;  bz = D/2 - t - 4;
screws = [[-bx, -bz], [bx, -bz], [-bx, bz], [bx, bz]];         // [x, z(three)]
usb = [isB ? S_xc : S_x0 + 15, t + 2 + usbH/2];
pod_len = shtW + 15;
pod_h = max(shtH + 14, 30);
pod_d = 20;
pod_z = iz1 - 8 - pod_len/2;
pod_y0 = 10;  pod_y1 = pod_y0 + pod_h;
gz = spk_sz/2 - 4;  gy = spk_sy/2 - 4;
grille = [for (a = [-gz : 5 : gz + 0.01]) for (b = [-gy : 5 : gy + 0.01]) [spk_z + a, spk_y + b]];

// 고정부 치수 [제안]
ring_hole_r = ringOut/2 - 0.5;       // 앞에서 보이는 창 Ø44. 확산판이 이 턱에 걸린다
ring_tube_ri = ringOut/2 + fit_c;    // 링·확산판이 들어가는 통
ring_tube_ro = ring_tube_ri + 1.6;
ring_tube_d = 5;                     // 확산판 0.8 + LED 1.6 + 링 기판 1.6 + 여유
diff_t = 0.8;
pir_g0 = 3.0;  pir_g1 = 5.0;         // PIR 기판 홈 (벽 안쪽 면에서). 렌즈 받침 3 mm 뒤에 기판
pir_rail_d = 6.6;
spk_lip = 1.2;                       // 스피커 뒤를 잡는 턱 두께
lip_h = 3;  lip_w = 1.6;             // 뚜껑 안쪽 턱
yw = -D/2 + t;                       // 앞벽 안쪽 면 (SCAD Y)
pc = -W/2 - pod_d/2;                 // 포드 가운데 X

echo(ring = ring, pir = pir, shield = [S_x0, S_x1, S_z0, S_z1], spk = [spk_y, spk_z],
     amp = amp, btn = btn, btnLow = btnLow, vents = vents, usb = usb,
     pod = [pod_z, pod_y0, pod_y1], grilleN = len(grille), head = Hb - shieldTop);

// ───────────── 도우미 ─────────────
module rrect(w, d, r) offset(r) square([w - 2*r, d - 2*r], center = true);
module rbox(w, d, h, r) linear_extrude(h) rrect(w, d, r);
module box(x0, x1, y0, y1, z0, z1)
  translate([min(x0, x1), min(y0, y1), min(z0, z1)])
    cube([abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)]);
// 앞벽을 Y 방향으로 뚫는 원통
module front_cyl(x, zh, r, y0, len) translate([x, y0, zh]) rotate([-90, 0, 0]) cylinder(r = r, h = len);
// 옆벽을 X 방향으로 뚫는 원통
module side_hole(wall, y, zh, r)
  translate([wall < 0 ? -W/2 - 1 : W/2 - t - 1, y, zh]) rotate([0, 90, 0]) cylinder(r = r, h = t + 2, $fn = 24);
// 모서리 나사 기둥 단면: 원 + 벽 모서리까지 채움
module boss2d(s)
  hull() {
    translate([s[0], -s[1]]) circle(d = 8);
    translate([sign(s[0]) * (W/2 - t + 0.5) - 0.5, sign(-s[1]) * (D/2 - t + 0.5) - 0.5]) square(1);
  }
shield_posts = [for (p = [[S_x0 + 4, S_z0 + 4], [S_x1 - 4, S_z0 + 4], [S_x0 + 4, S_z1 - 4], [S_x1 - 4, S_z1 - 4]]) [p[0], -p[1]]];
amp_posts = [for (s = [-1, 1]) [amp[0] + s * (ampW/2 - 3), -amp[1]]];

// ───────────── 본체 (출력물 1) ─────────────
module ring_holder()
  translate([ring[0], yw - e, ring[1]]) rotate([-90, 0, 0])
    difference() {
      cylinder(r = ring_tube_ro, h = ring_tube_d + e);
      translate([0, 0, -1]) cylinder(r = ring_tube_ri, h = ring_tube_d + 2);
    }

// PIR 기판을 위에서 밀어 넣는 홈 레일 두 개. 홈 아래가 받침
module pir_rails()
  for (s = [-1, 1]) {
    ex = pir[0] + s * pirW/2;
    difference() {
      box(ex - s*1.5, ex + s*(fit_c + 1.6), yw - e, yw + pir_rail_d, t - e, pir[1] + pirH/2);
      box(ex - s*1.6, ex + s*fit_c, yw + pir_g0, yw + pir_g1, pir[1] - pirH/2, pir[1] + pirH/2 + 1);
    }
  }

// 스피커: 양 끝 레일이 가장자리 3 mm를 뒤에서 잡고, 아래는 받침
module spk_mount() {
  y0 = -spk_z - spk_sz/2;  y1 = -spk_z + spk_sz/2;
  zb = spk_y - spk_sy/2;   zt = spk_y + spk_sy/2;
  xw = -W/2 + t;  xb = xw + spkT + fit_c;
  floor_stand = zb - t < 12;
  mirror([spk_wall > 0 ? 1 : 0, 0, 0]) {
    for (s = [-1, 1]) {
      ye = s < 0 ? y0 : y1;
      difference() {
        box(xw - e, xb + spk_lip, ye + s*(fit_c + 1.6), ye - s*3, floor_stand ? t - e : zb - 8, zt);
        box(xw - 1, xb, ye + s*fit_c, ye - s*4, zb, zt + 1);
      }
    }
    if (floor_stand) box(xw - e, xb, y0 - fit_c, y1 + fit_c, t - e, zb);
    else hull() {   // 45° 받침이라 서포트 없이 출력된다
      box(xw - e, xw + 6, y0 - fit_c, y1 + fit_c, zb - 2, zb);
      box(xw - e, xw + e, y0 - fit_c, y1 + fit_c, zb - 8, zb);
    }
  }
}

module body() {
  difference() {
    union() {
      difference() {
        rbox(W, D, Hb, corner_r);
        translate([0, 0, t]) rbox(W - 2*t, D - 2*t, Hb, max(corner_r - t, 0.5));
      }
      for (s = screws) linear_extrude(Hb) boss2d(s);
      ring_holder();
      pir_rails();
      spk_mount();
      for (p = shield_posts) translate([p[0], p[1], t - e]) cylinder(d = 6, h = S_y - t + e, $fn = 32);
      for (p = amp_posts) translate([p[0], p[1], t - e]) cylinder(d = 5, h = amp_y - t + e, $fn = 32);
    }
    // 뚜껑 나사 M3 셀프태핑 [가정]
    for (s = screws) translate([s[0], -s[1], Hb - 12]) cylinder(d = 2.5, h = 13, $fn = 24);
    // 쉴드 받침 M3, 앰프 받침 M2 [가정: 장착 구멍 위치 실측 필요]
    for (p = shield_posts) translate([p[0], p[1], t]) cylinder(d = 2.5, h = S_y, $fn = 24);
    for (p = amp_posts) translate([p[0], p[1], t]) cylinder(d = 1.8, h = amp_y, $fn = 24);
    // 앞: LED 링 창, PIR 렌즈 구멍
    front_cyl(ring[0], ring[1], ring_hole_r, -D/2 - 1, t + 1 + e);
    front_cyl(pir[0], pir[1], pirHole, -D/2 - 1, t + 2);
    // 뒤: USB 출구 홈
    box(usb[0] - usbW/2, usb[0] + usbW/2, D/2 - t - 1, D/2 + 1, usb[1] - usbH/2, usb[1] + usbH/2);
    // 옆: 스피커 그릴, SHT31 선 구멍 (왼쪽 벽, 포드 안쪽)
    for (g = grille) side_hole(spk_wall, -g[0], g[1], 1.6);
    side_hole(-1, -pod_z, pod_y0 + pod_h/2, 4);
  }
}

// ───────────── 뚜껑 (출력물 2) ─────────────
module lid() {
  difference() {
    union() {
      translate([0, 0, Hb]) rbox(W, D, lidT, corner_r);
      translate([0, 0, Hb - lip_h]) difference() {      // 안쪽 턱: 뚜껑이 밀리지 않게 [제안]
        rbox(W - 2*t - 2*fit_c, D - 2*t - 2*fit_c, lip_h + e, 0.5);
        translate([0, 0, -1]) rbox(W - 2*t - 2*fit_c - 2*lip_w, D - 2*t - 2*fit_c - 2*lip_w, lip_h + 2, 0.5);
      }
    }
    for (s = screws) {
      translate([0, 0, Hb - lip_h - 1]) linear_extrude(lip_h + 1) offset(delta = 0.6) boss2d(s);
      translate([s[0], -s[1], Hb - 1]) cylinder(d = 3.4, h = lidT + 2, $fn = 24);
    }
    translate([btn[0], -btn[1], Hb - 1]) cylinder(d = btnHole, h = lidT + 2);
    for (x = vents) hull() for (s = [-1, 1])
      translate([x, -S_zc + s * (vlen/2 - 1.5), Hb - 1]) cylinder(d = 3, h = lidT + 2, $fn = 24);
  }
}

// ───────────── SHT31 통풍 포드 (출력물 3, 본체 왼쪽 벽 바깥에 붙임) ─────────────
module pod() {
  xo = -W/2 - pod_d;  yc = -pod_z;
  difference() {
    union() {
      difference() {
        box(xo, -W/2, yc - pod_len/2, yc + pod_len/2, pod_y0, pod_y1);
        box(xo + t, -W/2 + 1, yc - pod_len/2 + t, yc + pod_len/2 - t, pod_y0 + t, pod_y1 - t);
      }
      // SHT31 받침: 기판 양 끝을 홈에 세운다 [제안]
      for (s = [-1, 1]) difference() {
        box(xo + t - e, pc + 3, yc + s*(shtW/2 - 1), yc + s*(shtW/2 + 3), pod_y0 + t - e, pod_y0 + t + 5);
        box(pc - 0.9, pc + 0.9, yc + s*(shtW/2 - 1 - e), yc + s*(shtW/2 + fit_c), pod_y0 + t + 1, pod_y0 + t + 6);
      }
    }
    for (i = [-2 : 2])     // 바깥면 세로 슬롯
      box(xo - 1, xo + t + 1, yc + i*5.5 - 1.2, yc + i*5.5 + 1.2, pod_y0 + 5, pod_y1 - 5);
    for (i = [-1 : 1])     // 바닥 슬롯
      box(xo + 4, -W/2 - 4, yc + i*7 - 1.2, yc + i*7 + 1.2, pod_y0 - 1, pod_y0 + t + 1);
  }
}

// ───────────── 확산판 (출력물 4, 흰 PLA 0.8 mm) ─────────────
module diffuser() cylinder(r = ring_tube_ri - 0.2, h = diff_t, $fn = 96);

// ───────────── 맞춤 시험편 (먼저 얇게 출력해서 끼워 본다) ─────────────
module test_front_raw()
  intersection() {
    body();
    union() {
      box(ring[0] - ring_tube_ro - 4, ring[0] + ring_tube_ro + 4, -D/2 - 1, yw + ring_tube_d + 0.5,
          ring[1] - ring_tube_ro - 4, ring[1] + ring_tube_ro + 4);
      box(pir[0] - pirW/2 - 5, pir[0] + pirW/2 + 5, -D/2 - 1, yw + pir_rail_d + 0.5,
          t + e, pir[1] + pirH/2 + 4);
    }
  }
module test_lid_raw()
  intersection() {
    lid();
    translate([btn[0], -btn[1], Hb - 5]) cylinder(r = btnHole/2 + 12, h = lidT + 10);
  }

// ───────────── 출력 방향 ─────────────
module lid_print() translate([0, 0, Hb + lidT]) rotate([180, 0, 0]) lid();                  // 바깥(윗)면이 베드
module pod_print() translate([0, 0, W/2 + pod_d]) rotate([0, -90, 0]) translate([0, pod_z, 0]) pod();  // 바깥면이 베드
module test_front_print() translate([0, 0, D/2]) rotate([90, 0, 0]) test_front_raw();     // 앞면이 베드
module test_lid_print() translate([0, 0, Hb + lidT]) rotate([180, 0, 0]) test_lid_raw();

// ───────────── 부품 모형 (그림용, 출력하지 않음) ─────────────
module parts_model() {
  // ESP32 + 쉴드 (본체의 받침 기둥 위)
  color("#22303f") box(S_x0, S_x1, -S_z0, -S_z1, S_y, S_y + 1.6);
  ex = isB ? espD : espW;  ez = isB ? espW : espD;
  color("#15181c") box(S_xc - ex/2 + 1, S_xc + ex/2 - 1, -S_zc - ez/2 + 1, -S_zc + ez/2 - 1, S_y + 1.6, S_y + 1.6 + hdr);
  color("#1f2933") box(S_xc - ex/2, S_xc + ex/2, -S_zc - ez/2, -S_zc + ez/2, S_y + 1.6 + hdr, S_y + 3.2 + hdr);
  color("#b9bec5") translate([S_xc, -S_zc - (isB ? espW/2 - 12 : 0), S_y + 3.2 + hdr])
    cube([isB ? 20 : 18, isB ? 18 : 20, 3.2], center = false);
  jx = isB ? S_xc : S_x0 + 4;  jz = isB ? S_z0 + 4 : S_zc;
  color("#f2c230") box(jx - 1.3, jx + 1.3, -jz - 2.5, -jz + 2.5, S_y + 1.6, S_y + 7.6);
  // 앰프
  color("#2b5aa8") box(amp[0] - ampW/2, amp[0] + ampW/2, -amp[1] - ampD/2, -amp[1] + ampD/2, amp_y, amp_y + 1.6);
  // 스피커
  color("#3a3a3c") mirror([spk_wall > 0 ? 1 : 0, 0, 0])
    box(-W/2 + t, -W/2 + t + spkT, -spk_z - spk_sz/2, -spk_z + spk_sz/2, spk_y - spk_sy/2, spk_y + spk_sy/2);
  // LED 링 + 확산판
  pr = (ringOut/2 + ringIn/2) / 2;
  color("#86efac") front_cyl(ring[0], ring[1], ring_tube_ri - 0.2, yw, diff_t);   // 확산판 (초록 = 정상)
  for (i = [0 : 15]) color("#22c55e")
    translate([ring[0] + cos(i * 22.5) * pr - 2.5, yw + diff_t, ring[1] + sin(i * 22.5) * pr - 2.5]) cube([5, 1.4, 5]);
  color("#1b1b1b") front_cyl(ring[0], ring[1], ringOut/2, yw + diff_t + 1.4, 1.6);
  // PIR
  color("#2f6b3c") box(pir[0] - pirW/2, pir[0] + pirW/2, yw + 3.2, yw + 4.8, pir[1] - pirH/2, pir[1] + pirH/2);
  color("#223322") box(pir[0] - pirW/2 + 4, pir[0] + pirW/2 - 4, yw + 4.8, yw + 11, pir[1] - pirH/2 + 3, pir[1] + pirH/2 - 3);
  color("#fbfbf8") {
    box(pir[0] - pirLens/2 - 0.5, pir[0] + pirLens/2 + 0.5, yw + 0.1, yw + 3.1, pir[1] - pirLens/2 - 0.5, pir[1] + pirLens/2 + 0.5);
    translate([pir[0], yw, pir[1]]) intersection() {
      sphere(d = pirLens);
      translate([-pirLens, -2*pirLens, -pirLens]) cube([2*pirLens, 2*pirLens, 2*pirLens]);
    }
  }
  // SHT31 (포드 안)
  color("#2b5aa8") box(pc - 0.8, pc + 0.8, -pod_z - shtW/2, -pod_z + shtW/2, pod_y0 + t + 1, pod_y0 + t + 1 + shtH);
}

module button_model() {
  above = max(6, btnTotal - btnDepth);
  bez = min(5, above / 3);
  swH = min(12, btnDepth / 3);
  bl = max(4, btnDepth - swH);
  translate([btn[0], -btn[1], 0]) {
    color("#222222") translate([0, 0, Hb + lidT]) cylinder(d = btnCap, h = bez);
    color("#2f6fd6") translate([0, 0, Hb + lidT + bez]) {
      cylinder(r1 = btnCap/2 - 5, r2 = btnCap/2 - 6, h = above - bez - 4);
      translate([0, 0, above - bez - 4]) scale([1, 1, 0.18]) sphere(r = btnCap/2 - 6);
    }
    color("#6b7078") translate([0, 0, Hb - bl]) cylinder(d = btnBody, h = bl);
    color("#111111") translate([-8, -7, Hb - bl - swH]) cube([16, 14, swH]);
  }
}

// ───────────── 장면 ─────────────
case_a = xray ? 0.22 : 1;
module assembly() {
  color("#e9e4da", case_a) body();
  color("#e1dbcf", case_a) pod();
  if (show_lid) translate([0, 0, lift]) {
    color("#dcd4c6", case_a) lid();
    button_model();
  }
  if (show_parts) parts_model();
}

module plate() color("#e9e4da") {
  body();
  translate([W + 20, 0, 0]) lid_print();
  translate([-W/2 - 40, -25, 0]) pod_print();
  translate([-W/2 - 40, 30, 0]) diffuser();
}

if (part == "assembly") assembly();
else if (part == "body") body();
else if (part == "lid") lid_print();
else if (part == "pod") pod_print();
else if (part == "diffuser") diffuser();
else if (part == "test_front") test_front_print();
else if (part == "test_lid") test_lid_print();
else if (part == "plate") plate();