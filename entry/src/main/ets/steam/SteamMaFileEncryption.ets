import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { bytesToUtf8 } from './SteamCrypto';
import { readSdaCiphertext, SdaEncryptionParameters, SteamMaFileError, SteamMaFileFailure } from './SteamMaFileImport';

type SdaDecrypt = (encrypted: Uint8Array, password: string, params: SdaEncryptionParameters) => Promise<Uint8Array>;

async function decryptSdaBytes(encrypted: Uint8Array, password: string,
  params: SdaEncryptionParameters): Promise<Uint8Array> {
  const spec: cryptoFramework.PBKDF2Spec = {
    algName: 'PBKDF2',
    password: password,
    salt: params.salt,
    iterations: 50000,
    keySize: 32
  };
  const rawKey = await cryptoFramework.createKdf('PBKDF2|SHA1').generateSecret(spec);
  const key = await cryptoFramework.createSymKeyGenerator('AES256').convertKey(rawKey);
  const cipher = cryptoFramework.createCipher('AES256|CBC|PKCS7');
  const iv: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: params.iv } };
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, iv);
  const plaintext = await cipher.doFinal({ data: encrypted });
  return plaintext.data;
}

/** SDA FileEncryptor compatibility. The passphrase and plaintext live only in memory. */
export async function decryptSdaMaFile(content: string, password: string,
  params: SdaEncryptionParameters, decrypt: SdaDecrypt = decryptSdaBytes): Promise<string> {
  const encrypted = readSdaCiphertext(content);
  if (password.length === 0) {
    throw new SteamMaFileError(SteamMaFileFailure.Decryption);
  }
  try {
    return bytesToUtf8(await decrypt(encrypted, password, params));
  } catch (_) {
    throw new SteamMaFileError(SteamMaFileFailure.Decryption);
  }
}
