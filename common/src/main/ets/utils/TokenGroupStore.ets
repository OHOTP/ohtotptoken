import { AppStorageV2 } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { KvManager } from './KvManager';
import { TokenGroupKvBackend } from './StoragePorts';
import { AppPreference, PREF_KEYS } from './AppPreference';

export const ALL_TOKEN_GROUPS: string = '__all__';
export const FAVORITE_TOKEN_GROUP: string = '__favorites__';

// TokenGroupKvBackend 已并入 StoragePorts 端口族（Phase 2）；
// 通过 common/Index 的 `export * from StoragePorts` 继续按原名导出。

export class TokenGroup {
  id: string = '';
  name: string = '';
  color?: number;
  constructor(id: string, name: string, color?: number) {
    this.id = id;
    this.name = name;
    // 兼容颜色工具返回的有符号 ARGB，统一以无符号 32 位值保存。
    // 旧目录无颜色时继续使用系统强调色；忽略备份中的非法颜色。
    this.color = typeof color === 'number' && Number.isInteger(color) &&
      color >= -0x80000000 && color <= 0xFFFFFFFF ? color >>> 0 : undefined;
  }
}

@ObservedV2
export class TokenGroupState {
  @Trace groups: TokenGroup[] = [];
  @Trace selectedId: string = ALL_TOKEN_GROUPS;
}

/** 分组目录与令牌一起存入加密 KV；数组顺序就是显示顺序。 */
export class TokenGroupStore {
  private static instance: TokenGroupStore = new TokenGroupStore();
  private readonly key: string = '_token_groups_v1';
  private kvBackend: TokenGroupKvBackend = KvManager.getInstance();
  readonly state: TokenGroupState = AppStorageV2.connect(TokenGroupState, () => new TokenGroupState())!;

  static getInstance(): TokenGroupStore {
    return TokenGroupStore.instance;
  }

  /** 测试注入：LocalUnit 下 distributedKVStore 不可用，替换为内存后端。 */
  useKvBackendForTest(kv: TokenGroupKvBackend): void {
    this.kvBackend = kv;
  }

  async load(): Promise<void> {
    const groups = await this.kvBackend.getValue<TokenGroup[]>(this.key) ?? [];
    this.state.groups = groups.map(group => new TokenGroup(group.id, group.name, group.color));
    this.restoreSelection();
    this.reconcileSelection();
  }

  /**
   * 选中分组并持久化：下次启动默认显示该分组。
   * 调用方（令牌页）在用户切换分组时使用本方法，而不是直接改 state。
   */
  selectGroup(id: string): void {
    if (this.state.selectedId === id) {
      return;
    }
    this.state.selectedId = id;
    this.persistSelection();
  }

  private persistSelection(): void {
    AppPreference.setPreference(PREF_KEYS.TOKEN_GROUP_SELECTED_ID, this.state.selectedId);
  }

  /**
   * 从偏好恢复上次显示的分组。
   * 仅在存在有效持久化值时才覆盖（'' 表示「全部令牌」，与内存默认值一致）；
   * 无持久化值时保留当前内存选择，便于测试/降级场景。
   */
  private restoreSelection(): void {
    const stored = AppPreference.getPreference(PREF_KEYS.TOKEN_GROUP_SELECTED_ID);
    if (typeof stored === 'string' && stored.length > 0) {
      this.state.selectedId = stored;
    }
  }

  private reconcileSelection(): void {
    const previous: string = this.state.selectedId;
    if (this.state.selectedId !== ALL_TOKEN_GROUPS && this.state.selectedId !== FAVORITE_TOKEN_GROUP &&
      this.state.selectedId !== '' &&
      !this.state.groups.some(group => group.id === this.state.selectedId)) {
      this.state.selectedId = ALL_TOKEN_GROUPS;
    }
    // 分组被删除等导致回落时同步持久化，避免下次启动仍然指向已删除分组
    if (previous !== this.state.selectedId) {
      this.persistSelection();
    }
  }

  private async save(groups: TokenGroup[]): Promise<void> {
    await this.kvBackend.setValue(this.key, groups);
    this.state.groups = groups;
    this.reconcileSelection();
  }

  isValidName(name: string, exceptId: string = ''): boolean {
    const trimmed = name.trim();
    return trimmed.length > 0 && trimmed.length <= 24 &&
      !this.state.groups.some(group => group.id !== exceptId && group.name.toLowerCase() === trimmed.toLowerCase());
  }

  async renameOrCreate(name: string, id: string = '', color?: number): Promise<void> {
    if (!this.isValidName(name, id)) {
      throw new Error('Invalid group name');
    }
    const groups = this.state.groups.map(group => new TokenGroup(group.id,
      group.id === id ? name.trim() : group.name, group.id === id ? (color ?? group.color) : group.color));
    if (id === '') {
      groups.push(new TokenGroup(util.generateRandomUUID(), name.trim(), color));
    }
    await this.save(groups);
  }

  async remove(id: string): Promise<void> {
    await this.save(this.state.groups.filter(group => group.id !== id));
  }

  async move(id: string, direction: number): Promise<void> {
    const groups = [...this.state.groups];
    const from = groups.findIndex(group => group.id === id);
    const to = from + direction;
    if (from < 0 || to < 0 || to >= groups.length) {
      return;
    }
    const group = groups[from];
    groups.splice(from, 1);
    groups.splice(to, 0, group);
    await this.save(groups);
  }

  /** 恢复采用 ID 合并，不覆盖本地目录或更改现有令牌归属。旧备份不含目录。 */
  async merge(groups: TokenGroup[] | undefined): Promise<void> {
    if (!Array.isArray(groups) || groups.length === 0) {
      return;
    }
    const merged = [...this.state.groups];
    for (const group of groups) {
      if (typeof group.id === 'string' && group.id !== '' && group.id !== ALL_TOKEN_GROUPS && group.id !== FAVORITE_TOKEN_GROUP &&
        typeof group.name === 'string' && group.name.trim().length > 0 &&
        !merged.some(existing => existing.id === group.id)) {
        merged.push(new TokenGroup(group.id, group.name.trim().slice(0, 24), group.color));
      }
    }
    await this.save(merged);
  }
}
