// Wi-Fi와 서버 설정. 이 파일의 사본 secrets.h에만 실제 값을 적는다. secrets.h는 공유하지 않는다.
// Wi-Fi는 기기 설정 페이지(wifi_setup.h)에서 저장한 값을 먼저 쓰고, 저장한 값이 없을 때만 아래 값을 쓴다 (책상 시험용).
// 아래 Wi-Fi 값을 그대로 두면 처음 켤 때 바로 설정 모드(링 보라)가 된다.
#pragma once
const char *WIFI_SSID = "여기에_WiFi_이름";      // ESP32는 2.4GHz만 된다
const char *WIFI_PASSWORD = "여기에_비밀번호";
const char *COLLECTOR_URL = "http://Mac_IP:8787/ingest";
const char *DEVICE_ID = "anbu-001";
const char *DEVICE_TOKEN = "무작위_긴_문자열";
