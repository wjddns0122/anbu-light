// Wi-Fi 연결과 설정 모드 (H8, PRD D4·S6).
//
// 연결: 설정 페이지에서 저장한 집 Wi-Fi(기기 안 NVS)를 쓴다. 저장값이 없으면 secrets.h 값을 쓴다 (책상 시험용).
//   넘겨주기 초기화(wifiForget) 뒤에는 secrets.h 값도 쓰지 않는다. 새 값을 저장할 때까지 설정 모드다.
//
// 설정 모드: 기기가 비밀번호 없는 임시 Wi-Fi "AnbuLight-<기기 ID>"를 띄우고 링을 보라색으로 켠다.
//   휴대폰으로 그 Wi-Fi에 접속하면 설정 페이지가 뜬다 (안 뜨면 브라우저에서 http://192.168.4.1).
//   집 Wi-Fi를 고르고 비밀번호를 넣으면 기기가 먼저 붙어 보고, 붙었을 때만 저장한다. 틀리면 이전 값을 그대로 둔다.
//   붙으면 잠시 뒤 임시 Wi-Fi를 끄고 링이 초록으로 돌아간다. 휴대폰 화면은 그 전에 끊길 수 있다.
//
// 설정 모드로 들어가는 경우
//   1. 쓸 Wi-Fi 값이 없다 (저장값도 secrets.h 값도 없음, 또는 넘겨주기 초기화 직후)
//   2. 켠 뒤 60초 동안 한 번도 붙지 못했다 (공유기 비밀번호가 바뀌었거나 다른 집으로 옮김)
//   3. 시험 명령 w (TEST_MODE에서만)
//   켜져 있는 동안 연결이 끊기는 것만으로는 들어가지 않는다. 공유기가 재시작할 때마다 임시 Wi-Fi가 열리지 않게 하려는 것이고,
//   끊김은 서버의 연결 끊김 판정(S5)이 알린다. 바꾸려면 전원을 뺐다 꽂고 1분 기다린다.
//   버튼을 길게 눌러 들어가는 방법은 두지 않았다. 정전 직후 비상 버튼을 누르고 있는 경우와 겹치면 비상이 묻힌다.
//   다른 집에 줄 때는 넘겨주기 초기화(켠 뒤 1분 안에 짧게 10번, anbu_light.ino)로 저장값을 지우면 1번으로 들어간다.
//   길게 누르면 그대로 비상이고, 그 부팅에서는 넘겨주기를 더 받지 않는다.
//
// 설정 모드에서도 버튼·센서·알림 판정은 그대로 돈다. 기록은 붙은 뒤 보낸다.
// 설정 모드에서는 휴대폰이 붙어 있지 않을 때만 1분마다 저장값으로 다시 붙어 본다 (정전 뒤 공유기가 늦게 켜진 경우).
//
// 보호자 앱(A6)은 이 페이지 대신 아래 API를 쓴다 (fw 0.8.0). 앱이 임시 Wi-Fi에 직접 붙어(Android WifiNetworkSpecifier) 부른다.
//   GET  /api/info      {"device_id","fw","state","reason"}
//   GET  /api/networks  {"scanning":bool,"networks":[{"ssid","rssi","open"}]}  센 순서, 이름 겹침 없음, 20개까지. ?rescan=1이면 새로 찾는다
//   POST /api/wifi      폼(ssid, pass) → 202 {"state":"trying"} / 400 {"error":"invalid_ssid"|"invalid_password"} / 409 {"error":"busy"}
//   GET  /api/status    {"state":"idle"|"trying"|"ok"|"fail","reason":끊긴 이유(실패일 때만)}
//   ok가 되면 WIFI_DONE_KEEP_MS 뒤 임시 Wi-Fi를 끈다. fail이면 설정 모드에 그대로 있어 다시 보낼 수 있다.
//   페이지(/, /save, /status)는 앱이 안 될 때(Android 10 미만 등) 쓰는 예비 경로로 그대로 둔다.
//
// 비밀번호는 시리얼·페이지·API에 다시 보여 주지 않는다. 집 Wi-Fi 이름도 시리얼에 찍지 않는다 (집을 짐작할 수 있음).
// 임시 Wi-Fi에 비밀번호가 없어 근처 사람이 다른 Wi-Fi를 넣을 수는 있다. 서버 전송은 인증서로 확인하므로 기록을 빼 가지는 못하고,
// 연결이 끊기면 S5가 알린다.
#pragma once
#include <DNSServer.h>
#include <Preferences.h>
#include <WebServer.h>
#include <WiFi.h>
#include "secrets.h"
#include "version.h"

enum WifiSetupReason : uint8_t { SETUP_NONE = 0, SETUP_NO_CREDS = 1, SETUP_MANUAL = 2, SETUP_FALLBACK = 3 };
enum WifiEvent : uint8_t { WIFI_EV_NONE, WIFI_EV_SETUP_ON, WIFI_EV_SETUP_OFF, WIFI_EV_SAVED, WIFI_EV_TRY_FAILED };

const uint32_t WIFI_FALLBACK_MS = 60000;              // 켠 뒤 이만큼 못 붙으면 설정 모드
const uint32_t WIFI_TRY_NEW_MS = 20000;               // 페이지에서 받은 값으로 붙어 보는 시간
const uint32_t WIFI_TRY_SAVED_MS = 15000;             // 설정 모드에서 저장값으로 붙어 보는 시간
const uint32_t WIFI_RETRY_SAVED_MS = 60000;           // 저장값 다시 시도 간격
const uint32_t WIFI_MANUAL_QUIET_MS = 10UL * 60 * 1000;  // 직접 연 설정 모드는 이 동안 저장값으로 돌아가지 않는다
const uint32_t WIFI_DONE_KEEP_MS = 10000;             // 새 값으로 붙은 뒤 성공 화면을 보여 줄 시간

static Preferences wifiPrefs;
static WebServer setupWeb(80);
static DNSServer setupDns;
static String wifiSsid, wifiPass;  // 지금 쓰는 값
static bool wifiHaveCreds = false;
static bool wifiEverConnected = false;
static uint32_t wifiStartedAt = 0;

static bool setupOn = false;
static bool setupHandlersReady = false;
static WifiSetupReason setupReason = SETUP_NONE;
static String trySsid, tryPass;
static bool tryingNew = false;    // 페이지에서 받은 값으로 시도 중
static bool tryingSaved = false;  // 저장값으로 다시 시도 중
static uint32_t tryAt = 0;
static int8_t tryResult = 0;      // 1 성공, -1 실패 (페이지·API 표시용)
static uint8_t tryFailReason = 0; // 실패했을 때의 끊긴 이유 (API 표시용)
static uint32_t retrySavedAt = 0;
static uint32_t setupCloseAt = 0;

static volatile uint8_t wifiLastReason = 0;  // 마지막으로 끊긴 이유 (ESP-IDF wifi_err_reason_t: 15·202 비밀번호, 201 못 찾음)

static WifiEvent wifiEvents[4];
static uint8_t wifiEventCount = 0;

static void wifiQueue(WifiEvent e) {
  if (wifiEventCount < 4) wifiEvents[wifiEventCount++] = e;
}

static bool placeholder(const char *s) { return s == nullptr || s[0] == '\0' || String(s).startsWith("여기에"); }

static void wifiLoadCreds() {
  wifiPrefs.begin("wifi", true);
  wifiSsid = wifiPrefs.getString("ssid", "");
  wifiPass = wifiPrefs.getString("pass", "");
  bool forgot = wifiPrefs.isKey("forgot");  // 넘겨주기 초기화 뒤에는 secrets.h 값도 쓰지 않는다
  wifiPrefs.end();
  if (wifiSsid.length() == 0 && !forgot && !placeholder(WIFI_SSID)) {
    wifiSsid = WIFI_SSID;
    wifiPass = WIFI_PASSWORD;
  }
  wifiHaveCreds = wifiSsid.length() > 0;
}

static void wifiSaveCreds(const String &ssid, const String &pass) {
  wifiPrefs.begin("wifi", false);
  wifiPrefs.putString("ssid", ssid);
  wifiPrefs.putString("pass", pass);
  wifiPrefs.remove("forgot");
  wifiPrefs.end();
  wifiSsid = ssid;
  wifiPass = pass;
  wifiHaveCreds = true;
}

// 넘겨주기 초기화 (anbu_light.ino): 저장한 집 Wi-Fi를 지우고, secrets.h 값으로도 붙지 않게 표시한다.
// 다시 켜면 쓸 값이 없어 설정 모드로 들어간다. 새 값을 저장하면 표시도 지운다.
void wifiForget() {
  wifiPrefs.begin("wifi", false);
  wifiPrefs.clear();
  wifiPrefs.putBool("forgot", true);
  wifiPrefs.end();
  wifiSsid = "";
  wifiPass = "";
  wifiHaveCreds = false;
}

String wifiSetupName() { return String("AnbuLight-") + DEVICE_ID; }

static void lowPower() { WiFi.setTxPower(WIFI_POWER_8_5dBm); }  // USB 전원에서 전압이 떨어지지 않게 (uplink.h 기록 참고)

// ---- 설정 페이지 ----
static String htmlEscape(const String &s) {
  String o;
  o.reserve(s.length() + 8);
  for (size_t i = 0; i < s.length(); i++) {
    char c = s[i];
    switch (c) {
      case '&': o += "&amp;"; break;
      case '<': o += "&lt;"; break;
      case '>': o += "&gt;"; break;
      case '"': o += "&quot;"; break;
      case '\'': o += "&#39;"; break;
      default: o += c;
    }
  }
  return o;
}

static String pageHead(int refreshSec = 0) {
  String h = F("<!doctype html><html lang=\"ko\"><head><meta charset=\"utf-8\">"
               "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">");
  if (refreshSec > 0) h += "<meta http-equiv=\"refresh\" content=\"" + String(refreshSec) + ";url=/status\">";
  h += F("<title>안부등 와이파이 설정</title><style>"
         "body{font-family:sans-serif;font-size:20px;line-height:1.5;margin:24px auto;padding:0 16px;max-width:480px}"
         "label{display:block;margin-top:16px}"
         "input,select,button{font-size:20px;width:100%;padding:12px;margin-top:6px;box-sizing:border-box}"
         "button{background:#1a7f37;color:#fff;border:0;border-radius:8px;margin-top:24px}"
         ".n{color:#555;font-size:16px}.e{color:#b00020}"
         "</style></head><body><h1>안부등 와이파이 설정</h1>");
  h += "<p class=\"n\">기기: " + htmlEscape(DEVICE_ID) + "</p>";
  return h;
}

static void sendPage(const String &body, int refreshSec = 0) {
  setupWeb.sendHeader("Cache-Control", "no-store");
  setupWeb.send(200, "text/html; charset=utf-8", pageHead(refreshSec) + body + "</body></html>");
}

static void redirectTo(const char *path) {
  setupWeb.sendHeader("Location", String("http://192.168.4.1") + path);
  setupWeb.send(302, "text/plain", "");
}

static void handleRoot() {
  if (tryingNew) return redirectTo("/status");
  String b;
  int n = WiFi.scanComplete();
  if (n == WIFI_SCAN_FAILED && !tryingSaved) WiFi.scanNetworks(true);
  b += F("<form method=\"post\" action=\"/save\"><label>집 와이파이</label><select name=\"pick\">");
  int shown = 0;
  for (int i = 0; i < n && shown < 20; i++) {
    String s = WiFi.SSID(i);
    if (s.length() == 0) continue;
    bool dup = false;
    for (int j = 0; j < i && !dup; j++) dup = WiFi.SSID(j) == s;
    if (dup) continue;
    String e = htmlEscape(s);
    b += "<option value=\"" + e + "\">" + e;
    if (WiFi.encryptionType(i) == WIFI_AUTH_OPEN) b += " (비밀번호 없음)";
    b += "</option>";
    shown++;
  }
  b += F("<option value=\"\">목록에 없음 (아래에 직접 입력)</option></select>");
  if (n < 0) b += F("<p class=\"n\">주변 와이파이를 찾는 중이에요. 잠시 뒤 새로 고침을 눌러 주세요.</p>");
  b += F("<label>직접 입력 (목록에 없을 때만)</label><input name=\"ssid\" maxlength=\"32\" autocomplete=\"off\""
         " autocapitalize=\"none\"><label>비밀번호</label><input name=\"pass\" type=\"password\" maxlength=\"63\""
         " autocomplete=\"off\"><button type=\"submit\">연결하기</button></form>"
         "<p class=\"n\">2.4GHz 와이파이만 연결돼요. 이름 끝에 5G가 붙은 것은 고르지 마세요.</p>"
         "<p><a href=\"/rescan\">목록 새로 고침</a></p>");
  sendPage(b);
}

static void handleRescan() {
  if (!tryingNew && !tryingSaved) {
    WiFi.scanDelete();
    WiFi.scanNetworks(true);
  }
  redirectTo("/");
}

enum TryStart : uint8_t { TRY_STARTED, TRY_BAD_SSID, TRY_BAD_PASS, TRY_BUSY };

// 받은 값으로 붙어 보기 시작한다. 페이지(/save)와 API(/api/wifi)가 같이 쓴다.
static TryStart startTry(const String &ssid, const String &pass) {
  if (ssid.length() == 0 || ssid.length() > 32) return TRY_BAD_SSID;
  if (pass.length() > 0 && (pass.length() < 8 || pass.length() > 63)) return TRY_BAD_PASS;
  if (tryingNew) return TRY_BUSY;
  WiFi.scanDelete();
  tryingSaved = false;
  wifiLastReason = 0;
  Serial.printf("wifi try start scan=%d status=%d\n", WiFi.scanComplete(), (int)WiFi.status());
  trySsid = ssid;
  tryPass = pass;
  tryingNew = true;
  tryResult = 0;
  tryFailReason = 0;
  tryAt = millis();
  WiFi.disconnect();
  WiFi.setAutoReconnect(true);  // 시도하는 동안만 끊겨도 다시 붙어 본다
  WiFi.begin(trySsid.c_str(), tryPass.c_str());
  lowPower();
  return TRY_STARTED;
}

static void handleSave() {
  String ssid = setupWeb.arg("ssid");
  ssid.trim();
  if (ssid.length() == 0) ssid = setupWeb.arg("pick");
  TryStart r = startTry(ssid, setupWeb.arg("pass"));
  if (r == TRY_BAD_SSID || r == TRY_BAD_PASS) {
    String err = r == TRY_BAD_SSID ? "와이파이를 고르거나 이름을 입력해 주세요." : "비밀번호는 8~63자예요.";
    sendPage("<p class=\"e\">" + err + "</p><p><a href=\"/\">다시 입력</a></p>");
    return;
  }
  if (r == TRY_BUSY) return redirectTo("/status");
  setupWeb.sendHeader("Location", "/status");
  setupWeb.send(303, "text/plain", "");
}

static void handleStatus() {
  if (tryingNew) {
    sendPage(F("<p>연결하는 중이에요. 20초쯤 걸려요.</p><p class=\"n\">이 화면이 멈추거나 끊기면 기기 불빛을 보세요. "
               "초록이면 끝, 보라면 다시 접속해 주세요.</p>"),
             3);
  } else if (tryResult == 1) {
    sendPage(F("<p><b>연결됐어요.</b></p><p>곧 이 임시 와이파이가 꺼지고 기기 불빛이 초록으로 바뀌어요. 창을 닫아도 돼요.</p>"));
  } else if (tryResult == -1) {
    sendPage(F("<p class=\"e\">연결하지 못했어요.</p><p>와이파이 이름과 비밀번호를 확인해 주세요. "
               "공유기와 너무 멀면 기기를 가까이 옮겨 주세요.</p><p><a href=\"/\">다시 입력</a></p>"));
  } else {
    redirectTo("/");
  }
}

// ---- 앱용 API (JSON) ----
static String jsonEscape(const String &s) {
  String o;
  o.reserve(s.length() + 8);
  for (size_t i = 0; i < s.length(); i++) {
    uint8_t c = (uint8_t)s[i];
    if (c == '"' || c == '\\') {
      o += '\\';
      o += (char)c;
    } else if (c < 0x20) {
      char b[8];
      snprintf(b, sizeof(b), "\\u%04x", c);
      o += b;
    } else {
      o += (char)c;
    }
  }
  return o;
}

static void sendJson(int code, const String &body) {
  setupWeb.sendHeader("Cache-Control", "no-store");
  setupWeb.send(code, "application/json; charset=utf-8", body);
}

static String tryStateJson() {
  const char *st = tryingNew ? "trying" : tryResult == 1 ? "ok" : tryResult == -1 ? "fail" : "idle";
  return String("\"state\":\"") + st + "\",\"reason\":" + String(tryResult == -1 ? tryFailReason : 0);
}

static void apiInfo() {
  sendJson(200, String("{\"device_id\":\"") + jsonEscape(DEVICE_ID) + "\",\"fw\":\"" FW_VERSION "\"," + tryStateJson() + "}");
}

static void apiStatus() { sendJson(200, "{" + tryStateJson() + "}"); }

static void apiNetworks() {
  bool busy = tryingNew || tryingSaved;  // 붙어 보는 동안에는 찾지 않는다
  if (!busy && setupWeb.hasArg("rescan")) {
    WiFi.scanDelete();
    WiFi.scanNetworks(true);
  }
  int n = WiFi.scanComplete();
  if (n == WIFI_SCAN_FAILED && !busy) {
    WiFi.scanNetworks(true);
    n = WIFI_SCAN_RUNNING;
  }
  // 센 순서로 고르고 같은 이름은 가장 센 것 하나만 둔다
  const int MAX_SCAN = 40;
  int order[MAX_SCAN];
  int count = 0;
  for (int i = 0; i < n && count < MAX_SCAN; i++) {
    if (WiFi.SSID(i).length() == 0) continue;  // 숨긴 와이파이
    int j = count++;
    while (j > 0 && WiFi.RSSI(order[j - 1]) < WiFi.RSSI(i)) {
      order[j] = order[j - 1];
      j--;
    }
    order[j] = i;
  }
  String b = "{\"scanning\":";
  b += (n == WIFI_SCAN_RUNNING || tryingSaved) ? "true" : "false";
  b += ",\"networks\":[";
  int shown = 0;
  for (int k = 0; k < count && shown < 20; k++) {
    String s = WiFi.SSID(order[k]);
    bool dup = false;
    for (int m = 0; m < k && !dup; m++) dup = WiFi.SSID(order[m]) == s;
    if (dup) continue;
    if (shown++ > 0) b += ',';
    b += "{\"ssid\":\"" + jsonEscape(s) + "\",\"rssi\":" + String(WiFi.RSSI(order[k])) +
         ",\"open\":" + (WiFi.encryptionType(order[k]) == WIFI_AUTH_OPEN ? "true" : "false") + "}";
  }
  b += "]}";
  sendJson(200, b);
}

static void apiWifi() {
  TryStart r = startTry(setupWeb.arg("ssid"), setupWeb.arg("pass"));
  if (r == TRY_BAD_SSID) return sendJson(400, "{\"error\":\"invalid_ssid\"}");
  if (r == TRY_BAD_PASS) return sendJson(400, "{\"error\":\"invalid_password\"}");
  if (r == TRY_BUSY) return sendJson(409, "{\"error\":\"busy\"}");
  sendJson(202, "{\"state\":\"trying\"}");
}

// 휴대폰의 인터넷 확인 요청(generate_204, hotspot-detect 등)을 모두 설정 페이지로 돌려 자동으로 뜨게 한다.
static void handleOther() { redirectTo("/"); }

static void setupHandlers() {
  if (setupHandlersReady) return;
  setupWeb.on("/", HTTP_GET, handleRoot);
  setupWeb.on("/rescan", HTTP_GET, handleRescan);
  setupWeb.on("/save", HTTP_POST, handleSave);
  setupWeb.on("/status", HTTP_GET, handleStatus);
  setupWeb.on("/api/info", HTTP_GET, apiInfo);
  setupWeb.on("/api/networks", HTTP_GET, apiNetworks);
  setupWeb.on("/api/wifi", HTTP_POST, apiWifi);
  setupWeb.on("/api/status", HTTP_GET, apiStatus);
  setupWeb.onNotFound(handleOther);
  setupHandlersReady = true;
}

// ---- 모드 전환 ----
static void enterSetup(WifiSetupReason reason) {
  if (setupOn) return;
  setupOn = true;
  setupReason = reason;
  tryingNew = tryingSaved = false;
  tryResult = 0;
  setupCloseAt = 0;
  WiFi.setAutoReconnect(false);  // 저장값으로 계속 붙으려 하면 임시 Wi-Fi가 자주 끊긴다
  WiFi.disconnect();
  WiFi.mode(WIFI_AP_STA);
  WiFi.softAPConfig(IPAddress(192, 168, 4, 1), IPAddress(192, 168, 4, 1), IPAddress(255, 255, 255, 0));
  WiFi.softAP(wifiSetupName().c_str());
  lowPower();
  setupDns.setErrorReplyCode(DNSReplyCode::NoError);
  setupDns.start(53, "*", WiFi.softAPIP());
  setupHandlers();
  setupWeb.begin();
  WiFi.scanNetworks(true);
  retrySavedAt = millis() + (reason == SETUP_MANUAL ? WIFI_MANUAL_QUIET_MS : WIFI_RETRY_SAVED_MS);
  wifiQueue(WIFI_EV_SETUP_ON);
}

static void leaveSetup() {
  setupWeb.stop();
  setupDns.stop();
  WiFi.scanDelete();
  WiFi.softAPdisconnect(true);
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  lowPower();
  setupOn = false;
  setupReason = SETUP_NONE;
  tryingNew = tryingSaved = false;
  setupCloseAt = 0;
  wifiQueue(WIFI_EV_SETUP_OFF);
}

// ---- 바깥에서 부르는 것 ----
void wifiBegin() {
  WiFi.persistent(false);  // 시도한 값이 ESP 내부 저장소에 남지 않게. 저장은 wifiSaveCreds만 한다.
  WiFi.onEvent([](WiFiEvent_t, WiFiEventInfo_t info) { wifiLastReason = info.wifi_sta_disconnected.reason; },
               ARDUINO_EVENT_WIFI_STA_DISCONNECTED);
  wifiLoadCreds();
  wifiStartedAt = millis();
  if (!wifiHaveCreds) {
    enterSetup(SETUP_NO_CREDS);
    return;
  }
  WiFi.mode(WIFI_STA);
  lowPower();
  WiFi.setAutoReconnect(true);
  WiFi.begin(wifiSsid.c_str(), wifiPass.c_str());
  lowPower();
}

void wifiStartSetup() { enterSetup(SETUP_MANUAL); }
bool wifiSetupActive() { return setupOn; }
int wifiSetupReason() { return setupReason; }
int wifiFailReason() { return wifiLastReason; }

// loop에서 계속 부른다. 생긴 일을 하나씩 돌려준다 (없으면 WIFI_EV_NONE).
WifiEvent wifiTick() {
  // 페이지 요청을 먼저 처리한 뒤 시각을 읽는다. 반대로 하면 handleSave가 정한 tryAt이 now보다 늦어
  // now - tryAt이 음수(부호 없는 수라 아주 큰 값)가 되고, 시도가 바로 실패 처리된다 (2026.12.24 실기 시험에서 발견).
  if (setupOn) {
    setupDns.processNextRequest();
    setupWeb.handleClient();
  }
  bool connected = WiFi.status() == WL_CONNECTED;
  if (connected) wifiEverConnected = true;
  uint32_t now = millis();
  if (setupOn) {
    if (tryingNew) {
      if (connected) {
        wifiSaveCreds(trySsid, tryPass);
        tryPass = "";
        tryingNew = false;
        tryResult = 1;
        setupCloseAt = now + WIFI_DONE_KEEP_MS;
        if (setupCloseAt == 0) setupCloseAt = 1;
        wifiQueue(WIFI_EV_SAVED);
      } else if (now - tryAt >= WIFI_TRY_NEW_MS) {
        Serial.printf("wifi try failed reason=%u status=%d\n", wifiLastReason, (int)WiFi.status());
        tryPass = "";
        tryingNew = false;
        tryResult = -1;
        tryFailReason = wifiLastReason;
        WiFi.setAutoReconnect(false);
        WiFi.disconnect();
        retrySavedAt = now + WIFI_RETRY_SAVED_MS;
        wifiQueue(WIFI_EV_TRY_FAILED);
      }
    } else if (tryingSaved) {
      if (connected) {
        leaveSetup();
      } else if (now - tryAt >= WIFI_TRY_SAVED_MS) {
        tryingSaved = false;
        WiFi.disconnect();
        retrySavedAt = now + WIFI_RETRY_SAVED_MS;
      }
    } else if (setupCloseAt != 0) {
      if ((int32_t)(now - setupCloseAt) >= 0) leaveSetup();
    } else if (wifiHaveCreds && (int32_t)(now - retrySavedAt) >= 0 && WiFi.softAPgetStationNum() == 0) {
      WiFi.scanDelete();
      tryingSaved = true;
      tryAt = now;
      WiFi.begin(wifiSsid.c_str(), wifiPass.c_str());
      lowPower();
    }
  } else if (!wifiEverConnected && wifiHaveCreds && now - wifiStartedAt >= WIFI_FALLBACK_MS) {
    enterSetup(SETUP_FALLBACK);
  }

  if (wifiEventCount == 0) return WIFI_EV_NONE;
  WifiEvent e = wifiEvents[0];
  for (uint8_t i = 1; i < wifiEventCount; i++) wifiEvents[i - 1] = wifiEvents[i];
  wifiEventCount--;
  return e;
}
