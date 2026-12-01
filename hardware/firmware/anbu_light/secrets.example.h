// Wi-Fi와 서버 설정. 이 파일의 사본 secrets.h에만 실제 값을 적는다. secrets.h는 공유하지 않는다.
#pragma once
const char *WIFI_SSID = "여기에_WiFi_이름";      // ESP32는 2.4GHz만 된다
const char *WIFI_PASSWORD = "여기에_비밀번호";
const char *COLLECTOR_URL = "http://Mac_IP:8787/ingest";
const char *DEVICE_ID = "anbu-001";
const char *DEVICE_TOKEN = "무작위_긴_문자열";
