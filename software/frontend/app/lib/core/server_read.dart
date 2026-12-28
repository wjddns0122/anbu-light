/// Riverpod은 실패한 provider를 약 40초 동안 다시 부르고, 그동안 받아 둔 화면 대신
/// 로딩을 보인다. 서버 화면은 1분마다 다시 읽고, 잠깐 끊긴 통신은 Supabase가
/// 요청 안에서 다시 시도하므로 여기서는 자동 재시도를 끈다.
Duration? noRetry(int retryCount, Object error) => null;

/// 서버의 대답을 기다리는 시간. 와이파이는 잡혔는데 인터넷이 안 되면 요청이 끝나지 않아,
/// 옛 화면이 안내 없이 남거나 처리 버튼이 계속 눌리지 않는다. 다시 읽는 간격(1분)보다 짧아야 한다.
const serverTimeout = Duration(seconds: 20);
