import { MaterialTheme } from '../components/MaterialTheme';
import { TokenGroupSelect } from '../components/TokenGroupSelect';
import { AppWindowInfo, buildSteamMaFileJson, canExportSteamMaFile, EVENT_NAMES, LocalBackupFileIo, maFile,
  otpType, ROUTE_NAMES, ScanBarCode, showSaveFilePicker, showSelectFilePicker, showSnackBar,
  SnackBarNotifyType, steamAuthCanRevoke, steamAuthCanScanLogin, steamAuthHasConfirmationCredentials, SteamAuth,
  steamMaFileFileName,
  TokenConfig, TokenStore } from 'common';
import { AppStorageV2 } from '@kit.ArkUI';
import { url } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { hdsMaterial, HdsNavigation, HdsNavigationTitleMode, HdsNavDestination, ScrollEffectType } from '@kit.UIDesignKit';

import { AddTokenActionButton, AddTokenHeader, AddTokenPageParams, ADD_TOKEN_BOTTOM_ACTION_INSET, ADD_TOKEN_PAGE_INSET,
  ADD_TOKEN_SECTION_PADDING, ADD_TOKEN_SECTION_RADIUS,
  AddTokenSectionTitle, AddTokenTextField } from '../components/AddTokenForm';
import { PageScaffold } from '../components/PageScaffold';
import { SteamLoginFlow } from '../components/SteamLoginFlow';
import { currentUnixSeconds } from '../steam/SteamService';
import { decryptSdaMaFile } from '../steam/SteamMaFileEncryption';
import { isSdaEncryptedMaFile, parseSteamMaFile, readSdaEncryptionParameters, resolveSteamMaFileImport,
  SDA_MANIFEST_MAX_BYTES, SdaEncryptionParameters, STEAM_MAFILE_MAX_BYTES, SteamMaFileError,
  SteamMaFileFailure } from '../steam/SteamMaFileImport';
import { steamApproveQrLogin, steamConfirmRevoke } from '../utils/SteamActions';
import { WebPageParams } from './WebPage';
import { IconPickerPageParams } from './IconPickerPage';
import { ResponsiveTokenEditStore, TokenSwitchPerf, TokenSwitchTrace } from '../utils/TokenSwitchPerf';

let tkStore = TokenStore.getInstance();

@Entry
@Preview
@ComponentV2
export struct AddSteamTokenPage {
  @Require @Param saveToken: (conf: TokenConfig) => Promise<boolean> = async () => false;
  @Require @Param scrollEffectType: ScrollEffectType = ScrollEffectType.IMMERSIVE_GRADIENT_BLUR;
  @Param pageParams: AddTokenPageParams = new AddTokenPageParams();
  @Event onExitFullScreen: () => void = () => {};
  @Event onBackToPlaceholder: () => void = () => {};

  @Local secret: string = '';
  @Local issuer: string = 'Steam';
  @Local accountName: string = '';
  @Local iconPath: string = '';
  @Local groupId: string = '';
  @Local isSaving: boolean = false;
  /** 是否处于「登录 Steam 迁移」内嵌步骤 */
  @Local showLoginFlow: boolean = false;
  @Local sessionOnly: boolean = false;
  @Local isImporting: boolean = false;
  @Local importPending: boolean = false;
  @Local showSdaPassword: boolean = false;
  @Local sdaPassword: string = '';
  /** 已绑定 Steam 账号时展示账户状态 + 功能入口（@Local 保证登录完成后能重绘） */
  @Local hasSteamAuth: boolean = false;
  @Local canScanLogin: boolean = false;
  @Local canConfirm: boolean = false;
  @Local canRevoke: boolean = false;
  /** 是否可导出 maFile（登录过或导入过 mafile） */
  @Local canExportMaFile: boolean = false;
  @Local boundAccount: string = '';
  @Local boundSteamId: string = '';
  @Local window: AppWindowInfo = AppStorageV2.connect(AppWindowInfo) as AppWindowInfo;

  private pageInfos: NavPathStack | null = null;
  private scroller: Scroller = new Scroller();
  private activeEditConfig?: TokenConfig = undefined;
  private importRequest: number = 0;
  private encryptedMaFile: string = '';
  private sdaParameters?: SdaEncryptionParameters = undefined;
  private appCtx: common.UIAbilityContext = AppStorage.get('appContext') as common.UIAbilityContext;
  private onResponsiveTokenSelectedHandler: (config: TokenConfig, trace: TokenSwitchTrace) => void = () => {};

  private steamMaFile: maFile | undefined = undefined;
  /** 登录/迁移得到的 Steam 授权数据（含 ASSET 侧凭证） */
  private steamAuth: SteamAuth | undefined = undefined;

  private applyEditConfig(editConfig: TokenConfig): void {
    this.activeEditConfig = editConfig;
    this.secret = editConfig.TokenSecret;
    this.issuer = editConfig.TokenIssuer;
    this.accountName = editConfig.TokenName;
    this.iconPath = editConfig.TokenIconPath ?? '';
    this.groupId = editConfig.TokenGroupId ?? '';
    this.steamMaFile = editConfig.SteamMaFile;
    this.steamAuth = editConfig.SteamAuth;
    this.refreshSteamStatus();
  }

  /** 从 steamAuth 推导绑定状态与可用能力 */
  private refreshSteamStatus(): void {
    const auth: SteamAuth | undefined = this.steamAuth;
    this.hasSteamAuth = auth !== undefined;
    this.canScanLogin = steamAuthCanScanLogin(auth);
    this.canConfirm = steamAuthHasConfirmationCredentials(auth);
    this.canRevoke = steamAuthCanRevoke(auth);
    this.boundAccount = auth === undefined ? '' : (auth.accountName ?? '');
    this.boundSteamId = auth === undefined ? '' : (auth.steamid ?? '');
    this.canExportMaFile = canExportSteamMaFile(this.currentConfig());
  }

  /** 用当前表单内容构造令牌配置：右键菜单同款动作可直接复用 */
  private currentConfig(): TokenConfig {
    const conf = new TokenConfig(this.secret.trim(), otpType.Steam, this.issuer.trim(), this.accountName.trim(),
      'SHA1', 30, 10, 0, this.activeEditConfig?.RankScore ?? 0);
    if (this.activeEditConfig !== undefined) {
      conf.TokenUUID = this.activeEditConfig.TokenUUID;
    }
    conf.TokenIconPath = this.iconPath;
    conf.TokenGroupId = this.groupId;
    conf.SteamAuth = this.steamAuth;
    conf.SteamMaFile = this.steamMaFile;
    return conf;
  }

  aboutToAppear(): void {
    const responsiveStore = ResponsiveTokenEditStore.getInstance();
    const switchTrace = this.pageParams.responsiveEdit ? responsiveStore.currentTrace() : this.pageParams.switchTrace;
    TokenSwitchPerf.mark(switchTrace, 'aboutToAppear');
    this.onResponsiveTokenSelectedHandler = (config: TokenConfig, trace: TokenSwitchTrace): void => {
      this.resetMaFileImport();
      this.importPending = false;
      this.showLoginFlow = false;
      this.applyEditConfig(config);
      TokenSwitchPerf.reusedReady(trace, this.getUIContext());
    };
    if (this.pageParams.responsiveEdit) {
      this.appCtx.eventHub?.on(EVENT_NAMES.RESPONSIVE_TOKEN_SELECTION_CHANGED,
        this.onResponsiveTokenSelectedHandler);
    }
    const editConfig = this.pageParams.responsiveEdit ?
      (responsiveStore.currentConfig() ?? this.pageParams.editConfig) : this.pageParams.editConfig;
    if (editConfig !== undefined) {
      this.applyEditConfig(editConfig);
    }
  }

  aboutToDisappear(): void {
    this.resetMaFileImport();
    if (this.pageParams.responsiveEdit) {
      this.appCtx.eventHub?.off(EVENT_NAMES.RESPONSIVE_TOKEN_SELECTION_CHANGED,
        this.onResponsiveTokenSelectedHandler);
    }
  }

  private openIconPicker(): void {
    this.pageInfos?.pushPathByName(ROUTE_NAMES.IconPickerPage,
      new IconPickerPageParams(this.issuer, this.iconPath, (path: string) => this.iconPath = path));
  }

  private scanCode(): void {
    ScanBarCode().then((code: string) => this.applyOtpAuthUri(code)).catch((err: BusinessError) => {
      if (err.code !== 1000500002) {
        showSnackBar($r('app.string.toast_scan_failed'), SnackBarNotifyType.ERROR);
      }
    });
  }

  private resetMaFileImport(): void {
    this.importRequest += 1;
    this.isImporting = false;
    this.showSdaPassword = false;
    this.sdaPassword = '';
    this.encryptedMaFile = '';
    this.sdaParameters = undefined;
  }

  private async importMaFile(): Promise<void> {
    if (this.isImporting || this.isSaving) {
      return;
    }
    this.resetMaFileImport();
    const request = this.importRequest;
    this.isImporting = true;
    try {
      const files = await showSelectFilePicker(1, ['maFile|.maFile,.mafile']);
      if (files.length === 0 || request !== this.importRequest) {
        return;
      }
      const io = new LocalBackupFileIo();
      const text = await io.readText(files[0], STEAM_MAFILE_MAX_BYTES);
      if (request !== this.importRequest) {
        return;
      }
      if (!isSdaEncryptedMaFile(text)) {
        await this.applyMaFile(text, request);
        return;
      }
      const manifests = await showSelectFilePicker(1, ['SDA manifest|.json']);
      if (manifests.length === 0 || request !== this.importRequest) {
        return;
      }
      const manifest = await io.readText(manifests[0], SDA_MANIFEST_MAX_BYTES);
      const path = files[0].split('?')[0];
      const name = decodeURIComponent(path.substring(path.lastIndexOf('/') + 1));
      const params = readSdaEncryptionParameters(manifest, name);
      if (request === this.importRequest) {
        this.encryptedMaFile = text;
        this.sdaParameters = params;
        this.showSdaPassword = true;
      }
    } catch (error) {
      if (request === this.importRequest) {
        this.showMaFileError(error as Object);
      }
    } finally {
      if (request === this.importRequest) {
        this.isImporting = false;
      }
    }
  }

  private async decryptMaFile(): Promise<void> {
    const params = this.sdaParameters;
    if (params === undefined || this.sdaPassword.length === 0 || this.isImporting) {
      return;
    }
    const request = this.importRequest;
    const password = this.sdaPassword;
    this.sdaPassword = '';
    this.isImporting = true;
    try {
      const plaintext = await decryptSdaMaFile(this.encryptedMaFile, password, params);
      await this.applyMaFile(plaintext, request);
      if (request === this.importRequest) {
        this.resetMaFileImport();
      }
    } catch (error) {
      if (request === this.importRequest) {
        this.showMaFileError(error as Object);
      }
    } finally {
      if (request === this.importRequest) {
        this.isImporting = false;
      }
    }
  }

  private async applyMaFile(text: string, request: number): Promise<void> {
    const imported = parseSteamMaFile(text, currentUnixSeconds());
    const tokens = await tkStore.getTokens();
    if (request !== this.importRequest) {
      return;
    }
    const existing = this.pageParams.editConfig !== undefined || this.pageParams.responsiveEdit ?
      this.activeEditConfig : undefined;
    const resolved = resolveSteamMaFileImport(imported, tokens, existing);
    this.applyEditConfig(resolved);
    this.importPending = true;
  }

  private showMaFileError(error: Object): void {
    const reason = error instanceof SteamMaFileError ? error.reason : SteamMaFileFailure.Format;
    let message = $r('app.string.add_steam_import_failed');
    if (reason === SteamMaFileFailure.Account) {
      message = $r('app.string.steam_mafile_account_mismatch');
    } else if (reason === SteamMaFileFailure.Manifest) {
      message = $r('app.string.steam_mafile_manifest_invalid');
    } else if (reason === SteamMaFileFailure.Decryption) {
      message = $r('app.string.steam_mafile_decrypt_failed');
    }
    showSnackBar(message, SnackBarNotifyType.ERROR);
  }

  private applyOtpAuthUri(uriValue: string): void {
    let otpUrl: url.URL;
    try {
      otpUrl = url.URL.parseURL(uriValue);
    } catch (_) {
      showSnackBar($r('app.string.toast_scan_failed'), SnackBarNotifyType.ERROR);
      return;
    }
    if (otpUrl.protocol !== 'otpauth:' || otpUrl.host.toLowerCase() !== 'totp') {
      showSnackBar($r('app.string.toast_scan_failed'), SnackBarNotifyType.ERROR);
      return;
    }

    const label = decodeURIComponent(otpUrl.pathname.replace(/^\//, ''));
    const separator = label.indexOf(':');
    if (separator >= 0) {
      this.issuer = label.slice(0, separator).trim() || 'Steam';
      this.accountName = label.slice(separator + 1).trim();
    } else if (label !== '') {
      this.accountName = label;
    }
    const params = new url.URLParams(otpUrl.search);
    this.secret = params.get('secret') ?? this.secret;
    this.issuer = params.get('issuer') ?? this.issuer;
  }

  private canSave(): boolean {
    return this.secret.trim() !== '' && this.issuer.trim() !== '' && this.accountName.trim() !== '' &&
      !this.isSaving && !this.isImporting && !this.showSdaPassword;
  }

  private async submit(): Promise<void> {
    if (!this.canSave()) return;
    this.isSaving = true;
    const request = this.importRequest;
    try {
      const conf = this.currentConfig();
      const saved = await this.saveToken(conf);
      if (request !== this.importRequest) {
        return;
      }
      if (saved) {
        this.importPending = false;
        this.activeEditConfig = conf;
        if (!(this.window.AllowSplit && this.pageParams.editConfig !== undefined)) {
          this.pageInfos?.pop();
        }
      } else {
        showSnackBar($r('app.string.steam_mafile_save_failed'), SnackBarNotifyType.ERROR);
      }
    } catch (_) {
      showSnackBar($r('app.string.steam_mafile_save_failed'), SnackBarNotifyType.ERROR);
    } finally {
      this.isSaving = false;
    }
  }

  /** 登录/迁移流程完成：用返回的配置填充表单并直接保存 */
  private async onLoginCompleted(conf: TokenConfig): Promise<void> {
    this.secret = conf.TokenSecret;
    this.issuer = conf.TokenIssuer;
    this.accountName = conf.TokenName;
    this.steamAuth = conf.SteamAuth;
    this.steamMaFile = undefined;
    this.showLoginFlow = false;
    this.importPending = true;
    this.refreshSteamStatus();
    await this.submit();
  }

  /** 交易确认列表（与令牌右键菜单走同一个事件，由 Index 打开全屏页） */
  private openConfirmations(): void {
    this.appCtx.eventHub?.emit(EVENT_NAMES.OPEN_STEAM_CONFIRMATIONS, this.currentConfig());
  }

  /** 扫码登录：扫描网页登录二维码后向 Steam 确认 */
  private approveQrLogin(): void {
    steamApproveQrLogin(this.getUIContext(), this.currentConfig());
  }

  /** 撤销验证器：成功后本地令牌已失效，直接删除并退出编辑页 */
  private revokeAuthenticator(): void {
    const conf: TokenConfig = this.currentConfig();
    steamConfirmRevoke(this.getUIContext(), conf, () => {
      tkStore.deleteToken(conf.TokenUUID);
      this.navigateBack();
    });
  }

  @Builder
  InfoRow(label: ResourceStr, value: string) {
    Row() {
      Text(label)
        .fontSize(13).fontColor($r('sys.color.font_secondary')).layoutWeight(1)
      Text(value)
        .fontSize(13).fontColor($r('sys.color.font_primary'))
        .textAlign(TextAlign.End).layoutWeight(2)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  CapabilityRow(label: ResourceStr, available: boolean) {
    Row() {
      Text(label)
        .fontSize(13).fontColor($r('sys.color.font_secondary')).layoutWeight(1)
      Text(available ? $r('app.string.steam_status_available') : $r('app.string.steam_status_unavailable'))
        .fontSize(13)
        .fontColor(available ? $r('sys.color.font_primary') : $r('sys.color.warning'))
        .textAlign(TextAlign.End).layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  SteamAccountPanel() {
    Column({ space: 12 }) {
      AddTokenSectionTitle({ text: $r('app.string.steam_account_section') })
      Column({ space: 10 }) {
        this.InfoRow($r('app.string.steam_login_account'),
          this.boundAccount.length > 0 ? this.boundAccount : this.accountName)
        this.InfoRow($r('app.string.steam_account_steamid'),
          this.boundSteamId.length > 0 ? this.boundSteamId : '—')
        Divider().color($r('sys.color.comp_divider')).strokeWidth(0.5)
        this.CapabilityRow($r('app.string.steam_menu_qr_login'), this.canScanLogin && !this.importPending)
        this.CapabilityRow($r('app.string.steam_menu_confirmations'), this.canConfirm && !this.importPending)
        this.CapabilityRow($r('app.string.steam_account_revoke_cap'), this.canRevoke && !this.importPending)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(ADD_TOKEN_SECTION_PADDING)
      .borderRadius(ADD_TOKEN_SECTION_RADIUS)
      .backgroundColor($r('app.color.item_bg'))

      if (this.importPending) {
        Text($r('app.string.steam_mafile_review_save'))
          .fontSize(12).lineHeight(18).fontColor($r('sys.color.font_tertiary')).width('100%')
      } else if (!this.canConfirm) {
        Text($r('app.string.steam_account_incomplete_hint'))
          .fontSize(12).lineHeight(18).fontColor($r('sys.color.font_tertiary')).width('100%')
      }

      Row({ space: 10 }) {
        if (this.canConfirm && !this.importPending) {
          Button($r('app.string.steam_menu_confirmations'))
            .fontSize(14).height(44).layoutWeight(1)
            .backgroundColor($r('sys.color.comp_background_tertiary'))
            .fontColor($r('sys.color.font_primary'))
            .onClick(() => this.openConfirmations())
        }
        if (this.canScanLogin && !this.importPending) {
          Button($r('app.string.steam_menu_qr_login'))
            .fontSize(14).height(44).layoutWeight(1)
            .backgroundColor($r('sys.color.comp_background_tertiary'))
            .fontColor($r('sys.color.font_primary'))
            .onClick(() => this.approveQrLogin())
        }
      }
      .width('100%')

      if (this.canRevoke && !this.importPending) {
        Button($r('app.string.steam_menu_revoke'))
          .fontSize(14).height(44).width('100%')
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .fontColor(Color.Red)
          .onClick(() => this.revokeAuthenticator())
      }

      // 导出 maFile：登录过 Steam 或导入过 mafile 时可用（SDA 兼容格式，含密钥需二次确认）
      if (this.canExportMaFile && !this.importPending) {
        Button($r('app.string.steam_export_mafile'))
          .fontSize(14).height(44).width('100%')
          .backgroundColor($r('sys.color.comp_background_tertiary'))
          .fontColor($r('sys.color.font_primary'))
          .onClick(() => this.confirmExportMaFile())
      }

      if (!this.importPending) {
        if (this.hasSteamAuth && (this.boundSteamId.length > 0 || this.boundAccount.length > 0)) {
          AddTokenActionButton({
            text: $r('app.string.steam_session_login'),
            action: () => {
              this.sessionOnly = true;
              this.showLoginFlow = true;
            }
          })
        }
        Text($r('app.string.steam_action_relogin'))
          .fontSize(14)
          .fontColor($r('sys.color.font_emphasize'))
          .decoration({ type: TextDecorationType.Underline, color: $r('sys.color.font_emphasize') })
          .width('100%').textAlign(TextAlign.Center)
          .onClick(() => {
            this.sessionOnly = false;
            this.showLoginFlow = true;
          })
        Text($r('app.string.steam_relogin_warning'))
          .fontSize(12).lineHeight(18).fontColor($r('sys.color.font_tertiary')).width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 导出 maFile 前先提示敏感信息风险 */
  private confirmExportMaFile(): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.steam_export_mafile_title'),
      message: $r('app.string.steam_export_mafile_warning'),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: $r('app.string.dialog_btn_cancel'),
        action: () => {
          return;
        }
      },
      secondaryButton: {
        value: $r('app.string.steam_export_mafile_confirm'),
        action: () => {
          this.exportMaFile();
        }
      }
    });
  }

  /** 生成 maFile 并让用户选择保存位置（SDA 兼容格式） */
  private async exportMaFile(): Promise<void> {
    const conf: TokenConfig = this.currentConfig();
    const content: string | undefined = buildSteamMaFileJson(conf);
    if (content === undefined) {
      showSnackBar($r('app.string.steam_export_mafile_failed'), SnackBarNotifyType.ERROR);
      return;
    }
    let uris: string[] = [];
    try {
      uris = await showSaveFilePicker([steamMaFileFileName(conf)], ['MAFILE|.maFile']);
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(err.code, 'AddSteamTokenPage', `maFile picker failed: ${err.message}`);
      showSnackBar($r('app.string.steam_export_mafile_failed'), SnackBarNotifyType.ERROR);
      return;
    }
    if (uris.length === 0 || !uris[0]) {
      return; // 用户取消
    }
    try {
      await new LocalBackupFileIo().writeText(uris[0], content);
      showSnackBar($r('app.string.steam_export_mafile_done'), SnackBarNotifyType.SUCCESS);
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(err.code, 'AddSteamTokenPage', `maFile write failed: ${err.message}`);
      showSnackBar($r('app.string.steam_export_mafile_failed'), SnackBarNotifyType.ERROR);
    }
  }

  /** 应用内打开 Steam 网页（用于引导绑定手机号） */
  private openSteamWebPage(url: string): void {
    this.pageInfos?.pushPathByName(ROUTE_NAMES.WebPage,
      new WebPageParams(url, $r('app.string.steam_bind_phone_page_title')));
  }

  private navigateBack(): void {
    if (this.window.AllowSplit && this.pageParams.editConfig !== undefined) {
      this.onBackToPlaceholder();
      return;
    }
    this.pageInfos?.pop();
  }

  build() {
    HdsNavDestination() {
      HdsNavigation() {
        PageScaffold() {
        Column() {
          List({ space: 12, scroller: this.scroller }) {
            ListItem() {
              AddTokenHeader({
                issuer: this.issuer,
                iconPath: this.iconPath,
                onIconClick: () => this.openIconPicker()
              })
            }
            .padding({ left: ADD_TOKEN_PAGE_INSET, right: ADD_TOKEN_PAGE_INSET, top: 12 })

            ListItem() {
              if (this.showLoginFlow) {
                SteamLoginFlow({
                  rank: this.activeEditConfig?.RankScore ?? 0,
                  initialAccountName: this.boundAccount.length > 0 ? this.boundAccount : this.accountName,
                  sessionTarget: this.sessionOnly ? this.currentConfig() : undefined,
                  onCancel: () => this.showLoginFlow = false,
                  onCompleted: (conf: TokenConfig) => this.onLoginCompleted(conf),
                  onOpenUrl: (url: string) => this.openSteamWebPage(url)
                })
              } else if (this.hasSteamAuth || this.canExportMaFile) {
                // 已绑定：展示账户状态 + 交易确认/扫码登录/撤销等全部功能
                this.SteamAccountPanel()
              } else {
                AddTokenActionButton({
                  text: $r('app.string.steam_login_entry'),
                  action: () => {
                    this.sessionOnly = false;
                    this.showLoginFlow = true;
                  }
                })
              }
            }
            .padding({ left: ADD_TOKEN_PAGE_INSET, right: ADD_TOKEN_PAGE_INSET })

            if (!this.showLoginFlow) {
              ListItem() {
                AddTokenActionButton({
                  text: $r('app.string.dialog_cfg_steam_from_mafile'),
                  buttonEnabled: !this.isImporting && !this.isSaving,
                  loading: this.isImporting && !this.showSdaPassword,
                  action: () => this.importMaFile()
                })
              }
              .padding({ left: ADD_TOKEN_PAGE_INSET, right: ADD_TOKEN_PAGE_INSET })

              if (this.showSdaPassword) {
                ListItem() {
                  Column({ space: 12 }) {
                    AddTokenTextField({
                      label: $r('app.string.steam_mafile_sda_password'),
                      value: this.sdaPassword,
                      helper: $r('app.string.steam_mafile_sda_password_hint'),
                      inputType: InputType.Password,
                      fieldEnabled: !this.isImporting,
                      onChange: (value: string) => this.sdaPassword = value
                    })
                    AddTokenActionButton({
                      text: $r('app.string.steam_mafile_decrypt'),
                      buttonEnabled: !this.isImporting && this.sdaPassword.length > 0,
                      loading: this.isImporting,
                      action: () => this.decryptMaFile()
                    })
                    AddTokenActionButton({
                      text: $r('app.string.dialog_btn_cancel'),
                      action: () => this.resetMaFileImport()
                    })
                  }
                  .width('100%')
                }
                .padding({ left: ADD_TOKEN_PAGE_INSET, right: ADD_TOKEN_PAGE_INSET })
              }

              ListItem() { AddTokenSectionTitle({ text: $r('app.string.add_token_account_section') }) }
                .padding({ left: ADD_TOKEN_PAGE_INSET, right: ADD_TOKEN_PAGE_INSET, top: 8 })

              ListItem() {
                Column({ space: 14 }) {
                  AddTokenTextField({
                    label: $r('app.string.dialog_cfg_tk_secret'),
                    value: this.secret,
                    inputType: InputType.Password,
                    fieldEnabled: !this.hasSteamAuth && this.steamMaFile === undefined,
                    onChange: (value: string) => this.secret = value
                  })
                  Divider().color($r('sys.color.comp_divider')).strokeWidth(0.5)
                  AddTokenTextField({
                    label: $r('app.string.dialog_cfg_tk_issuer'),
                    value: this.issuer,
                    onChange: (value: string) => this.issuer = value
                  })
                  Divider().color($r('sys.color.comp_divider')).strokeWidth(0.5)
                  AddTokenTextField({
                    label: $r('app.string.dialog_cfg_tk_name'),
                    value: this.accountName,
                    onChange: (value: string) => this.accountName = value
                  })
                  Divider().color($r('sys.color.comp_divider')).strokeWidth(0.5)
                  TokenGroupSelect({ groupId: this.groupId, onChange: (id: string) => this.groupId = id })
                }
                .padding(ADD_TOKEN_SECTION_PADDING).width('100%')
                .borderRadius(ADD_TOKEN_SECTION_RADIUS)
                .backgroundColor($r('app.color.item_bg'))
              }
              .padding({ left: ADD_TOKEN_PAGE_INSET, right: ADD_TOKEN_PAGE_INSET })
            }
            ListItem().height(this.window.AvoidBottomHeight + 16)
          }
          .layoutWeight(1).width('100%').scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .clip(false)

          if (!this.showLoginFlow) {
            AddTokenActionButton({
              text: this.isSaving ? $r('app.string.add_token_saving') : $r('app.string.add_token_save'),
              loading: this.isSaving,
              buttonEnabled: this.canSave(),
              action: () => this.submit()
            })
            .width('100%')
            .padding({
              left: ADD_TOKEN_PAGE_INSET,
              right: ADD_TOKEN_PAGE_INSET,
              top: 10,
              bottom: ADD_TOKEN_BOTTOM_ACTION_INSET
            })
          }
        }
        .width('100%').height('100%')
      }
    }
    .backgroundColor($r('app.color.window_background'))
    .mode(NavigationMode.Stack)
    .hideBackButton(false)
    .titleMode(HdsNavigationTitleMode.MINI)
    .titleBar({
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true,
      style: {
        originalStyle: {
          contentStyle: {
            titleStyle: { mainTitleColor: $r('sys.color.font_primary'), subTitleColor: $r('sys.color.font_secondary') },
            backIconStyle: MaterialTheme.navigationIconStyle(),
            menuStyle: MaterialTheme.navigationIconStyle()
          }
        },
        scrollEffectStyle: MaterialTheme.navigationScrollStyle(),
        scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: this.scrollEffectType },
        systemMaterialEffect: {
          materialType: MaterialTheme.hdsMaterialType(),
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        }
      },
      content: {
        backIcon: {
          label: $r('app.string.dialog_btn_cancel'),
          icon: $r('sys.symbol.chevron_left'),
          action: () => this.navigateBack()
        },
        title: { mainTitle: this.pageParams.editConfig === undefined ?
          $r('app.string.tab_token_add_stream_key') : $r('app.string.edit_token_title') },
        menu: {
          // 已绑定的令牌不允许再扫码替换密钥：会与 Steam 侧的验证器密钥不一致
          value: (this.window.IsPc || this.hasSteamAuth || this.steamMaFile !== undefined || this.isImporting) ? [] : [{
            content: {
              label: $r('app.string.add_token_scan'),
              icon: $r('sys.symbol.qrcode'),
              isEnabled: true,
              action: () => this.scanCode()
            }
          }]
        }
      }
    })
    .bindToScrollable([this.scroller])
    }
    .clip(false)
    .hideTitleBar(true)
    .backgroundColor($r('app.color.window_background'))
    .onReady((context: NavDestinationContext) => {
      this.pageInfos = context.pathStack;
      const switchTrace = this.pageParams.responsiveEdit ?
        ResponsiveTokenEditStore.getInstance().currentTrace() : this.pageParams.switchTrace;
      TokenSwitchPerf.routeReady(switchTrace, this.getUIContext());
    })
    .onShown(() => TokenSwitchPerf.mark(this.pageParams.responsiveEdit ?
      ResponsiveTokenEditStore.getInstance().currentTrace() : this.pageParams.switchTrace, 'shown'))
    .onWillDisappear(() => {
      TokenSwitchPerf.mark(this.pageParams.switchTrace, 'willDisappear');
      this.onExitFullScreen();
    })
    .onBackPressed(() => {
      if (this.window.AllowSplit && this.pageParams.editConfig !== undefined) {
        this.onBackToPlaceholder();
        return true;
      }
      return false;
    })
  }
}
