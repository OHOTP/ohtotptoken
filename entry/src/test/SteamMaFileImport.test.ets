import { describe, expect, it } from '@ohos/hypium';
import { buildSteamMaFileJson, otpType, steamAuthCanScanLogin, steamAuthHasConfirmationCredentials,
  steamAuthHasSession, TokenConfig } from 'common';
import { SteamAuthSession } from '../main/ets/steam/SteamClient';
import { base64Encode, utf8ToBytes } from '../main/ets/steam/SteamCrypto';
import { refreshSteamTokenSession } from '../main/ets/steam/SteamFlow';
import { decryptSdaMaFile } from '../main/ets/steam/SteamMaFileEncryption';
import { isSdaEncryptedMaFile, parseSteamMaFile, readSdaCiphertext, readSdaEncryptionParameters,
  resolveSteamMaFileImport, SdaEncryptionParameters, SteamMaFileError, SteamMaFileFailure } from
  '../main/ets/steam/SteamMaFileImport';

const SHARED = 'MTIzNDU2Nzg5MDEyMzQ1Njc4OTA=';
const IDENTITY = 'MDk4NzY1NDMyMTA5ODc2NTQzMjE=';
const ID = '76561198000000001';
const NOW = 1700000000;
const CIPHER = 'AAAAAAAAAAAAAAAAAAAAAA==';
const SALT = 'AAECAwQFBgc=';
const IV = 'AAECAwQFBgcICQoLDA0ODw==';

function sessionToken(subject: string, expiresAt: number): string {
  const payload = base64Encode(utf8ToBytes(`{"sub":"${subject}","exp":${expiresAt}}`));
  return `fixture.${payload}.fixture`;
}

function fullFile(idJson: string = ID): string {
  return `{"shared_secret":"${SHARED}","account_name":"fixture","identity_secret":"${IDENTITY}",` +
    `"serial_number":"123","revocation_code":"R11111","device_id":"android:fixture","secret_1":"fixture-extra",` +
    `"server_time":${NOW},"status":1,"fully_enrolled":true,"Session":{"SteamID":${idJson},` +
    `"RefreshToken":"refresh-fixture","SessionID":"known-session"}}`;
}

function expectParseFailure(text: string, reason: SteamMaFileFailure): void {
  let actual: SteamMaFileFailure | undefined = undefined;
  try {
    parseSteamMaFile(text, NOW);
  } catch (error) {
    if (error instanceof SteamMaFileError) {
      actual = error.reason;
    }
  }
  expect(actual).assertEqual(reason);
}

export default function steamMaFileImportTest(): void {
  describe('steamMaFileImport', () => {
    it('full_numeric_steam_id_has_exact_roundtrip_with_export', 0, () => {
      const imported = parseSteamMaFile(fullFile(), NOW);
      expect(imported.TokenType).assertEqual(otpType.Steam);
      expect(imported.TokenName).assertEqual('fixture');
      expect(imported.SteamAuth?.steamid).assertEqual(ID);
      expect(imported.SteamAuth?.identitySecret).assertEqual(IDENTITY);
      expect(imported.SteamAuth?.sessionId).assertEqual('known-session');
      expect(steamAuthHasConfirmationCredentials(imported.SteamAuth)).assertTrue();
      const exported = buildSteamMaFileJson(imported);
      expect(exported !== undefined).assertTrue();
      const second = parseSteamMaFile(exported!, NOW);
      expect(second.TokenSecret).assertEqual(imported.TokenSecret);
      expect(second.SteamAuth?.steamid).assertEqual(ID);
      expect(second.SteamAuth?.refreshToken).assertEqual('refresh-fixture');
      expect(second.SteamAuth?.secret1).assertEqual('fixture-extra');
      expect(second.SteamAuth?.status).assertEqual(1);
    });

    it('code_only_works_without_uri_and_zero_session', 0, () => {
      const imported = parseSteamMaFile(`{"shared_secret":"${SHARED}","Session":{"SteamID":0}}`, NOW);
      expect(imported.TokenSecret.length > 0).assertTrue();
      expect(imported.TokenName).assertEqual('Steam');
      expect(imported.SteamAuth?.uri).assertEqual('');
      expect(steamAuthCanScanLogin(imported.SteamAuth)).assertFalse();
    });

    it('preserves_nested_id_ignoring_account_text_and_wrong_object', 0, () => {
      const text = `{"account_name":"escaped \\"SteamID\\":90000000000000001",` +
        `"metadata":{"SteamID":76561198000000099},"shared_secret":"${SHARED}",` +
        `"Session":{"Steam\\u0049D":${ID},"RefreshToken":"refresh-fixture"}}`;
      const imported = parseSteamMaFile(text, NOW);
      expect(imported.SteamAuth?.steamid).assertEqual(ID);
      expect(steamAuthCanScanLogin(imported.SteamAuth)).assertTrue();
      expect(steamAuthHasConfirmationCredentials(imported.SteamAuth)).assertFalse();
    });

    it('access_only_expires_and_wrong_account_is_rejected', 0, () => {
      const future = sessionToken(ID, NOW + 600);
      const past = sessionToken(ID, NOW - 10);
      const text = `{"shared_secret":"${SHARED}","Session":{"SteamID":"${ID}","AccessToken":"${future}",` +
        `"RefreshToken":"${past}"}}`;
      const imported = parseSteamMaFile(text, NOW);
      expect(imported.SteamAuth?.refreshToken).assertEqual('');
      expect(imported.SteamAuth?.accessToken).assertEqual(future);
      expect(steamAuthHasSession(imported.SteamAuth, NOW)).assertTrue();
      expect(steamAuthHasSession(imported.SteamAuth, NOW + 601)).assertFalse();
      const mismatch = sessionToken('76561198000000002', NOW + 600);
      expectParseFailure(text.replace(future, mismatch), SteamMaFileFailure.Account);
    });

    it('rejects_corrupt_secrets_and_imprecise_ids', 0, () => {
      expectParseFailure('[]', SteamMaFileFailure.Format);
      expectParseFailure('null', SteamMaFileFailure.Format);
      expectParseFailure('{', SteamMaFileFailure.Format);
      expectParseFailure('{"shared_secret":123}', SteamMaFileFailure.Format);
      expectParseFailure('{"shared_secret":"not Base64"}', SteamMaFileFailure.Format);
      expectParseFailure('{"shared_secret":"YQ=="}', SteamMaFileFailure.Format);
      expectParseFailure(fullFile('18446744073709551616'), SteamMaFileFailure.Format);
      expectParseFailure(fullFile('7.656e16'), SteamMaFileFailure.Format);
      expectParseFailure(fullFile().replace(IDENTITY, 'AA=='), SteamMaFileFailure.Format);
    });

    it('existing_token_keeps_uuid_name_and_metadata', 0, () => {
      const original = parseSteamMaFile(`{"shared_secret":"${SHARED}","account_name":"existing"}`, NOW);
      original.TokenName = 'display name';
      original.TokenGroupId = 'group';
      original.TokenFavorite = true;
      original.RankScore = 19;
      const imported = parseSteamMaFile(fullFile(), NOW);
      const merged = resolveSteamMaFileImport(imported, [original]);
      expect(merged.TokenUUID).assertEqual(original.TokenUUID);
      expect(merged.TokenName).assertEqual('display name');
      expect(merged.TokenGroupId).assertEqual('group');
      expect(merged.TokenFavorite).assertTrue();
      expect(merged.RankScore).assertEqual(19);
      expect(merged.SteamAuth?.refreshToken).assertEqual('refresh-fixture');
      expect(resolveSteamMaFileImport(original, [merged], merged).SteamAuth?.refreshToken)
        .assertEqual('refresh-fixture');
      expect(resolveSteamMaFileImport(imported, []).TokenUUID).assertEqual(imported.TokenUUID);
      const wrong = new TokenConfig('different', otpType.Steam);
      wrong.SteamAuth = imported.SteamAuth;
      let failed = false;
      try {
        resolveSteamMaFileImport(imported, [wrong], wrong);
      } catch (error) {
        failed = error instanceof SteamMaFileError;
      }
      expect(failed).assertTrue();
    });

    it('refresh_session_keeps_guard_codes_and_rejects_other_account', 0, () => {
      const original = parseSteamMaFile(fullFile(), NOW);
      const session = new SteamAuthSession();
      session.steamid = BigInt(ID);
      session.refreshToken = 'new-refresh-fixture';
      const renewed = refreshSteamTokenSession(original, session);
      expect(renewed?.TokenUUID).assertEqual(original.TokenUUID);
      expect(renewed?.TokenSecret).assertEqual(original.TokenSecret);
      expect(renewed?.SteamAuth?.identitySecret).assertEqual(IDENTITY);
      expect(renewed?.SteamAuth?.refreshToken).assertEqual('new-refresh-fixture');
      session.steamid += 1n;
      expect(refreshSteamTokenSession(original, session) === undefined).assertTrue();
    });

    it('reads_manifest_and_decrypts_through_the_cipher_boundary', 0, async () => {
      const entry = `{"filename":"Fixture.maFile","encryption_salt":"${SALT}","encryption_iv":"${IV}"}`;
      const manifest = `{"encrypted":true,"entries":[{"filename":"other.maFile"},${entry}]}`;
      const params = readSdaEncryptionParameters(manifest, 'fixture.mafile');
      expect(params.salt.length).assertEqual(8);
      expect(params.iv.length).assertEqual(16);
      expect(isSdaEncryptedMaFile(CIPHER)).assertTrue();
      expect(isSdaEncryptedMaFile(fullFile())).assertFalse();
      expect(readSdaCiphertext(CIPHER).length).assertEqual(16);
      let manifestFailed = false;
      try {
        readSdaEncryptionParameters(manifest, 'missing.maFile');
      } catch (error) {
        manifestFailed = error instanceof SteamMaFileError;
      }
      expect(manifestFailed).assertTrue();
      const decrypted = await decryptSdaMaFile(CIPHER, 'fixture-passphrase', params,
        async (encrypted: Uint8Array, password: string, p: SdaEncryptionParameters): Promise<Uint8Array> => {
          expect(encrypted.length).assertEqual(16);
          expect(password).assertEqual('fixture-passphrase');
          expect(p.iv.length).assertEqual(16);
          return utf8ToBytes(fullFile());
        });
      expect(parseSteamMaFile(decrypted, NOW).SteamAuth?.steamid).assertEqual(ID);

      for (const password of ['', 'wrong']) {
        let decryptFailed = false;
        try {
          await decryptSdaMaFile(CIPHER, password, params,
            async (): Promise<Uint8Array> => { throw new Error('Synthetic cipher failure'); });
        } catch (error) {
          decryptFailed = error instanceof SteamMaFileError && error.reason === SteamMaFileFailure.Decryption;
        }
        expect(decryptFailed).assertTrue();
      }
    });
  });
}
