/// Riverpod은 실패한 provider를 약 40초 동안 다시 부르고, 그동안 받아 둔 화면 대신
/// 로딩을 보인다. 서버 화면은 1분마다 다시 읽으므로 자동 재시도를 끈다.
Duration? noRetry(int retryCount, Object error) => null;
