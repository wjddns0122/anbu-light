// 기상청 API허브 "특보현황"을 읽어 특보 목록으로 바꾸는 부분.
// 자료를 주는 곳을 바꾸면(예: 공공데이터포털 WthrWrnInfoService) 이 파일만 고친다. 밖에서는 fetchWarnings만 쓴다.
// 실제 응답은 아직 확인하지 못했다 (키를 받은 뒤 확인, software/backend/docs/B10_특보.md 8절).
// 그래서 예상한 형식이 아니면 모두 실패로 보고, "특보 없음"으로 바꾸지 않는다.

export type Warning = {
  region_code: string;
  kind: "heat" | "cold";
  level: "advisory" | "warning" | "critical";
  effective_at: string; // ISO 8601. 아직 발효되지 않은 특보도 있을 수 있다 (DB가 시각으로 거른다)
};

// 실패 이유. DB와 로그에 그대로 남으므로 정해 둔 문구만 쓴다. 주소(키가 들어 있다)나 응답 내용을 넣지 않는다.
export class WarningSourceError extends Error {}

const URL_BASE = "https://apihub.kma.go.kr/api/typ01/url/wrn_now_data.php";
// pg_net은 한 묶음의 요청이 모두 끝나야 다음 묶음을 보낸다. 보호자 푸시가 오래 밀리지 않게 짧게 둔다.
const TIMEOUT_MS = 8_000;
// 앞의 9개만 확인한다. 열 번째 ED_TM은 한글 문구이고 쉼표가 들어갈 수 있어 쓰지 않는다.
const FIELDS = ["REG_UP", "REG_UP_KO", "REG_ID", "REG_KO", "TM_FC", "TM_EF", "WRN", "LVL", "CMD"];
const KINDS: Record<string, Warning["kind"]> = { "폭염": "heat", "한파": "cold" };
const HANGUL = /^[가-힣]+$/;

export async function fetchWarnings(fetcher: typeof fetch, apiKey: string): Promise<Warning[]> {
  // fe=e: 발효시각 기준 (기본값 f는 발표시각 기준). tm을 비우면 지금이다. disp=0: 쉼표 텍스트.
  // help=1: 공개된 실제 응답에서 머리글이 확인된 값이다 (# 설명 줄이 함께 온다).
  const query = new URLSearchParams({ fe: "e", disp: "0", help: "1", authKey: apiKey });
  let bytes: ArrayBuffer;
  try {
    const res = await fetcher(`${URL_BASE}?${query}`, { signal: AbortSignal.timeout(TIMEOUT_MS) });
    if (!res.ok) {
      await res.body?.cancel();
      throw new WarningSourceError(httpReason(res.status));
    }
    bytes = await res.arrayBuffer();
  } catch (e) {
    if (e instanceof WarningSourceError) throw e;
    // 연결 오류의 메시지에는 주소가 들어 있을 수 있어 버린다.
    throw new WarningSourceError("기상청 응답 없음 (연결 오류나 시간 초과)");
  }
  return parseWarnings(decode(bytes));
}

function httpReason(status: number): string {
  if (status === 401) return "기상청 인증 실패 (HTTP 401, 키 확인)";
  if (status === 403) return "기상청 활용신청 없음 (HTTP 403)";
  return `기상청 오류 (HTTP ${status})`;
}

const badFormat = (detail: string) => new WarningSourceError(`알 수 없는 응답 형식 (${detail})`);

// EUC-KR로 알려져 있지만 UTF-8로 와도 읽는다. EUC-KR 한글은 올바른 UTF-8이 아니어서 먼저 UTF-8로 읽어 본다.
function decode(bytes: ArrayBuffer): string {
  for (const encoding of ["utf-8", "euc-kr"]) {
    try {
      return new TextDecoder(encoding, { fatal: true }).decode(bytes);
    } catch {
      // 다음 인코딩으로 읽는다.
    }
  }
  throw badFormat("글자 인코딩");
}

export function parseWarnings(text: string): Warning[] {
  const lines = text.split(/\r?\n/).map((l) => l.trim()).filter((l) => l !== "");
  if (!lines[0]?.startsWith("#START7777")) throw badFormat("시작 표시 없음");
  // 자료 행이 없을 때 진짜 "특보 없음"인지 머리글로 확인한다. 열 순서가 바뀐 것도 여기서 잡는다.
  // 이름 뒤에 폭을 맞추는 줄표가 붙을 수 있다 (예: REG_KO-------).
  const hasHeader = lines.some((l) => {
    const names = l.replace(/^#/, "").split(/[\s,]+/).filter((n) => n !== "").map((n) => n.replace(/-+$/, ""));
    return l.startsWith("#") && FIELDS.every((f, i) => names[i] === f);
  });
  if (!hasHeader) throw badFormat("머리글");
  return lines.filter((l) => !l.startsWith("#")).flatMap(parseRow);
}

function parseRow(line: string): Warning[] {
  if (!line.endsWith("=")) throw badFormat("행 끝 표시 없음");
  const columns = line.slice(0, -1).split(",").map((c) => c.trim());
  if (columns.length < FIELDS.length) throw badFormat("열 수");
  const [, , region, , , effective, wrn, lvl, cmd] = columns;

  // 종류가 한글이 아니면(코드 값, 깨진 글자) 폭염·한파를 놓칠 수 있으므로 실패로 본다.
  if (!HANGUL.test(wrn)) throw badFormat("특보 종류");
  const kind = KINDS[wrn];
  if (!kind) {
    // "폭염중대경보"처럼 모르는 표기는 버리지 않는다. 버리면 "특보 없음"으로 저장된다.
    if (/폭염|한파/.test(wrn)) throw badFormat("특보 종류");
    return []; // 호우·강풍·열대야 등
  }

  if (!/^L\d{7}$/.test(region)) throw badFormat("구역 코드");
  if (!HANGUL.test(cmd)) throw badFormat("발표 구분");
  const level = parseLevel(lvl);
  const effective_at = parseKst(effective);
  if (level === null || cmd.endsWith("해제")) return [];
  return [{ region_code: region, kind, level, effective_at }];
}

// 예비특보는 null. 모르는 단계는 실패로 본다.
function parseLevel(lvl: string): Warning["level"] | null {
  if (lvl.startsWith("예비")) return null;
  if (lvl.includes("중대")) return "critical"; // 정확한 글자는 미확인
  if (lvl.startsWith("주의")) return "advisory";
  if (lvl.startsWith("경보")) return "warning";
  throw badFormat("특보 단계");
}

// KST yyyymmddhhmi
function parseKst(value: string): string {
  const m = /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})$/.exec(value);
  const iso = m && `${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:00`;
  // 2월 30일처럼 없는 날짜는 Date가 다음 달로 넘기므로, 되돌려 써서 같은지 본다.
  const utc = iso ? new Date(`${iso}Z`) : null;
  if (!utc || isNaN(utc.getTime()) || !utc.toISOString().startsWith(iso!)) throw badFormat("발효시각");
  return `${iso}+09:00`;
}
