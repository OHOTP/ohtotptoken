import { AppStorageV2 } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { KvManager } from './KvManager';
import { TokenGroupKvBackend } from './StoragePorts';
import { AppPreference, PREF_KEYS } from './AppPreference';

export const ALL_TOKEN_GROUPS: string = '__all__';
export const FAVORITE_TOKEN_GROUP: string = '__favorites__';
/** 持久化「未分组」筛选的标记（内存里用空字符串表示，空串无法区分"未设置"） */
const PERSIST_UNGROUPED: string = '__ungrouped__';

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
    // 启动阶段只做内存自愈，**不回写偏好**：
    // KV 首次读取可能瞬时为空或失败，此时若把「无效选择」回写，
    // 会把用户上次选的分组永久清掉（表现为重启后总是回到「全部令牌」）。
    this.reconcileSelection(false);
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
    // 「未分组」在内存里是空串，持久化时换成专用标记，避免与「未设置」混淆
    const value: string = this.state.selectedId === '' ? PERSIST_UNGROUPED : this.state.selectedId;
    AppPreference.setPreference(PREF_KEYS.TOKEN_GROUP_SELECTED_ID, value);
  }

  /**
   * 从偏好恢复上次显示的分组。
   * 仅在存在有效持久化值时才覆盖（'' 表示「全部令牌」，与内存默认值一致）；
   * 无持久化值时保留当前内存选择，便于测试/降级场景。
   */
  private restoreSelection(): void {
    const stored = AppPreference.getPreference(PREF_KEYS.TOKEN_GROUP_SELECTED_ID);
    if (typeof stored === 'string' && stored.length > 0) {
      this.state.selectedId = stored === PERSIST_UNGROUPED ? '' : stored;
    }
  }

  /**
   * 校正选中分组。
   * @param persist 是否把校正结果回写偏好；启动加载时为 false，避免瞬时的空分组列表覆盖用户选择。
   *                且仅在分组列表非空（确认读取成功）时才认为选择确实失效。
   */
  private reconcileSelection(persist: boolean = true): void {
    const isCustomGroup: boolean = this.state.selectedId !== ALL_TOKEN_GROUPS &&
      this.state.selectedId !== FAVORITE_TOKEN_GROUP && this.state.selectedId !== '';
    if (!isCustomGroup) {
      return;
    }
    if (this.state.groups.length === 0) {
      // 分组列表不可用（首次 KV 读取失败/尚未就绪）：只在内存回落，**不覆盖持久化值**
      this.state.selectedId = ALL_TOKEN_GROUPS;
      return;
    }
    if (!this.state.groups.some(group => group.id === this.state.selectedId)) {
      this.state.selectedId = ALL_TOKEN_GROUPS;
      if (persist) {
        this.persistSelection();
      }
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
