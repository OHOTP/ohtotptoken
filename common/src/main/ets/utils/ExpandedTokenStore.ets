import { AppStorageV2 } from '@kit.ArkUI';

/**
 * 令牌卡片展开状态：任一时刻最多一个令牌处于展开态。
 * 放在组件外部，LazyForEach 回收重建或切换全屏页面后仍能按 UUID 恢复。
 */
@ObservedV2
export class ExpandedTokenState {
  @Trace uuid: string = '';
}

export class ExpandedTokenStore {
  private static instance: ExpandedTokenStore = new ExpandedTokenStore();
  readonly state: ExpandedTokenState = AppStorageV2.connect(ExpandedTokenState, () => new ExpandedTokenState())!;

  static getInstance(): ExpandedTokenStore {
    return ExpandedTokenStore.instance;
  }

  /** 展开指定令牌；传空串即全部收起。 */
  setExpanded(uuid: string): void {
    if (this.state.uuid !== uuid) {
      this.state.uuid = uuid;
    }
  }

  isExpanded(uuid: string): boolean {
    return uuid !== '' && this.state.uuid === uuid;
  }

  /** 令牌被删除或因分组过滤不可见时，清理指向它的展开状态。 */
  clearIfMissing(presentUuids: string[]): void {
    if (this.state.uuid !== '' && !presentUuids.includes(this.state.uuid)) {
      this.state.uuid = '';
    }
  }
}
