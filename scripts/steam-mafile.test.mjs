import assert from 'node:assert/strict';
import { createCipheriv, createDecipheriv, pbkdf2Sync, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';

function read(path) {
  return readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
}

const common = 'common/src/main/ets/utils/';
const steam = 'entry/src/main/ets/steam/';
const tokenUtils = read(common + 'TokenUtils.ets');
const base32 = tokenUtils.slice(tokenUtils.indexOf('const RFC4648 ='), tokenUtils.indexOf('function doHmacBySync')) +
  tokenUtils.slice(tokenUtils.indexOf('export function base32Encode'), tokenUtils.indexOf('export function copyText'));
const production = [
  common + 'SteamUtils.ets', common + 'SteamAuth.ets', common + 'TokenConfig.ets',
  common + 'SteamMaFileExport.ets', common + 'OtpAuthParser.ets',
  steam + 'SteamCrypto.ets', steam + 'SteamMaFileImport.ets', steam + 'SteamMaFileEncryption.ets',
  steam + 'SteamError.ets', steam + 'SteamHttp.ets', steam + 'SteamClient.ets',
  'entry/src/main/ets/crypto/PureHash.ets',
].map(read).concat(base32).join('\n').replace(/^import[\s\S]*?;[ \t]*/gm, '').replace(/\bexport\s+/g, '');

const bridge = {
  CryptoMode: { DECRYPT_MODE: 'decrypt' },
  createKdf(name) {
    assert.equal(name, 'PBKDF2|SHA1');
    return {
      async generateSecret(spec) {
        assert.equal(spec.iterations, 50000);
        assert.equal(spec.keySize, 32);
        return { data: pbkdf2Sync(spec.password, spec.salt, spec.iterations, spec.keySize, 'sha1') };
      },
    };
  },
  createSymKeyGenerator(name) {
    assert.equal(name, 'AES256');
    return { async convertKey(raw) { return raw.data; } };
  },
  createCipher(name) {
    assert.equal(name, 'AES256|CBC|PKCS7');
    let cipher;
    return {
      async init(mode, key, spec) {
        assert.equal(mode, 'decrypt');
        cipher = createDecipheriv('aes-256-cbc', key, spec.iv.data);
      },
      async doFinal(bytes) {
        return { data: Buffer.concat([cipher.update(bytes.data), cipher.final()]) };
      },
    };
  },
};

const otp = runInNewContext(stripTypeScriptTypes(production, { mode: 'transform' }) +
  '\n({ parseSteamMaFile, resolveSteamMaFileImport, readSdaEncryptionParameters, decryptSdaMaFile, buildSteamMaFileJson, ' +
  'SteamClient, SteamTransport, parseSteamQrChallenge, steamAuthCanScanLogin, steamAuthHasConfirmationCredentials });', {
    util: { generateRandomUUID: randomUUID }, buffer: Buffer, cryptoFramework: bridge,
    nowUnixSeconds: () => 1700000000,
  });
const id = '76561198000000001';
const raw = `{"shared_secret":"MTIzNDU2Nzg5MDEyMzQ1Njc4OTA=","account_name":"合成账号",` +
  '"identity_secret":"MDk4NzY1NDMyMTA5ODc2NTQzMjE=","device_id":"android:fixture","secret_1":"fixture-extra",' +
  `"Session":{"SteamID":${id},"RefreshToken":"synthetic-refresh","SessionID":"synthetic-session"}}`;
const now = 1700000000;

test('SDA ciphertext made by Node crypto imports and roundtrips into the #223 export', async () => {
  const password = 'SDA synthetic fixture';
  const salt = Buffer.alloc(8, 10);
  const iv = Buffer.alloc(16, 20);
  const key = pbkdf2Sync(password, salt, 50000, 32, 'sha1');
  const cipher = createCipheriv('aes-256-cbc', key, iv);
  const ciphertext = Buffer.concat([cipher.update(raw, 'utf8'), cipher.final()]).toString('base64');
  const matching = { filename: 'fixture.maFile', encryption_salt: salt.toString('base64'), encryption_iv: iv.toString('base64') };
  const manifest = JSON.stringify({ encrypted: true, entries: [matching, { filename: 'other.maFile' }] });
  const params = otp.readSdaEncryptionParameters(manifest, 'fixture.maFile');

  const plaintext = await otp.decryptSdaMaFile(ciphertext, password, params);
  assert.equal(plaintext, raw);
  const first = otp.parseSteamMaFile(plaintext, now);
  const restored = otp.parseSteamMaFile(otp.buildSteamMaFileJson(first), now);
  assert.equal(first.SteamAuth.steamid, id);
  assert.equal(restored.TokenSecret, first.TokenSecret);
  assert.equal(restored.TokenName, '合成账号');
  assert.equal(restored.SteamAuth.steamid, id);
  assert.equal(restored.SteamAuth.refreshToken, 'synthetic-refresh');
  assert.equal(restored.SteamAuth.sessionId, 'synthetic-session');
  assert.equal(restored.SteamAuth.secret1, 'fixture-extra');
  assert.ok(otp.steamAuthCanScanLogin(restored.SteamAuth));
  assert.ok(otp.steamAuthHasConfirmationCredentials(restored.SteamAuth));
  await assert.rejects(otp.decryptSdaMaFile(ciphertext, 'incorrect', params), e => e.reason === 3);
  assert.throws(() => otp.readSdaEncryptionParameters(manifest, 'missing.maFile'), e => e.reason === 2);
});

test('Steam QR fetch respects precise IDs and trade targets a successful business response', async () => {
  const requests = [];
  const responses = [
    '{"response":{"device_friendly_name":"Fixture browser","city":"Tokyo"}}',
    '{"success":false}', '{"success":true}',
  ];
  const client = new otp.SteamClient(new otp.SteamTransport({
    async send(request) {
      requests.push(request);
      return { statusCode: 200, text: responses.shift(), headers: {} };
    },
  }));
  const qr = otp.parseSteamQrChallenge('https://s.team/q/1/9007199254740993');
  assert.equal(qr.clientId, 9007199254740993n);
  assert.equal(otp.parseSteamQrChallenge('https://s.team/q/1/18446744073709551616'), undefined);
  const info = await client.getQrLoginInfo('synthetic-device-access', qr);
  assert.equal(info.deviceName, 'Fixture browser');
  assert.equal(info.location, 'Tokyo');
  const token = otp.parseSteamMaFile(raw, now);
  const auth = token.SteamAuth;
  const items = [{ id: '1', nonce: '2' }];
  await assert.rejects(client.respondConfirmations(BigInt(id), 'synthetic-device-access',
    auth.identitySecret, auth.deviceId, items, 'allow', now, auth.sessionId));
  await client.respondConfirmations(BigInt(id), 'synthetic-device-access',
    auth.identitySecret, auth.deviceId, items, 'cancel', now, auth.sessionId);
  assert.equal(requests.length, 3);
  assert.match(requests[1].headers.Cookie, /sessionid=synthetic-session/);
});
