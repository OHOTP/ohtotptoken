import { dialogSystemMaterial, SettingHiddenTokenStyle, SettingHiddenTokenType, TokenGroup, TokenGroupStore,
  showSnackBar, SnackBarNotifyType, ExpandedTokenState, ExpandedTokenStore } from 'common';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { nowUnixSeconds, otpType, TokenConfig } from 'common';
import { convertToken2URI, copyText, generateOTP } from 'common';
import { TokenIcon } from 'uikit';
import { SteamUtils } from 'common';
import { AppPreference, TokenPreference, EVENT_NAMES, PREF_KEYS,
  SettingTokenProgressType, SettingTokenSeparator } from 'common';
import { AppStorageV2, curves, SymbolGlyphModifier } from '@kit.ArkUI';
import { QRCodeDialog } from 'uikit';
import { AppWindowInfo } from 'common';
import { TokenStore } from 'common';
import { ConfigurationConstant, common } from '@kit.AbilityKit';
import { CommonConstants } from 'common';
import { AppFonts } from 'common';

import { MaterialTheme } from './MaterialTheme';
import { NfcSessionTokens } from '../oath/NfcSessionTokens';
import { canRevokeSteamAuthenticator, canScanSteamLogin, canUseSteamAccountFeatures, steamApproveQrLogin,
  steamConfirmRevoke } from '../utils/SteamActions';

let tkStore = TokenStore.getInstance();

/** 「点按显示」形态下各令牌的揭示状态（按 UUID 记录，列表回收重建后仍保留） */
const tokenRevealedMap: Map<string, boolean> = new Map<string, boolean>();

@Preview
@ComponentV2
export struct TokenItem {
  @Require @Param Config: TokenConfig = new TokenConfig();
  @Event Update: (conf: TokenConfig) => Promise<boolean> = async () => false;
  @Event Edit: (conf: TokenConfig) => void = () => {};
  @Event Select: (conf: TokenConfig) => void = () => {};
  @Param sortMode: boolean = false;
  @Param multiSelectMode: boolean = false;
  @Param multiSelectBusy: boolean = false;
  @Event onToggleSelection: (conf: TokenConfig) => void = () => {};
  @Param selectionMode: boolean = false;
  @Param selected: boolean = false;
  @Param hdsCardMode: boolean = false;

  @Local token_preference: TokenPreference = AppStorageV2.connect(TokenPreference) as TokenPreference;
  @Local window: AppWindowInfo = AppStorageV2.connect(AppWindowInfo) as AppWindowInfo;

  @Local TokenNumber: string = '000000';
  @Local TokenNumberNext: string = '000000';
  @Local TokenCounter: string = '0';
  @Local TokenLeftPeriod: number = 0;
  @Local btn_hotp_clicked: number = 0;
  // 安全隐藏模式的展开态由全局状态驱动：任一时刻最多一个令牌展开。
  @Local expandedState: ExpandedTokenState = ExpandedTokenStore.getInstance().state;
  // 「点按显示」形态下的本卡揭示状态（按 UUID 记录，LazyForEach 回收后仍可恢复）
  @Local revealed: boolean = false;
  @Local previewDetailsVisible: boolean = false;
  @Local debugModeIsOn: boolean = AppPreference.getPreference(PREF_KEYS.DEBUG_MODE_ON) as boolean;
  @Local tokenCodeOpacity: number = 1;
  @Local tokenCodeOffsetY: number = 0;
  @Local tokenNumberWidth: number = 0;

  @Local menu_icon_trash: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.trash')).fontSize('22vp').fontColor([Color.Red]);
  @Local menu_icon_slash: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.icloud_slash')).fontSize('22vp');
  @Local menu_icon_qrcode: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.qrcode')).fontSize('22vp');
  @Local menu_icon_qrcode_scan: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.line_viewfinder')).fontSize('22vp');
  @Local menu_icon_edit: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')).fontSize('22vp');
  @Local menu_icon_copy: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.doc_text_on_doc_text')).fontSize('22vp');
  @Local menu_icon_sort: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.list_bullet')).fontSize('22vp');

  @Local menu_icon_favorite: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.star')).fontSize('22vp');
  @Local menu_icon_favorite_remove: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.star_fill')).fontSize('22vp');
  @Local menu_icon_group: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.folder')).fontSize('22vp');

  private pendingMenuAction: (() => void) | undefined = undefined;

  private token_steps: number = 0;
  private tokenCodeInitialized: boolean = false;
  private tokenCodeAnimationVersion: number = 0;
  private onTimestampChangedHandler: (timestamp: number, force: boolean) => void = () => {};
  private onDebugModeChangedHandler: (isOn: boolean) => void = () => {};
  // 使用 AppStorage 获取 context，避免在 aboutToAppear（build 之前）调用 getUIContext()
  private appCtx: common.UIAbilityContext = AppStorage.get('appContext') as common.UIAbilityContext;

  @Computed
  get is_dark_mode() {
    return this.window.ColorMode == ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  /** 是否处于「安全隐藏」模式：验证码默认收起，点按卡片后向下展开。 */
  @Computed
  get hideTokenMode() {
    return this.token_preference.app_safety_hide_token_enable;
  }

  /** 当前卡片是否为全局唯一展开的那一张。 */
  @Computed
  get isExpanded(): boolean {
    return this.Config.TokenUUID !== '' && this.expandedState.uuid === this.Config.TokenUUID;
  }

  /** 隐藏令牌形态：展开卡片（默认）/ 点按显示（旧版灰点） */
  @Computed
  get hiddenTokenStyle(): number {
    return this.token_preference.app_appearance_hidden_token_style ?? SettingHiddenTokenStyle.EXPAND;
  }

  /** 是否使用「点按显示」形态 */
  @Computed
  get tapRevealStyle(): boolean {
    return this.hiddenTokenStyle === SettingHiddenTokenStyle.TAP_REVEAL;
  }

  @Computed
  get token_color_normal() {
    return this.is_dark_mode ?
    this.token_preference.app_appearance_token_color_dark : this.token_preference.app_appearance_token_color;
  }

  @Computed
  get token_color_expiring() {
    return this.is_dark_mode ?
    this.token_preference.app_appearance_token_next_color_dark : this.token_preference.app_appearance_token_next_color;
  }

  @Computed
  get hotp_next_btn_color() {
    return this.is_dark_mode ?
      this.token_preference.app_appearance_token_counter_dark_color_end :
      this.token_preference.app_appearance_token_counter_light_color_end;
  }

  @Computed
  get token_color_change_threshold() {
    return this.token_preference.app_appearance_token_counter_next_margin;
  }

  @Computed
  get token_progress_color_normal(): LinearGradient {
    return new LinearGradient(
      [
        {
          color: this.is_dark_mode ?
          this.token_preference.app_appearance_token_counter_dark_color_start :
          this.token_preference.app_appearance_token_counter_light_color_start,
          offset: 0
        },
        {
          color: this.is_dark_mode ?
          this.token_preference.app_appearance_token_counter_dark_color_end :
          this.token_preference.app_appearance_token_counter_light_color_end,
          offset: 1
        },
      ]);
  }

  @Computed
  get token_progress_color_near_next(): LinearGradient {
    return new LinearGradient(
      [
        {
          color: this.is_dark_mode ?
          this.token_preference.app_appearance_token_counter_next_dark_color_start :
          this.token_preference.app_appearance_token_counter_next_light_color_start,
          offset: 0
        },
        {
          color: this.is_dark_mode ?
          this.token_preference.app_appearance_token_counter_next_dark_color_end :
          this.token_preference.app_appearance_token_counter_next_light_color_end,
          offset: 1
        },
      ]);
  }

  @Builder
  TextContentBuilder() {
    Column() {
      // DEBUG 排名并入首行，避免在固定高度卡片的验证码区新增一行并挤出计时环。
      Text(this.debugModeIsOn ?
        `${this.Config.RankScore} · ${this.token_preference.app_appearance_swap_host_user_enable ? this.Config.TokenName : this.Config.TokenIssuer}` :
        (this.token_preference.app_appearance_swap_host_user_enable ? this.Config.TokenName : this.Config.TokenIssuer))
        .fontSize(this.token_preference.app_appearance_issuer_font_size)
        .fontWeight(this.token_preference.app_appearance_issuer_font_weight)
        .fontColor($r('app.color.str_main'))
        .textOverflow({ overflow: TextOverflow.MARQUEE })
        .maxLines(1)
      Text(this.token_preference.app_appearance_swap_host_user_enable ? this.Config.TokenIssuer : this.Config.TokenName)
        .fontSize(this.token_preference.app_appearance_user_name_font_size)
        .fontWeight(this.token_preference.app_appearance_user_name_font_weight)
        .fontColor($r('app.color.str_gray'))
        .textOverflow({ overflow: TextOverflow.MARQUEE })
        .maxLines(1)
    }
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * Config 引用变化时重新计算令牌内容（@Monitor 为 V2 监听器，仅在值变化后触发）。
   * 注意：LazyForEach 复用组件场景下 @Param 不会重新赋值，@Monitor 可能不触发，
   * 因此还依赖 NFC_EXTERNAL_TOKENS_CHANGED 事件驱动刷新（见 onNfcExternalTokensChanged）。
   */
  @Monitor("Config")
  onConfigChanged(monitor: IMonitor): void {
    hilog.info(0xFF00, 'TokenItem', `onConfigChanged triggered uuid=${this.Config.TokenUUID} issuer=${this.Config.TokenIssuer} name=${this.Config.TokenName}`);
    this.updateToken();
  }

  /**
   * 事件驱动刷新：外部令牌会话存储变更时，直接按 TokenUUID 查找最新令牌并刷新验证码。
   * 不依赖 @Param 重新赋值（LazyForEach 复用组件时不更新 @Param）。
   */
  private onNfcExternalTokensChangedHandler: () => void = () => {};
  onNfcExternalTokensChanged(): void {
    if (this.Config.TokenType !== otpType.NFC_external) {
      return;
    }
    const latest = NfcSessionTokens.getInstance().getTokens().find((t) => t.TokenUUID === this.Config.TokenUUID);
    if (latest !== undefined) {
      const newCode = latest.TokenExternalCode ?? '';
      if (newCode !== this.TokenNumber) {
        this.updateDisplayedTokenCodes(newCode, '');
        hilog.info(0xFF00, 'TokenItem', `event refresh uuid=${this.Config.TokenUUID}`);
      }
    }
  }

  aboutToAppear(): void {
    // 恢复「点按显示」形态下的揭示状态（LazyForEach 回收重建后仍然保留）
    this.revealed = tokenRevealedMap.get(this.Config.TokenUUID) ?? false;
    this.onTimestampChangedHandler = (timestamp: number, force: boolean): void => this.onTimestampChanged(timestamp, force);
    // 使用 AppStorage 获取的 context 注册事件，避免 aboutToAppear 阶段调用 getUIContext()
    this.appCtx.eventHub?.on(EVENT_NAMES.TIMESTAMP_CHANGED, this.onTimestampChangedHandler);
    this.onNfcExternalTokensChangedHandler = (): void => this.onNfcExternalTokensChanged();
    this.appCtx.eventHub?.on(EVENT_NAMES.NFC_EXTERNAL_TOKENS_CHANGED, this.onNfcExternalTokensChangedHandler);
    this.onDebugModeChangedHandler = (isOn: boolean): void => {
      this.debugModeIsOn = isOn;
    };
    this.appCtx.eventHub?.on(EVENT_NAMES.DEBUG_MODE_CHANGED, this.onDebugModeChangedHandler);
    this.updateToken();
  }

  aboutToDisappear(): void {
    this.appCtx.eventHub?.off(EVENT_NAMES.TIMESTAMP_CHANGED, this.onTimestampChangedHandler);
    this.appCtx.eventHub?.off(EVENT_NAMES.NFC_EXTERNAL_TOKENS_CHANGED, this.onNfcExternalTokensChangedHandler);
    this.appCtx.eventHub?.off(EVENT_NAMES.DEBUG_MODE_CHANGED, this.onDebugModeChangedHandler);
  }

  private onContextMenuWillAppear(): void {
    this.pendingMenuAction = undefined;
    this.previewDetailsVisible = false;
  }

  private onContextMenuDidAppear(): void {
    // 共享容器扩展完成后再淡入元数据，避免内容先于容器尺寸变化出现。
    this.getUIContext().animateTo({ duration: 160, curve: Curve.EaseOut }, () => {
      this.previewDetailsVisible = true;
    });
  }

  private onContextMenuWillDisappear(): void {
    this.getUIContext().animateTo({ duration: 100, curve: Curve.EaseIn }, () => {
      this.previewDetailsVisible = false;
    });
  }

  private requestContextMenuAction(action: () => void): void {
    this.pendingMenuAction = action;
    this.previewDetailsVisible = false;
    // close() 只发起关闭；业务动作统一等待 onDidDisappear，避免与退出动效重叠。
    this.getUIContext().getContextMenuController().close();
  }

  private onContextMenuDidDisappear(): void {
    const action = this.pendingMenuAction;
    this.pendingMenuAction = undefined;
    if (action !== undefined) {
      action();
    }
  }

  private tokenTypeName(): string {
    if (this.Config.TokenType === otpType.HOTP) {
      return 'HOTP';
    }
    if (this.Config.TokenType === otpType.Forti) {
      return 'FortiToken';
    }
    if (this.Config.TokenType === otpType.Steam) {
      return 'Steam';
    }
    if (this.Config.TokenType === otpType.NFC_external) {
      return 'NFC OATH';
    }
    return 'TOTP';
  }

  onTimestampChanged(timestamp: number, force: boolean): void {
    if (this.Config.TokenType !== otpType.HOTP && this.Config.TokenType !== otpType.NFC_external) {
      this.token_steps = Math.floor(timestamp / this.Config.TokenPeriod);
      this.TokenLeftPeriod = this.Config.TokenPeriod - timestamp % this.Config.TokenPeriod;
      if (this.TokenLeftPeriod == this.Config.TokenPeriod || force) {
        this.updateTOTPToken();
      }
    }
  }

  updateToken() {
    if (this.Config === undefined) {
      return;
    }
    if (this.Config.TokenType == otpType.NFC_external) {
      // 外部令牌静态展示：直接显示卡片读取的验证码，不参与计时计算
      this.updateDisplayedTokenCodes(this.Config.TokenExternalCode ?? '', '', false);
      hilog.info(0xFF00, 'TokenItem', `updateToken external uuid=${this.Config.TokenUUID} issuer=${this.Config.TokenIssuer} name=${this.Config.TokenName}`);
      return;
    }
    if (this.Config.TokenType == otpType.HOTP) {
      this.updateHOTPToken();
    } else {
      const timestamp = nowUnixSeconds();
      this.onTimestampChanged(timestamp, true);
    }
  }

  private updateDisplayedTokenCodes(current: string, next: string, animateChange: boolean = true): void {
    if (!this.tokenCodeInitialized || !animateChange || this.TokenNumber === current) {
      this.tokenCodeAnimationVersion++;
      this.TokenNumber = current;
      this.TokenNumberNext = next;
      this.tokenCodeOpacity = 1;
      this.tokenCodeOffsetY = 0;
      this.tokenCodeInitialized = true;
      return;
    }

    const animationVersion = ++this.tokenCodeAnimationVersion;
    const uiContext = this.getUIContext();
    uiContext.animateTo({
      duration: 90,
      curve: Curve.EaseIn,
      onFinish: () => {
        if (animationVersion !== this.tokenCodeAnimationVersion) {
          return;
        }
        this.TokenNumber = current;
        this.TokenNumberNext = next;
        uiContext.animateTo({
          curve: curves.interpolatingSpring(0, 1, 342, 38)
        }, () => {
          this.tokenCodeOpacity = 1;
          this.tokenCodeOffsetY = 0;
        });
      }
    }, () => {
      this.tokenCodeOpacity = 0;
      this.tokenCodeOffsetY = -6;
    });
  }

  updateHOTPToken() {
    this.TokenCounter = this.Config.TokenCounter.toString();
    this.updateDisplayedTokenCodes(
      generateOTP(this.Config, this.Config.TokenCounter).toString().padStart(this.Config.TokenDigits, '0'),
      generateOTP(this.Config, this.Config.TokenCounter + 1).toString().padStart(this.Config.TokenDigits, '0'));
  }

  updateTOTPToken() {
    let int_code = generateOTP(this.Config, this.token_steps);
    let int_code_next = generateOTP(this.Config, this.token_steps + 1);
    if (this.Config.TokenType === otpType.Steam) {
      this.updateDisplayedTokenCodes(
        SteamUtils.SteamTokenFromTOTP(int_code), SteamUtils.SteamTokenFromTOTP(int_code_next));
    } else {
      this.updateDisplayedTokenCodes(
        int_code.toString().padStart(this.Config.TokenDigits, '0'),
        int_code_next.toString().padStart(this.Config.TokenDigits, '0'));
    }
  }

  @Builder
  TokenIconBuilder() {
    TokenIcon({ issuer: this.Config.TokenIssuer, icon_path: this.Config.TokenIconPath })
      .padding({ left: $r('sys.float.ohos_id_text_overlay_menu_button_padding_left'), right: $r('sys.float.ohos_id_text_overlay_menu_button_padding_right') })
  }

  /** 收起态的展开提示：不再占用验证码位置，仅给出可点按的视觉线索。 */
  @Builder
  ExpandIndicator() {
    SymbolGlyph(this.isExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
      .fontSize(24)
      .fontColor([$r('sys.color.icon_secondary')])
      .padding({ left: $r('sys.float.ohos_id_text_overlay_menu_button_padding_left'), right: $r('sys.float.ohos_id_text_overlay_menu_button_padding_right') })
  }

  /** 「点按显示」形态下的灰色圆点 */
  @Builder
  HiddenTokenDot(size: number) {
    Circle({ width: size, height: size })
      .fill(Color.Gray)
  }

  /** 旧版隐藏形态：按设置显示 4 个或 6 个灰色圆点 */
  @Builder
  HiddenTokenDots() {
    if (this.token_preference.app_appearance_hidden_token_type === SettingHiddenTokenType.COMPACT) {
      Row({ space: 6 }) {
        this.HiddenTokenDot(8)
        this.HiddenTokenDot(8)
        this.HiddenTokenDot(8)
        this.HiddenTokenDot(8)
      }
      .padding({ left: $r('sys.float.ohos_id_text_overlay_menu_button_padding_left'), right: $r('sys.float.ohos_id_text_overlay_menu_button_padding_right') })
    } else {
      Row({ space: 10 }) {
        Row({ space: 4 }) {
          this.HiddenTokenDot(6)
          this.HiddenTokenDot(6)
          this.HiddenTokenDot(6)
        }
        Row({ space: 4 }) {
          this.HiddenTokenDot(6)
          this.HiddenTokenDot(6)
          this.HiddenTokenDot(6)
        }
      }
      .padding({ left: $r('sys.float.ohos_id_text_overlay_menu_button_padding_left'), right: $r('sys.float.ohos_id_text_overlay_menu_button_padding_right') })
    }
  }

  @Builder
  TokenProgressBuilder() {
    Stack() {
      Text(this.TokenLeftPeriod.toString())
      if (this.token_preference.app_appearance_token_progress_type === SettingTokenProgressType.SCALE_RING) {
        Progress({ value: this.TokenLeftPeriod, total: this.Config.TokenPeriod, type: ProgressType.ScaleRing })
          .style({ strokeWidth: 8, scaleCount: this.Config.TokenPeriod, scaleWidth: 1 })
          .width(40)
          .height(40)
          .color(this.TokenLeftPeriod <= this.token_color_change_threshold ?
            (this.is_dark_mode ?
              this.token_preference.app_appearance_token_counter_next_dark_color_end :
              this.token_preference.app_appearance_token_counter_next_light_color_end) :
            (this.is_dark_mode ?
              this.token_preference.app_appearance_token_counter_dark_color_end :
              this.token_preference.app_appearance_token_counter_light_color_end))
      } else {
        Progress({ value: this.TokenLeftPeriod, total: this.Config.TokenPeriod, type: ProgressType.Ring })
          .style({ strokeWidth: 8 })
          .width(40)
          .height(40)
          .color(this.TokenLeftPeriod <= this.token_color_change_threshold ?
            this.token_progress_color_near_next :
            this.token_progress_color_normal)
      }
    }
  }

  private tokenCodeGroups(code: string): string[] {
    // 仅拆分显示，原始验证码仍用于复制和计算。
    if (this.token_preference.app_appearance_token_separator === SettingTokenSeparator.NONE ||
      (code.length !== 4 && code.length !== 6 && code.length !== 8)) {
      return [code];
    }
    const midpoint = code.length / 2;
    return [code.substring(0, midpoint), code.substring(midpoint)];
  }

  /** 验证码分组的字间距（按字号推导） */
  private codeGroupSpace(size: number): number {
    return this.token_preference.app_appearance_token_separator === SettingTokenSeparator.SPACE ?
    size * 0.33 : Math.min(4, size * 0.13);
  }

  /** 当前验证码颜色：临近过期时高亮 */
  private currentCodeColor(): ResourceColor {
    if (this.TokenLeftPeriod <= this.token_color_change_threshold &&
      this.Config.TokenType !== otpType.HOTP && this.Config.TokenType !== otpType.NFC_external) {
      return this.token_color_expiring;
    }
    return this.token_color_normal;
  }

  /**
   * 当前验证码。
   *
   * **必须是无参 @Builder**：ArkUI 中 @Builder 按值传参时，参数来源的状态变化
   * 不会刷新 Builder 内的 UI（只有 Builder 体内直接读取的状态变量才会被追踪）。
   * 此前写作 `GroupedTokenCode(this.TokenNumber, size, weight, color)`，
   * 导致倒计时（直接读 @Local TokenLeftPeriod）正常刷新、验证码文本却停在首帧值。
   */
  @Builder
  CurrentTokenCode() {
    Row({ space: this.codeGroupSpace(this.token_preference.app_appearance_token_font_size) }) {
      ForEach(this.tokenCodeGroups(this.TokenNumber), (group: string, index: number) => {
        if (index > 0 && this.token_preference.app_appearance_token_separator === SettingTokenSeparator.DOT) {
          Circle({
            width: Math.min(4, this.token_preference.app_appearance_token_font_size * 0.2),
            height: Math.min(4, this.token_preference.app_appearance_token_font_size * 0.2)
          })
            .fill(this.currentCodeColor())
        }
        Text(group)
          .textAlign(TextAlign.End)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .maxLines(1)
          .fontColor(this.currentCodeColor())
          .fontSize(this.token_preference.app_appearance_token_font_size)
          .fontWeight(this.token_preference.app_appearance_token_font_weight)
          .fontFamily(AppFonts.CODE_FONT)
      }, (group: string, index: number) => `${index}:${group}`)
    }
    .alignItems(VerticalAlign.Center)
  }

  /** 下一个验证码（次要样式；同样无参，直接读 this.TokenNumberNext） */
  @Builder
  NextTokenCode() {
    Row({ space: this.codeGroupSpace(10) }) {
      ForEach(this.tokenCodeGroups(this.TokenNumberNext), (group: string, index: number) => {
        if (index > 0 && this.token_preference.app_appearance_token_separator === SettingTokenSeparator.DOT) {
          Circle({ width: 2, height: 2 })
            .fill($r('app.color.str_gray'))
        }
        Text(group)
          .textAlign(TextAlign.End)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .maxLines(1)
          .fontColor($r('app.color.str_gray'))
          .fontSize(10)
          .fontWeight(400)
          .fontFamily(AppFonts.CODE_FONT)
      }, (group: string, index: number) => `${index}:${group}`)
    }
    .alignItems(VerticalAlign.Center)
  }

  /** 展开行内联的「下一个验证码」：字号与当前验证码一致，颜色保持灰色。 */
  @Builder
  InlineNextTokenCode() {
    Row({ space: this.codeGroupSpace(this.token_preference.app_appearance_token_font_size) }) {
      ForEach(this.tokenCodeGroups(this.TokenNumberNext), (group: string, index: number) => {
        if (index > 0 && this.token_preference.app_appearance_token_separator === SettingTokenSeparator.DOT) {
          Circle({
            width: Math.min(4, this.token_preference.app_appearance_token_font_size * 0.2),
            height: Math.min(4, this.token_preference.app_appearance_token_font_size * 0.2)
          })
            .fill($r('app.color.str_gray'))
        }
        Text(group)
          .textAlign(TextAlign.End)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .maxLines(1)
          .fontColor($r('app.color.str_gray'))
          .fontSize(this.token_preference.app_appearance_token_font_size)
          .fontWeight(this.token_preference.app_appearance_token_font_weight)
          .fontFamily(AppFonts.CODE_FONT)
      }, (group: string, index: number) => `${index}:${group}`)
    }
    .alignItems(VerticalAlign.Center)
  }

  /** 当前码与下一个码之间的右箭头，灰色、字号与验证码一致。 */
  @Builder
  NextTokenArrow() {
    SymbolGlyph($r('sys.symbol.arrow_right'))
      .fontSize(this.token_preference.app_appearance_token_font_size)
      .fontColor([$r('app.color.str_gray')])
  }

  @Builder
  TokenCodeBuilder() {
    Column() {
      Row({ space: 4 }) {
        Column() {
          Row() {
            this.CurrentTokenCode()
          }
            .onAreaChange((_oldValue: Area, newValue: Area) => {
              const width = Number(newValue.width);
              if (width > 0 && width !== this.tokenNumberWidth) {
                this.tokenNumberWidth = width;
              }
            })
            .gesture(
              LongPressGesture()
                .onAction(() => {
                  copyText(this.TokenNumber, `token ${this.TokenNumber} `+ this.getUIContext().getHostContext()?.resourceManager.getStringSync($r('app.string.token_copied').id));
                })
            )
          if (this.Config.TokenType !== otpType.HOTP && this.Config.TokenType !== otpType.NFC_external &&
            this.token_preference.app_appearance_token_progress_type === SettingTokenProgressType.LINEAR) {
            Progress({ value: this.TokenLeftPeriod, total: this.Config.TokenPeriod, type: ProgressType.Linear })
              .style({ strokeWidth: 3 })
              .width(this.tokenNumberWidth)
              .margin({ top: 2, bottom: 1 })
              .color(this.TokenLeftPeriod <= this.token_color_change_threshold ?
                this.token_progress_color_near_next :
                this.token_progress_color_normal)
            // 线性样式不显示倒计时数字: 进度条本身即为剩余时间的指示, 环内数字仅由环形/刻度环样式承担
          }
          if (this.Config.TokenType == otpType.HOTP) {
            Row() {
              Text(this.TokenCounter + (this.token_preference.app_appearance_show_next_token_enable ? ":" : ""))
                .textAlign(TextAlign.End)
                .textOverflow({ overflow: TextOverflow.MARQUEE })
                .maxLines(1)
                .fontColor($r('app.color.str_gray'))
                .fontSize(10)
              if (this.token_preference.app_appearance_show_next_token_enable) {
                this.NextTokenCode()
              }
            }
          } else if (this.Config.TokenType !== otpType.NFC_external &&
            this.token_preference.app_appearance_show_next_token_enable) {
            this.NextTokenCode()
          }
        }
        .opacity(this.tokenCodeOpacity)
        .translate({ y: this.tokenCodeOffsetY })

        if (this.Config.TokenType == otpType.HOTP) {
          SymbolGlyph($r('sys.symbol.lock_filled_arrow_counterclockwise'))
            .fontColor([this.hotp_next_btn_color])
            .fontSize(40)
            .fontWeight(FontWeight.Medium)
            .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
              this.btn_hotp_clicked)
            .onClick(() => {
              this.btn_hotp_clicked++;
              this.Config.TokenCounter++;
              this.Update(this.Config)
              this.updateHOTPToken();
            })
        } else if (this.Config.TokenType == otpType.NFC_external) {
          // 外部令牌静态展示：不显示倒计时环
        } else if (this.token_preference.app_appearance_token_progress_type !==
          SettingTokenProgressType.LINEAR) {
          this.TokenProgressBuilder()
        }
      }
    }
    .alignItems(HorizontalAlign.End)
    .padding({ left: $r('sys.float.ohos_id_text_overlay_menu_button_padding_left'), right: $r('sys.float.ohos_id_text_overlay_menu_button_padding_right') })
    .responseRegion({
      x: 0,
      y: -4,
      width: '100%',
      height: 48
    })
  }

  /** 仅线性进度条（条形倒计时）模式下展开区内容水平居中；环形/其他模式保持左对齐。 */
  private isExpandedCodeCentered(): boolean {
    return this.Config.TokenType !== otpType.HOTP &&
      this.Config.TokenType !== otpType.NFC_external &&
      this.token_preference.app_appearance_token_progress_type === SettingTokenProgressType.LINEAR;
  }

  /**
   * 安全隐藏模式的展开区：整卡向下增高，验证码与倒计时占满新增的一行。
   * 条形倒计时时水平居中；环形倒计时时保持左对齐。
   */
  @Builder
  ExpandedCodeRow() {
    Row({ space: 12 }) {
      Column() {
        if (this.Config.TokenType == otpType.HOTP) {
          // HOTP 保持现状：当前码在上，计数器与下一个码在下，不参与「当前 → 下一个」布局。
          Row() {
            Row() {
              this.CurrentTokenCode()
            }
              .gesture(
                LongPressGesture()
                  .onAction(() => {
                    copyText(this.TokenNumber, `token ${this.TokenNumber} `+ this.getUIContext().getHostContext()?.resourceManager.getStringSync($r('app.string.token_copied').id));
                  })
              )
          }
          .width('100%')
          .justifyContent(this.isExpandedCodeCentered() ? FlexAlign.Center : FlexAlign.Start)
          Row() {
            Text(this.TokenCounter + (this.token_preference.app_appearance_show_next_token_enable ? ":" : ""))
              .textAlign(TextAlign.Start)
              .textOverflow({ overflow: TextOverflow.MARQUEE })
              .maxLines(1)
              .fontColor($r('app.color.str_gray'))
              .fontSize(10)
            if (this.token_preference.app_appearance_show_next_token_enable) {
              this.NextTokenCode()
            }
          }
          .width('100%')
          .justifyContent(this.isExpandedCodeCentered() ? FlexAlign.Center : FlexAlign.Start)
        } else {
          Row({ space: 8 }) {
            Row() {
              this.CurrentTokenCode()
            }
              .gesture(
                LongPressGesture()
                  .onAction(() => {
                    copyText(this.TokenNumber, `token ${this.TokenNumber} `+ this.getUIContext().getHostContext()?.resourceManager.getStringSync($r('app.string.token_copied').id));
                  })
              )
            if (this.Config.TokenType !== otpType.NFC_external &&
              this.token_preference.app_appearance_show_next_token_enable) {
              this.NextTokenArrow()
              this.InlineNextTokenCode()
            }
          }
          .width('100%')
          .justifyContent(this.isExpandedCodeCentered() ? FlexAlign.Center : FlexAlign.Start)
          .alignItems(VerticalAlign.Center)
        }
        if (this.Config.TokenType !== otpType.HOTP && this.Config.TokenType !== otpType.NFC_external &&
          this.token_preference.app_appearance_token_progress_type === SettingTokenProgressType.LINEAR) {
          Progress({ value: this.TokenLeftPeriod, total: this.Config.TokenPeriod, type: ProgressType.Linear })
            .style({ strokeWidth: 3 })
            .width('100%')
            .margin({ top: 4, bottom: 1 })
            .color(this.TokenLeftPeriod <= this.token_color_change_threshold ?
              this.token_progress_color_near_next :
              this.token_progress_color_normal)
        }
      }
      .layoutWeight(1)
      .alignItems(this.isExpandedCodeCentered() ? HorizontalAlign.Center : HorizontalAlign.Start)
      .opacity(this.tokenCodeOpacity)
      .translate({ y: this.tokenCodeOffsetY })

      if (this.Config.TokenType == otpType.HOTP) {
        SymbolGlyph($r('sys.symbol.lock_filled_arrow_counterclockwise'))
          .fontColor([this.hotp_next_btn_color])
          .fontSize(40)
          .fontWeight(FontWeight.Medium)
          .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
            this.btn_hotp_clicked)
          .onClick(() => {
            this.btn_hotp_clicked++;
            this.Config.TokenCounter++;
            this.Update(this.Config)
            this.updateHOTPToken();
          })
      } else if (this.Config.TokenType == otpType.NFC_external) {
        // 外部令牌静态展示：不显示倒计时环
      } else if (this.token_preference.app_appearance_token_progress_type !==
        SettingTokenProgressType.LINEAR) {
        this.TokenProgressBuilder()
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: $r('sys.float.ohos_id_text_overlay_menu_button_padding_left'),
      right: $r('sys.float.ohos_id_text_overlay_menu_button_padding_right'),
      top: 2,
      bottom: 12
    })
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 })))
  }

  build() {
    if (this.multiSelectMode) {
      Column() {
        this.TokenRowContent(false)
      }
      .width('100%')
      .backgroundColor(this.selected ? Color.Transparent : $r('app.color.item_bg'))
      .borderRadius(this.token_preference.app_appearance_item_radius)
      .clip(true)
      .enabled(!this.multiSelectBusy)
    } else if (this.sortMode) {
      // 排序模式：禁用上下文菜单和长按手势，Suffix 显示排序图标；
      // 普通列表内容不在沉浸光感生效区，始终保留实体背景。
      Column() {
        if (this.hdsCardMode) {
          // 排序页由外层 HdsListItem 承担实体卡片背景、圆角和边距。
          this.TokenRowContent(true)
        } else {
          Column() {
            this.TokenRowContent(true)
          }
          .width('100%')
          .borderRadius(this.token_preference.app_appearance_item_radius)
          .backgroundColor($r('app.color.item_bg'))
        }
      }
      // HdsListItem 模式的边距由外层系统列表项承担；其余场景继续使用自绘卡片边距。
      .margin(this.hdsCardMode ? 0 : {
        left: this.token_preference.app_appearance_token_list_item_prefix_padding,
        right: this.token_preference.app_appearance_token_list_item_suffix_padding
      })
      // 侧滑时 customItemBuilder 内容会平移，圆角必须跟随内容层移动；
      // 仅裁剪外层 ListItem 会让平移后新暴露的边缘呈直角。
      .borderRadius(this.token_preference.app_appearance_item_radius)
      .clip(this.hdsCardMode)
    } else {
      Column() {
        if (this.hdsCardMode) {
          // 选中时内容层透明，让 HdsListItem 的系统选中背板透出。
          Column() {
            this.TokenRowContent(false)
            if (this.hideTokenMode && !this.tapRevealStyle && this.isExpanded) {
              this.ExpandedCodeRow()
            }
          }
          .width('100%')
          .backgroundColor(this.selected ? Color.Transparent : $r('app.color.item_bg'))
        } else {
          Column() {
            this.TokenRowContent(false)
            if (this.hideTokenMode && !this.tapRevealStyle && this.isExpanded) {
              this.ExpandedCodeRow()
            }
          }
          .width('100%')
          .borderRadius(this.token_preference.app_appearance_item_radius)
          .backgroundColor($r('app.color.item_bg'))
        }
      }
      // HdsListItem 模式的边距由外层系统列表项承担；其余场景继续使用自绘卡片边距。
      .margin(this.hdsCardMode ? 0 : {
        left: this.token_preference.app_appearance_token_list_item_prefix_padding,
        right: this.token_preference.app_appearance_token_list_item_suffix_padding
      })
      // 外层系统列表项负责固定选中背板圆角，内容层圆角则随侧滑位移。
      .borderRadius(this.token_preference.app_appearance_item_radius)
      .clip(this.hdsCardMode)
      .bindContextMenuWithResponse(this.TokenRightCtxMenu, {
        // 官方 hoverScale 仅在 LongPress + CustomBuilder 预览中提供原组件截图到
        // 扩展预览的一镜到底变形；右键触发会忽略 preview 并显示箭头。
        preview: this.TokenMenuPreview,
        previewAnimationOptions: { hoverScale: [1.0, 1.0] },
        previewBorderRadius: this.token_preference.app_appearance_item_radius,
        hapticFeedbackMode: HapticFeedbackMode.AUTO,
        enableArrow: true,
        onWillAppear: () => {
          this.onContextMenuWillAppear();
        },
        onDidAppear: () => {
          this.onContextMenuDidAppear();
        },
        onWillDisappear: () => {
          this.onContextMenuWillDisappear();
        },
        onDidDisappear: () => {
          this.onContextMenuDidDisappear();
        }
      })
    }
  }

  /**
   * 列表项内容行（自绘，替代原 HdsListItemCard）：图标 + 文本 + suffix。
   * 实体与光感两种模式的可见背景边界统一由本行所在表面决定；
   * 卡片左右边距（外层 .margin）跟随设置中的「左侧边距/右侧边距」，
   * 卡片内部内容边距固定为 0（图标/验证码 builder 自带少量间距）
   */
  @Builder
  TokenRowContent(sort: boolean, showExpandHint: boolean = true) {
    Row() {
      this.TokenIconBuilder()
      Column() {
        this.TextContentBuilder()
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.multiSelectMode) {
        // 每个令牌使用独立 group，避免 Radio 的组内互斥；状态由 UUID 选择集控制。
        Radio({ value: this.Config.TokenUUID, group: `token_multi_${this.Config.TokenUUID}` })
          .id(`token_multi_radio_${this.Config.TokenUUID}`)
          .checked(this.selected)
          .margin({ left: 12, right: 16 })
          .accessibilityText(`${this.Config.TokenIssuer} ${this.Config.TokenName}`)
          .onClick(() => {
            if (!this.multiSelectBusy) {
              this.onToggleSelection(this.Config);
            }
          })
      } else if (sort) {
        this.TokenSortIconBuilder()
      } else if (this.hideTokenMode) {
        // 长按预览复用同一行，但不需要展开/折叠提示。
        if (this.tapRevealStyle) {
          // 旧版形态：未揭示时显示灰色圆点，揭示后在原位置显示验证码
          if (this.revealed) {
            this.TokenCodeBuilder()
          } else {
            this.HiddenTokenDots()
          }
        } else if (showExpandHint) {
          this.ExpandIndicator()
        }
      } else {
        this.TokenCodeBuilder()
      }
    }
    .width('100%')
    .height(this.token_preference.app_appearance_item_height)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.multiSelectMode && !this.multiSelectBusy) {
        this.onToggleSelection(this.Config);
        return;
      }
      if (sort) {
        return;
      }
      if (this.hideTokenMode) {
        // 分栏（PC 两栏）模式下 selectionMode 为 true：点按既要选中（右侧详情），
        // 也要展开/收起验证码，否则分栏模式里无法展开（issue #226）。
        if (this.selectionMode) {
          this.Select(this.Config);
        }
        if (this.tapRevealStyle) {
          this.toggleRevealed();
        } else {
          this.toggleExpanded();
        }
        return;
      }
      if (this.selectionMode) {
        this.Select(this.Config);
      }
    })
  }

  /** 安全隐藏模式下切换展开/收起；展开时写入全局唯一 UUID，其它卡片随之自动收起。 */
  private toggleExpanded(): void {
    const store = ExpandedTokenStore.getInstance();
    const target: string = this.isExpanded ? '' : this.Config.TokenUUID;
    this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, () => {
      store.setExpanded(target);
    });
  }

  /** 「点按显示」形态：在原位置切换验证码可见性（按 UUID 记忆，列表回收后仍保留）。 */
  private toggleRevealed(): void {
    this.revealed = !this.revealed;
    tokenRevealedMap.set(this.Config.TokenUUID, this.revealed);
  }

  @Builder
  TokenSortIconBuilder() {
    // 与主页验证码区（TokenCodeBuilder）同款左右内边距，排序图标不贴卡片边缘
    SymbolGlyph($r('sys.symbol.list_bullet'))
      .fontSize(24)
      .fontColor([$r('sys.color.icon_secondary')])
      .padding({ left: $r('sys.float.ohos_id_text_overlay_menu_button_padding_left'), right: $r('sys.float.ohos_id_text_overlay_menu_button_padding_right') })
  }

  @Builder
  TokenPreviewMetadata(label: ResourceStr, value: string) {
    Column({ space: 2 }) {
      Text(label)
        .fontSize(11)
        .fontColor($r('sys.color.font_secondary'))
        .maxLines(1)
      Text(value)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.str_main'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * 长按菜单的扩展预览。卡片先随 ContextMenu 预览动效扩大，元数据随后淡入；
   * 关闭菜单时系统反向缩回原位。统一自绘也避免沉浸材质截图丢失。
   * 必须 @LocalBuilder：preview 是 CustomBuilder 参数，普通 @Builder 以
   * this.TokenMenuPreview 传入时 this 被重绑定，菜单弹出即崩。
   */
  @LocalBuilder
  TokenMenuPreview() {
    Column() {
      this.TokenRowContent(false, false)
      Divider()
        .color($r('sys.color.comp_divider'))
        .strokeWidth(0.5)
        .margin({ left: 16, right: 16 })
      Column({ space: 10 }) {
        Row({ space: 12 }) {
          this.TokenPreviewMetadata($r('app.string.add_token_type'), this.tokenTypeName())
          if (this.Config.TokenType !== otpType.NFC_external) {
            this.TokenPreviewMetadata($r('app.string.dialog_cfg_tk_alg'), this.Config.TokenAlgorithm)
          }
        }
        .width('100%')
        if (this.Config.TokenType !== otpType.NFC_external) {
          Row({ space: 12 }) {
            // Steam 令牌内部用 TokenDigits=10 保留完整截断值，展示时按实际位数显示 5
            this.TokenPreviewMetadata($r('app.string.dialog_cfg_tk_digits'),
              this.Config.TokenType === otpType.Steam ? '5' : this.Config.TokenDigits.toString())
            this.TokenPreviewMetadata(
              this.Config.TokenType === otpType.HOTP ?
                $r('app.string.dialog_cfg_tk_counter') : $r('app.string.dialog_cfg_tk_timeout'),
              this.Config.TokenType === otpType.HOTP ?
                this.Config.TokenCounter.toString() : `${this.Config.TokenPeriod}s`)
          }
          .width('100%')
        }
      }
      .padding({ left: 16, right: 16, top: 10, bottom: 14 })
      .opacity(this.previewDetailsVisible ? 1 : 0)
      .translate({ y: this.previewDetailsVisible ? 0 : 8 })
    }
    .width('100%')
    .clip(true)
    .borderRadius(this.token_preference.app_appearance_item_radius)
    .backgroundColor($r('app.color.item_bg'))
  }

  @Builder
  QRCodeDialogBuilder(): void {
    QRCodeDialog({
      content: convertToken2URI(this.Config),
      winSize: this.window.Size
    })
  }

  private openQRCodeDialog(): void {
    this.getUIContext().getPromptAction().openCustomDialog({
      systemMaterial: dialogSystemMaterial(),
      builder: () => {
        this.QRCodeDialogBuilder();
      }
    }).catch((error: BusinessError) => {
      hilog.error(error.code, 'TokenItem', `open QR code dialog failed: ${error.message}`);
    });
  }

  private showDeleteDialog(): void {
    this.getUIContext().showAlertDialog({
      systemMaterial: dialogSystemMaterial(),
      title: $r('app.string.alert_remove_title', this.Config.TokenIssuer),
      subtitle: this.Config.TokenName,
      message: $r('app.string.alert_remove_confirm_msg'),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        defaultFocus: false,
        value: $r('app.string.dialog_btn_cancel'),
        action: () => {
          return
        }
      },
      secondaryButton: {
        value: $r('app.string.dialog_btn_delete'),
        fontColor: Color.Red,
        action: async () => {
          if (this.Config.TokenType === otpType.NFC_external) {
            // 外部令牌仅存于会话存储，从会话中移除
            NfcSessionTokens.getInstance().remove(this.Config.TokenUUID);
          } else {
            tkStore.deleteToken(this.Config.TokenUUID);
          }
        }
      }
    })
  }

  @Builder
  GroupMoveMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.token_group_ungrouped') })
        .selected(!this.Config.TokenGroupId)
        .onClick(() => this.requestGroupMove(''))
      ForEach(TokenGroupStore.getInstance().state.groups, (group: TokenGroup) => {
        MenuItem({ content: group.name })
          .selected(this.Config.TokenGroupId === group.id)
          .onClick(() => this.requestGroupMove(group.id))
      }, (group: TokenGroup) => group.id)
    }
    .systemMaterial(dialogSystemMaterial())
  }

  private requestGroupMove(id: string): void {
    this.requestContextMenuAction(() => {
      tkStore.moveTokenToGroup(this.Config.TokenUUID, id).then(() => {
        showSnackBar($r('app.string.token_group_move_success'), SnackBarNotifyType.SUCCESS);
      }).catch(() => {
        showSnackBar($r('app.string.token_group_error'), SnackBarNotifyType.ERROR);
      });
    });
  }

  @Builder
  TokenRightCtxMenu(_responseType: ResponseType) {
    Menu() {
      // NFC 外部令牌为会话级、不持久化，排序（RankScore 持久化）对其无意义，故不提供排序入口
      if (this.Config.TokenType !== otpType.NFC_external) {
        MenuItem({ symbolStartIcon: this.Config.TokenFavorite ? this.menu_icon_favorite_remove : this.menu_icon_favorite,
          content: this.Config.TokenFavorite ?
          $r('app.string.token_favorite_remove') : $r('app.string.token_favorite_add') })
          .onClick(() => this.requestContextMenuAction(() => {
            const favorite = !this.Config.TokenFavorite;
            tkStore.setTokenFavorite(this.Config.TokenUUID, favorite).then(() => {
              showSnackBar(favorite ? $r('app.string.token_favorite_add_success') :
                $r('app.string.token_favorite_remove_success'), SnackBarNotifyType.SUCCESS);
            }).catch(() => {
              showSnackBar($r('app.string.token_favorite_error'), SnackBarNotifyType.ERROR);
            });
          }))
        MenuItem({ symbolStartIcon: this.menu_icon_group,
          content: $r('app.string.token_group_move'), builder: () => this.GroupMoveMenu() })
        MenuItem({ symbolStartIcon: this.menu_icon_sort, content: $r('app.string.token_right_menu_sort') })
          .onClick(() => {
            this.requestContextMenuAction(() => {
              this.appCtx.eventHub?.emit(EVENT_NAMES.START_TOKEN_SORT);
            });
          })
          .accessibilityText($r('app.string.token_right_menu_sort'))
      }
      MenuItem({ symbolStartIcon: this.menu_icon_copy, content: $r('app.string.token_right_menu_copy') })
        .onClick(() => {
          this.requestContextMenuAction(() => {
            copyText(this.TokenNumber, `${this.TokenNumber} copied`);
          });
        })
        .accessibilityText($r('app.string.token_right_menu_copy'))
      if (this.Config.TokenType !== otpType.NFC_external) {
        MenuItem({ symbolStartIcon: this.menu_icon_qrcode, content: $r('app.string.token_right_menu_show_qrcode') })
          .onClick(() => {
            this.requestContextMenuAction(() => {
              this.openQRCodeDialog();
            });
          })
          .accessibilityText($r('app.string.token_right_menu_show_qrcode'))
        MenuItem({ symbolStartIcon: this.menu_icon_edit, content: $r('app.string.token_right_menu_edit') })
          .onClick(() => {
            this.requestContextMenuAction(() => {
              if (this.Config.TokenType === otpType.TOTP || this.Config.TokenType === otpType.HOTP ||
                this.Config.TokenType === undefined) { // default
                this.Edit(this.Config);
              } else if (this.Config.TokenType === otpType.Forti) { // forti
                this.Edit(this.Config);
              } else if (this.Config.TokenType === otpType.Steam) { // steam
                this.Edit(this.Config);
              }
            });
          })
          .accessibilityText($r('app.string.token_right_menu_edit'))
      }
      if (this.Config.TokenType === otpType.Steam && canScanSteamLogin(this.Config)) {
        MenuItem({ symbolStartIcon: this.menu_icon_qrcode_scan, content: $r('app.string.steam_menu_qr_login') })
          .onClick(() => {
            this.requestContextMenuAction(() => {
              steamApproveQrLogin(this.getUIContext(), this.Config);
            });
          })
          .accessibilityText($r('app.string.steam_menu_qr_login'))
      }
      if (this.Config.TokenType === otpType.Steam && canUseSteamAccountFeatures(this.Config)) {
        MenuItem({ symbolStartIcon: this.menu_icon_copy, content: $r('app.string.steam_menu_confirmations') })
          .onClick(() => {
            this.requestContextMenuAction(() => {
              this.appCtx.eventHub?.emit(EVENT_NAMES.OPEN_STEAM_CONFIRMATIONS, this.Config);
            });
          })
          .accessibilityText($r('app.string.steam_menu_confirmations'))
      }
      if (this.Config.TokenType === otpType.Steam && canRevokeSteamAuthenticator(this.Config)) {
        MenuItem({ symbolStartIcon: this.menu_icon_slash, content: $r('app.string.steam_menu_revoke') })
          .onClick(() => {
            this.requestContextMenuAction(() => {
              steamConfirmRevoke(this.getUIContext(), this.Config, () => {
                tkStore.deleteToken(this.Config.TokenUUID);
              });
            });
          })
          .accessibilityText($r('app.string.steam_menu_revoke'))
      }
      MenuItem({ symbolStartIcon: this.menu_icon_trash, content: $r('app.string.token_right_menu_delete') })
        .onClick(() => {
          this.requestContextMenuAction(() => {
            this.showDeleteDialog();
          });
        })
        .contentFontColor(Color.Red)
        .accessibilityText($r('app.string.token_right_menu_delete'))
    }
    .systemMaterial(MaterialTheme.systemMaterial())
  }
}
