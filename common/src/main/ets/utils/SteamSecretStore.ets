import { NamedSecretStore } from './StoragePorts';
import { AssetSecretStore } from './AssetSecretStore';
import { joinSecretChunks, splitSecretChunks, SteamAuth } from './SteamAuth';

const ALIAS_PREFIX = 'opt_steam_sec_';
const LEGACY_REFRESH_CHUNKS = 8;
const MAX_BUNDLE_CHUNKS = 12;

class SteamStoredSecrets {
  identitySecret: string = '';
  revocationCode: string = '';
  refreshToken: string = '';
  secret1: string = '';
  sessionId: string = '';

  constructor(auth: SteamAuth) {
    this.identitySecret = auth.identitySecret;
    this.revocationCode = auth.revocationCode;
    this.refreshToken = auth.refreshToken;
    this.secret1 = auth.secret1;
    this.sessionId = auth.sessionId;
  }
}

/**
 * ASSET 保存高权限凭证。更新时写入另一个槽，最后由 KV 事务切换引用。
 * 即使分片写入或 KV 提交中断，旧令牌仍读取旧槽中的完整凭证。
 */
export class SteamSecretStore {
  private static instance: SteamSecretStore;
  private assets: NamedSecretStore = AssetSecretStore.getInstance();

  private constructor() {}

  public static getInstance(): SteamSecretStore {
    if (!SteamSecretStore.instance) {
      SteamSecretStore.instance = new SteamSecretStore();
    }
    return SteamSecretStore.instance;
  }

  useBackendForTest(assets: NamedSecretStore): void {
    this.assets = assets;
  }

  private alias(tokenUUID: string, field: string): string {
    return `${ALIAS_PREFIX}${tokenUUID}_${field}`;
  }

  private slotAlias(tokenUUID: string, slot: number): string {
    return this.alias(tokenUUID, `bundle_${slot}`);
  }

  private async write(alias: string, value: string): Promise<void> {
    if (!(await this.assets.upsertNamedSecret(alias, value))) {
      throw new Error('Could not save Steam credentials to ASSET');
    }
  }

  /** 返回可提交到 KV 的本地引用。-1 表示此令牌没有持久凭证。 */
  async stage(tokenUUID: string, auth: SteamAuth, currentSlot: number): Promise<number> {
    if (!auth.hasStoredSecrets()) {
      return -1;
    }
    const slot: number = currentSlot === 1 ? 2 : 1;
    const prefix: string = this.slotAlias(tokenUUID, slot);
    const chunks: string[] = splitSecretChunks(JSON.stringify(new SteamStoredSecrets(auth)));
    if (chunks.length > MAX_BUNDLE_CHUNKS) {
      throw new Error('Steam credentials exceed ASSET capacity');
    }
    try {
      for (let i = 0; i < chunks.length; i++) {
        await this.write(`${prefix}_${i}`, chunks[i]);
      }
      await this.write(prefix, chunks.length.toString());
    } catch (_) {
      await this.discard(tokenUUID, slot);
      throw new Error('Could not save Steam credentials to ASSET');
    }
    return slot;
  }

  async load(tokenUUID: string, auth: SteamAuth): Promise<void> {
    if (auth.assetSlot === 0) {
      await this.loadLegacy(tokenUUID, auth);
      return;
    }
    if (auth.assetSlot < 0) {
      return;
    }
    const prefix: string = this.slotAlias(tokenUUID, auth.assetSlot);
    const count: number = Number(await this.assets.queryNamedSecret(prefix));
    if (!Number.isInteger(count) || count < 1 || count > MAX_BUNDLE_CHUNKS) {
      return;
    }
    const chunks: string[] = [];
    for (let i = 0; i < count; i++) {
      const value: string | null = await this.assets.queryNamedSecret(`${prefix}_${i}`);
      if (value === null || value.length === 0) {
        return;
      }
      chunks.push(value);
    }
    let stored: SteamStoredSecrets;
    try {
      stored = JSON.parse(joinSecretChunks(chunks)) as SteamStoredSecrets;
    } catch (_) {
      return;
    }
    if (stored === null || typeof stored.identitySecret !== 'string' ||
      typeof stored.revocationCode !== 'string' || typeof stored.refreshToken !== 'string' ||
      typeof stored.secret1 !== 'string' || typeof stored.sessionId !== 'string') {
      return;
    }
    auth.identitySecret = stored.identitySecret;
    auth.revocationCode = stored.revocationCode;
    auth.refreshToken = stored.refreshToken;
    auth.secret1 = stored.secret1;
    auth.sessionId = stored.sessionId;
  }

  private async loadLegacy(tokenUUID: string, auth: SteamAuth): Promise<void> {
    const identity: string | null = await this.assets.queryNamedSecret(this.alias(tokenUUID, 'id'));
    const revocation: string | null = await this.assets.queryNamedSecret(this.alias(tokenUUID, 'rev'));
    if (identity !== null && identity.length > 0) {
      auth.identitySecret = identity;
    }
    if (revocation !== null && revocation.length > 0) {
      auth.revocationCode = revocation;
    }
    const chunks: string[] = [];
    for (let i = 0; i < LEGACY_REFRESH_CHUNKS; i++) {
      const value: string | null = await this.assets.queryNamedSecret(this.alias(tokenUUID, `rt_${i}`));
      if (value === null) {
        break;
      }
      chunks.push(value);
    }
    const refresh: string = joinSecretChunks(chunks);
    if (refresh.length > 0) {
      auth.refreshToken = refresh;
    }
  }

  /** 清理未提交或已被替换的槽。失败由 ASSET 层记录，当前 KV 引用保持可用。 */
  async discard(tokenUUID: string, slot: number): Promise<void> {
    if (slot < 0) {
      return;
    }
    if (slot === 0) {
      await this.assets.removeNamedSecret(this.alias(tokenUUID, 'id'));
      await this.assets.removeNamedSecret(this.alias(tokenUUID, 'rev'));
      for (let i = 0; i < LEGACY_REFRESH_CHUNKS; i++) {
        await this.assets.removeNamedSecret(this.alias(tokenUUID, `rt_${i}`));
      }
      return;
    }
    const prefix: string = this.slotAlias(tokenUUID, slot);
    await this.assets.removeNamedSecret(prefix);
    for (let i = 0; i < MAX_BUNDLE_CHUNKS; i++) {
      await this.assets.removeNamedSecret(`${prefix}_${i}`);
    }
  }

  async remove(tokenUUID: string): Promise<void> {
    await this.discard(tokenUUID, 0);
    await this.discard(tokenUUID, 1);
    await this.discard(tokenUUID, 2);
  }
}
