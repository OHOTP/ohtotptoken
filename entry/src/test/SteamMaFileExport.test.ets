import { describe, it, expect } from '@ohos/hypium';
import steamMaFileImportTest from './SteamMaFileImport.test';
import {
  buildSteamMaFile,
  buildSteamMaFileJson,
  canExportSteamMaFile,
  maFile,
  otpType,
  SteamAuth,
  SteamMaFileExport,
  steamMaFileFileName,
  steamSharedSecretToBase64,
  TokenConfig,
} from 'common';

function steamToken(secret: string, auth?: SteamAuth): TokenConfig {
  const conf = new TokenConfig(secret, otpType.Steam, 'Steam', 'mikasa', 'SHA1', 30, 10, 0, 0);
  conf.SteamAuth = auth;
  return conf;
}

function fullAuth(): SteamAuth {
  const auth = new SteamAuth();
  auth.accountName = 'mikasa';
  auth.steamid = '76561198000000000';
  auth.deviceId = 'android:device';
  auth.serialNumber = '1234567890';
  auth.tokenGid = 'gid';
  auth.uri = 'otpauth://totp/Steam:mikasa?secret=BASE32&issuer=Steam';
  auth.serverTime = 1700000000;
  auth.identitySecret = 'aWRlbnRpdHk=';
  auth.revocationCode = 'R12345';
  auth.refreshToken = 'refresh-token';
  return auth;
}

/** Steam maFile 导出：字段映射与可导出判定（纯逻辑，无文件 IO） */
export default function steamMaFileExportTest() {
  steamMaFileImportTest();
  describe('steamMaFileExportTest', () => {
    it('shared_secret_is_base64_of_base32', 0, () => {
      // RFC 4648：JBSWY3DPEHPK3PXP → "Hello!\xDE\xAD\xBE\xEF" → base64
      expect(steamSharedSecretToBase64('JBSWY3DPEHPK3PXP')).assertEqual('SGVsbG8h3q2+7w==');
      // 允许空格/小写等粘贴形态
      expect(steamSharedSecretToBase64(' jbswy3dpehpk3pxp ')).assertEqual('SGVsbG8h3q2+7w==');
      expect(steamSharedSecretToBase64('')).assertEqual('');
    });

    it('can_export_requires_steam_secret_and_auth_record', 0, () => {
      // 非 Steam 令牌
      const totp = new TokenConfig('JBSWY3DPEHPK3PXP', otpType.TOTP, 'GitHub', 'u', 'SHA1', 30, 6, 0, 0);
      expect(canExportSteamMaFile(totp)).assertFalse();
      // Steam 但无登录/导入记录
      expect(canExportSteamMaFile(steamToken('JBSWY3DPEHPK3PXP'))).assertFalse();
      // Steam 且已登录
      expect(canExportSteamMaFile(steamToken('JBSWY3DPEHPK3PXP', fullAuth()))).assertTrue();
      // Steam 且导入过 mafile
      const legacy = steamToken('JBSWY3DPEHPK3PXP');
      legacy.SteamMaFile = new maFile();
      legacy.SteamMaFile.account_name = 'legacy';
      expect(canExportSteamMaFile(legacy)).assertTrue();
      // 没有 TOTP 密钥时不可导出
      expect(canExportSteamMaFile(steamToken('', fullAuth()))).assertFalse();
    });

    it('build_maps_auth_fields_into_mafile', 0, () => {
      const file: SteamMaFileExport | undefined = buildSteamMaFile(steamToken('JBSWY3DPEHPK3PXP', fullAuth()));
      expect(file !== undefined).assertTrue();
      expect(file!.shared_secret).assertEqual('SGVsbG8h3q2+7w==');
      expect(file!.account_name).assertEqual('mikasa');
      expect(file!.identity_secret).assertEqual('aWRlbnRpdHk=');
      expect(file!.revocation_code).assertEqual('R12345');
      expect(file!.device_id).assertEqual('android:device');
      expect(file!.serial_number).assertEqual('1234567890');
      expect(file!.token_gid).assertEqual('gid');
      expect(file!.uri).assertEqual('otpauth://totp/Steam:mikasa?secret=BASE32&issuer=Steam');
      expect(file!.server_time).assertEqual(1700000000);
      expect(file!.fully_enrolled).assertTrue();
      // SteamID 与 refresh_token 进 Session（SDA 格式）
      expect(file!.Session !== null).assertTrue();
      expect(file!.Session!.SteamID).assertEqual('76561198000000000');
      expect(file!.Session!.RefreshToken).assertEqual('refresh-token');
    });

    it('build_falls_back_to_legacy_mafile_and_uri', 0, () => {
      const conf = steamToken('JBSWY3DPEHPK3PXP');
      conf.TokenName = 'legacy';
      conf.SteamMaFile = new maFile();
      conf.SteamMaFile.account_name = 'legacy';
      conf.SteamMaFile.identity_secret = 'aWRlbnRpdHk=';
      conf.SteamMaFile.revocation_code = 'R99999';
      conf.SteamMaFile.device_id = 'android:legacy';
      conf.SteamMaFile.server_time = 1600000000;
      const file: SteamMaFileExport | undefined = buildSteamMaFile(conf);
      expect(file !== undefined).assertTrue();
      expect(file!.account_name).assertEqual('legacy');
      expect(file!.identity_secret).assertEqual('aWRlbnRpdHk=');
      expect(file!.revocation_code).assertEqual('R99999');
      expect(file!.device_id).assertEqual('android:legacy');
      expect(file!.server_time).assertEqual(1600000000);
      // 旧 mafile 没有 uri：按账号与密钥生成
      expect(file!.uri.indexOf('otpauth://totp/Steam:legacy')).assertEqual(0);
      // 旧记录没有 steamid → 不生成 Session
      expect(file!.Session === null).assertTrue();
    });

    it('build_json_is_valid_and_named_after_account', 0, () => {
      const conf = steamToken('JBSWY3DPEHPK3PXP', fullAuth());
      const json: string | undefined = buildSteamMaFileJson(conf);
      expect(json !== undefined).assertTrue();
      const parsed = JSON.parse(json!) as SteamMaFileExport;
      expect(parsed.shared_secret).assertEqual('SGVsbG8h3q2+7w==');
      expect(parsed.account_name).assertEqual('mikasa');
      expect(parsed.identity_secret).assertEqual('aWRlbnRpdHk=');
      expect(parsed.Session !== null).assertTrue();
      expect(parsed.Session!.SteamID).assertEqual('76561198000000000');
      // 文件名
      expect(steamMaFileFileName(conf)).assertEqual('mikasa.maFile');
      expect(steamMaFileFileName(undefined)).assertEqual('steam.maFile');
    });
  });
}
