import { base32Decode, base32Encode, copyTokenConfig, otpType, parseOtpAuthUris, SteamAuth, TokenConfig } from 'common';
import { base64Decode, base64Encode, decodeJwtPayload } from './SteamCrypto';

export const STEAM_MAFILE_MAX_BYTES: number = 256 * 1024;
export const SDA_MANIFEST_MAX_BYTES: number = 2 * 1024 * 1024;

export enum SteamMaFileFailure {
  Format,
  Account,
  Manifest,
  Decryption
}

export class SteamMaFileError extends Error {
  readonly reason: SteamMaFileFailure;

  constructor(reason: SteamMaFileFailure) {
    super('Steam maFile import failed');
    this.reason = reason;
  }
}

interface SdaSession {
  SteamID?: string | number;
  AccessToken?: string;
  RefreshToken?: string;
  SessionID?: string;
}

interface SdaMaFile {
  shared_secret?: string;
  identity_secret?: string;
  revocation_code?: string;
  account_name?: string;
  device_id?: string;
  serial_number?: string;
  token_gid?: string;
  secret_1?: string;
  uri?: string;
  server_time?: number;
  status?: number;
  fully_enrolled?: boolean;
  Session?: SdaSession | null;
}

interface SdaManifestEntry {
  filename?: string;
  encryption_salt?: string;
  encryption_iv?: string;
}

interface SdaManifest {
  encrypted?: boolean;
  entries?: SdaManifestEntry[];
}

export class SdaEncryptionParameters {
  readonly salt: Uint8Array;
  readonly iv: Uint8Array;

  constructor(salt: Uint8Array, iv: Uint8Array) {
    this.salt = salt;
    this.iv = iv;
  }
}

/** 按 JSON 字符串 token 扫描。仅将 SteamID 的整数字面量改成字符串，避免 Number 舍入。 */
function exactSteamIds(text: string): string {
  return text.replace(/"(?:[^"\\]|\\.)*"(\s*:\s*([1-9][0-9]{0,19})(?=\s*[,}]))?/g,
    (part: string, suffix?: string, digits?: string): string => {
      if (suffix === undefined || digits === undefined) {
        return part;
      }
      const key = part.substring(0, part.length - suffix.length);
      return JSON.parse(key) === 'SteamID' ? `${key}:"${digits}"` : part;
    });
}

function steamId(value?: string | number): string {
  if (value === undefined || value === null || value === '' || value === 0 || value === '0') {
    return '';
  }
  if (typeof value !== 'string' || !/^[1-9][0-9]{0,19}$/.test(value) || BigInt(value) > 0xffffffffffffffffn) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  return value;
}

function textField(value?: string, limit: number = 1024): string {
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value !== 'string' || value.length > limit) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  return value.trim();
}

function base64Bytes(encoded: string): Uint8Array {
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded) ||
    (encoded.endsWith('=') && encoded.length % 4 !== 0)) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  const bytes = base64Decode(encoded);
  if (bytes.length === 0 || base64Encode(bytes).replace(/=+$/, '') !== encoded.replace(/=+$/, '')) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  return bytes;
}

function guardSecret(encoded: string, optional: boolean): Uint8Array {
  if (optional && encoded.length === 0) {
    return new Uint8Array(0);
  }
  const bytes = base64Bytes(encoded);
  if (bytes.length !== 20) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  return bytes;
}

function sessionExpiration(token: string, id: string): number {
  const claims = decodeJwtPayload(token);
  if (typeof claims['sub'] === 'string' && claims['sub'] !== id) {
    throw new SteamMaFileError(SteamMaFileFailure.Account);
  }
  const exp = claims['exp'];
  return typeof exp === 'number' && Number.isSafeInteger(exp) && exp > 0 ? exp : 0;
}

export function parseSteamMaFile(content: string, nowSeconds: number): TokenConfig {
  if (content.length > STEAM_MAFILE_MAX_BYTES) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  let file: SdaMaFile;
  try {
    file = JSON.parse(exactSteamIds(content.trim())) as SdaMaFile;
  } catch (_) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  if (file === null || typeof file !== 'object' || Array.isArray(file) ||
    (file.Session !== undefined && file.Session !== null &&
      (typeof file.Session !== 'object' || Array.isArray(file.Session)))) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }

  const shared = textField(file.shared_secret);
  const uri = textField(file.uri, 4096);
  const fromUri = uri.startsWith('otpauth://totp/') ? parseOtpAuthUris([uri])[0] : undefined;
  const sharedSecret = shared.length > 0 ? guardSecret(shared, false) : base32Decode(fromUri?.TokenSecret ?? '');
  if (sharedSecret.length !== 20) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  const secret = base32Encode(sharedSecret);
  const identity = guardSecret(textField(file.identity_secret), true);
  const auth = new SteamAuth();
  auth.accountName = textField(file.account_name, 256) || fromUri?.TokenName || '';
  auth.deviceId = textField(file.device_id, 256);
  auth.serialNumber = textField(file.serial_number, 256);
  auth.tokenGid = textField(file.token_gid, 256);
  if (fromUri !== undefined && auth.accountName.length > 0) {
    auth.uri = `otpauth://totp/Steam:${encodeURIComponent(auth.accountName)}?secret=${secret}&issuer=Steam`;
  }
  auth.serverTime = Number.isSafeInteger(file.server_time) ? file.server_time! : 0;
  auth.status = Number.isSafeInteger(file.status) ? file.status! : 0;
  auth.fullyEnrolled = file.fully_enrolled !== false;
  auth.identitySecret = identity.length > 0 ? base64Encode(identity) : '';
  auth.revocationCode = textField(file.revocation_code, 256);
  auth.secret1 = textField(file.secret_1);
  auth.steamid = steamId(file.Session?.SteamID);
  if (auth.steamid.length > 0) {
    const refresh = textField(file.Session?.RefreshToken, 6400);
    const access = textField(file.Session?.AccessToken, 6400);
    // 解析声明仅用于本地过期和账号一致性判断。凭证是否有效仍由 Steam 判定。
    const refreshExp = refresh.length > 0 ? sessionExpiration(refresh, auth.steamid) : 0;
    const accessExp = access.length > 0 ? sessionExpiration(access, auth.steamid) : 0;
    auth.refreshToken = refreshExp === 0 || refreshExp > nowSeconds ? refresh : '';
    if (accessExp > nowSeconds) {
      auth.accessToken = access;
      auth.accessTokenExp = accessExp;
    }
    auth.sessionId = textField(file.Session?.SessionID, 256);
  }
  const config = new TokenConfig(secret, otpType.Steam, 'Steam',
    auth.accountName || auth.steamid || 'Steam', 'SHA1', 30, 10);
  config.SteamAuth = auth;
  return config;
}

function matchesVerifier(imported: TokenConfig, existing: TokenConfig): boolean {
  if (existing.TokenType !== otpType.Steam) {
    return false;
  }
  const fromFile = imported.SteamAuth?.steamid ?? '';
  const saved = existing.SteamAuth?.steamid ?? '';
  return (!fromFile || !saved || fromFile === saved) &&
    base32Encode(base32Decode(existing.TokenSecret)) === imported.TokenSecret;
}

/** Enrich an existing authenticator while retaining its UUID and display settings. */
export function resolveSteamMaFileImport(imported: TokenConfig, tokens: TokenConfig[],
  editing?: TokenConfig): TokenConfig {
  const matches = editing === undefined ? tokens.filter((token: TokenConfig): boolean => matchesVerifier(imported, token))
    : (matchesVerifier(imported, editing) ? [editing] : []);
  if (matches.length > 1 || (editing !== undefined && matches.length === 0)) {
    throw new SteamMaFileError(SteamMaFileFailure.Account);
  }
  if (matches.length === 0) {
    const id = imported.SteamAuth?.steamid ?? '';
    if (id.length > 0 && tokens.some((token: TokenConfig): boolean => token.SteamAuth?.steamid === id)) {
      throw new SteamMaFileError(SteamMaFileFailure.Account);
    }
    return imported;
  }

  const target = copyTokenConfig(matches[0]);
  const auth = imported.SteamAuth!.copy();
  const old = target.SteamAuth ?? (target.SteamMaFile === undefined ? undefined : SteamAuth.fromMaFile(target.SteamMaFile));
  if (old !== undefined) {
    auth.steamid = auth.steamid || old.steamid;
    auth.accountName = auth.accountName || old.accountName;
    auth.deviceId = auth.deviceId || old.deviceId;
    auth.identitySecret = auth.identitySecret || old.identitySecret;
    auth.revocationCode = auth.revocationCode || old.revocationCode;
    auth.secret1 = auth.secret1 || old.secret1;
    auth.refreshToken = auth.refreshToken || old.refreshToken;
    auth.sessionId = auth.sessionId || old.sessionId;
    if (!auth.accessToken && auth.refreshToken === old.refreshToken) {
      auth.accessToken = old.accessToken;
      auth.accessTokenExp = old.accessTokenExp;
    }
  }
  target.SteamAuth = auth;
  target.SteamMaFile = undefined;
  return target;
}

export function isSdaEncryptedMaFile(content: string): boolean {
  const trimmed = content.trim();
  return trimmed.length > 0 && !trimmed.startsWith('{') && !trimmed.startsWith('[') &&
    /^[A-Za-z0-9+/=\s]+$/.test(trimmed);
}

export function readSdaEncryptionParameters(content: string, fileName: string): SdaEncryptionParameters {
  try {
    if (content.length > SDA_MANIFEST_MAX_BYTES) {
      throw new Error('SDA manifest is too large');
    }
    const manifest = JSON.parse(content.trim()) as SdaManifest;
    if (manifest?.encrypted !== true || !Array.isArray(manifest.entries)) {
      throw new Error('Invalid SDA manifest');
    }
    const items = manifest.entries.filter((item: SdaManifestEntry): boolean =>
      typeof item?.filename === 'string' && item.filename.toLowerCase() === fileName.toLowerCase());
    // 文件经聊天工具重命名时，只在 manifest 唯一条目时允许用该条目尝试解密。
    const entry = items.length === 1 ? items[0] : (items.length === 0 && manifest.entries.length === 1
      ? manifest.entries[0] : undefined);
    const salt = base64Bytes(textField(entry?.encryption_salt, 64));
    const iv = base64Bytes(textField(entry?.encryption_iv, 64));
    if (salt.length !== 8 || iv.length !== 16) {
      throw new Error('Invalid SDA encryption parameters');
    }
    return new SdaEncryptionParameters(salt, iv);
  } catch (_) {
    throw new SteamMaFileError(SteamMaFileFailure.Manifest);
  }
}

export function readSdaCiphertext(content: string): Uint8Array {
  if (content.length > STEAM_MAFILE_MAX_BYTES) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  const bytes = base64Bytes(content.replace(/\s/g, ''));
  if (bytes.length % 16 !== 0) {
    throw new SteamMaFileError(SteamMaFileFailure.Format);
  }
  return bytes;
}
