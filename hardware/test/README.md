# 부품 점검 순서

한 단계가 통과해야 다음으로 간다. 전원 연결 전에 [../배선.md](../배선.md)의 "실물 대조"를 마친다.

**선을 꽂거나 뺄 때는 항상 USB를 먼저 뽑는다.** 앞 단계에서 연결한 부품은 그대로 둔다.

| 단계 | 새로 연결 | 통과 기준 |
|---|---|---|
| 01_upload | 없음 (ESP32 + 쉴드) | `업로드 성공` 숫자가 1초마다 올라감 |
| 02_button | 버튼 | 한 번 누를 때 1회씩, `통과` |
| 03_pir | PIR | 1분 예열 후 `통과`. 가만히 있으면 감지 없음 |
| 04_sht31 | SHT31 | 실내 온습도가 나오고 `통과`, 입김에 습도 상승 |
| 05_led_ring | LED 링 | 빨강→초록→파랑 순서, 16칸 모두 점등 (눈으로 판단) |
| 06_speaker | 앰프 + 스피커 | 세 음이 깨끗하게 들림 (귀로 판단) |

보조 코드: `07_modules`(버튼·PIR·SHT31 동시 점검), `08_ring_short`(간이 확인, 판정 근거로 쓰지 않음), `09_melody`(스피커 시연).

전부 통과하면 합친 펌웨어 [../firmware/anbu_light](../firmware/anbu_light/anbu_light.ino)를 올린다. 출력 형식은 코드 맨 위 주석에 있다.

## 실행 방법 (터미널, 프로젝트 폴더에서)

1. ESP32의 마이크로 USB와 Mac을 연결한다. 쉴드의 USB·DC 잭은 비워 둔다.
2. 포트 이름을 찾는다. `/dev/cu.usbserial-...` 같은 줄이다.

```bash
arduino-cli board list
```

3. 업로드한다. `PORT`는 위에서 찾은 이름, 폴더 이름은 단계에 맞게 바꾼다.

```bash
arduino-cli compile --fqbn esp32:esp32:esp32 --upload -p PORT hardware/test/01_upload
```

4. 출력을 본다. 끝낼 때는 Ctrl+C.

```bash
arduino-cli monitor -p PORT -c baudrate=115200
```

## 안 될 때

- 포트가 안 보임: 충전 전용 케이블일 수 있다. 다른 케이블로 바꾼다.
- `Connecting......`에서 실패: ESP32의 `Boot` 버튼을 누른 채 업로드하고, 쓰기가 시작되면 뗀다.
- 부품이 뜨겁거나 타는 냄새: **바로 USB를 뽑는다.**
