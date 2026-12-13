import { maFile } from './SteamUtils';
import { SteamAuth } from './SteamAuth';
import { otpType, TokenConfig } from './TokenConfig';
import { base32Decode } from './TokenUtils';
import { nowUnixSeconds } from './CommonUtils';

const BASE64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/**
 * 纯 ArkTS base64 编码。
 *
 * 不用 `util.Base64Helper`：该 API 在 LocalUnit / Previewer 运行时下会**静默返回空串**
 * （见 Base64Util 测试注释），会让导出的 shared_secret 变成空值且难以发现。
 */
export function base64EncodeBytes(bytes: Uint8Array): string {
  let out: string = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const has1: boolean = i + 1 < bytes.length;
    const has2: boolean = i + 2 < bytes.length;
    const b0: number = bytes[i];
    const b1: number = has1 ? bytes[i + 1] : 0;
    const b2: number = has2 ? bytes[i + 2] : 0;
    out += BASE64_CHARS.charAt(b0 >> 2);
    out += BASE64_CHARS.charAt(((b0 & 0x03) << 4) | (b1 >> 4));
    out += has1 ? BASE64_CHARS.charAt(((b1 & 0x0f) << 2) | (b2 >> 6)) : '=';
    out += has2 ? BASE64_CHARS.charAt(b2 & 0x3f) : '=';
  }
  return out;
}

/**
 * Steam maFile 导出（Steam Desktop Authenticator 兼容格式）。
 *
 * 仅用于用户**自己**导出备份：文件中包含 `shared_secret` / `identity_secret` /
 * `revocation_code` 等可直接生成验证码与交易确认签名的密钥，界面上必须先给出风险提示。
 *
 * 可导出的前提（与需求一致）：
 * - 令牌是 Steam 类型且本机保存了 TOTP 密钥（`TokenSecret`）
 * - 且存在「登录过 Steam」（`SteamAuth`）或「导入过 mafile」（`SteamMaFile`）的记录
 */

/** maFile 中的 Session 字段（SDA 格式） */
export class SteamMaFileSession {
  SteamID: string = '';
  AccessToken: string = '';
  RefreshToken: string = '';
  SessionID?: string;
}

/** maFile 导出结构（snake_case 与 SDA 一致） */
export class SteamMaFileExport {
  shared_secret: string = '';
  serial_number: string = '';
  revocation_code: string = '';
  uri: string = '';
  server_time: number = 0;
  account_name: string = '';
  token_gid: string = '';
  identity_secret: string = '';
  secret_1: string = '';
  status: number = 0;
  device_id: string = '';
  fully_enrolled: boolean = true;
  Session: SteamMaFileSession | null = null;
}

/** base32（RFC4648）密钥 → maFile 需要的 base64 shared_secret；失败返回空串 */
export function steamSharedSecretToBase64(secretBase32: string): string {
  const trimmed: string = (secretBase32 ?? '').replace(/[\s-]/g, '').toUpperCase();
  if (trimmed.length === 0) {
    return '';
  }
  try {
    const bytes: Uint8Array = base32Decode(trimmed);
    if (bytes.length === 0) {
      return '';
    }
    return base64EncodeBytes(bytes);
  } catch (_) {
    return '';
  }
}

/** 是否可以导出 maFile */
export function canExportSteamMaFile(conf: TokenConfig | undefined): boolean {
  if (conf === undefined || conf === null || conf.TokenType !== otpType.Steam) {
    return false;
  }
  const hasSecret: boolean = (conf.TokenSecret ?? '').trim().length > 0;
  const hasAuthRecord: boolean = conf.SteamAuth !== undefined || conf.SteamMaFile !== undefined;
  return hasSecret && hasAuthRecord;
}

/**
 * 组装 maFile（不落盘）。字段优先级：新 SteamAuth > 旧 maFile 记录 > 令牌本身。
 * 无法导出时返回 undefined。
 */
export function buildSteamMaFile(conf: TokenConfig | undefined): SteamMaFileExport | undefined {
  if (conf === undefined || !canExportSteamMaFile(conf)) {
    return undefined;
  }
  const auth: SteamAuth | undefined = SteamAuth.fromPlain(conf.SteamAuth);
  const legacy: maFile | undefined = conf.SteamMaFile;
  const account: string = ((auth !== undefined ? auth.accountName : '') ||
    (legacy !== undefined ? legacy.account_name : '') ||
    (conf.TokenName ?? '')).trim();

  const out = new SteamMaFileExport();
  out.shared_secret = steamSharedSecretToBase64(conf.TokenSecret);
  if (out.shared_secret.length === 0) {
    return undefined;
  }
  out.serial_number = (auth !== undefined ? auth.serialNumber : '') ||
    (legacy !== undefined ? legacy.serial_number : '');
  out.revocation_code = (auth !== undefined ? auth.revocationCode : '') ||
    (legacy !== undefined ? legacy.revocation_code : '');
  out.identity_secret = (auth !== undefined ? auth.identitySecret : '') ||
    (legacy !== undefined ? legacy.identity_secret : '');
  out.secret_1 = (auth?.secret1 ?? '') || (legacy?.secret_1 ?? '');
  out.account_name = account;
  out.token_gid = (auth !== undefined ? auth.tokenGid : '') ||
    (legacy !== undefined ? legacy.token_gid : '');
  out.uri = (auth !== undefined ? auth.uri : '') ||
    (legacy !== undefined ? legacy.uri : '') ||
    (account.length > 0 ?
      `otpauth://totp/Steam:${encodeURIComponent(account)}?secret=${(conf.TokenSecret ?? '').trim()}&issuer=Steam` : '');
  const authTime: number = auth !== undefined ? (auth.serverTime ?? 0) : 0;
  const legacyTime: number = legacy !== undefined ? (legacy.server_time ?? 0) : 0;
  out.server_time = authTime > 0 ? authTime : (legacyTime > 0 ? legacyTime : nowUnixSeconds());
  out.status = auth?.status ?? legacy?.status ?? 0;
  out.device_id = (auth !== undefined ? auth.deviceId : '') ||
    (legacy !== undefined ? legacy.device_id : '');
  out.fully_enrolled = auth?.fullyEnrolled ?? legacy?.fully_enrolled ?? true;
  out.Session = null;
  const steamId: string = auth !== undefined ? (auth.steamid ?? '') : '';
  if (steamId.length > 0) {
    const session = new SteamMaFileSession();
    session.SteamID = steamId;
    session.AccessToken = '';
    session.RefreshToken = auth !== undefined ? (auth.refreshToken ?? '') : '';
    if (auth !== undefined && auth.sessionId.length > 0) {
      session.SessionID = auth.sessionId;
    }
    out.Session = session;
  }
  return out;
}

/** 导出为 JSON 文本（2 空格缩进，便于人工核对）；无法导出时返回 undefined */
export function buildSteamMaFileJson(conf: TokenConfig | undefined): string | undefined {
  const file: SteamMaFileExport | undefined = buildSteamMaFile(conf);
  return file === undefined ? undefined : JSON.stringify(file, null, 2);
}

/** 建议文件名：`<账号>.maFile`，账号为空时退回 `steam.maFile` */
export function steamMaFileFileName(conf: TokenConfig | undefined): string {
  const file: SteamMaFileExport | undefined = buildSteamMaFile(conf);
  const account: string = file !== undefined ? (file.account_name ?? '').trim() : '';
  const safe: string = account.length > 0 ? account.replace(/[\\/:*?"<>|]/g, '_') : 'steam';
  return `${safe}.maFile`;
}
