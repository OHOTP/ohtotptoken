import { captureCardOTP } from '../utils/CardOTPUtils';

let cardStorage2x2 = new LocalStorage();

@Entry(cardStorage2x2)
@Component
struct TokenCard_2x2 {
  @LocalStorageProp('hasToken') hasToken: string = 'false';
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('formName') formName: string = 'tokenCard_2x2';
  @LocalStorageProp('token0_issuer') token0Issuer: string = '';
  @LocalStorageProp('token0_name') token0Name: string = '';
  @LocalStorageProp('token0_secret') token0Secret: string = '';
  @LocalStorageProp('token0_algorithm') token0Algorithm: string = '';
  @LocalStorageProp('token0_digits') token0Digits: string = '6';
  @LocalStorageProp('token0_period') token0Period: string = '30';
  @LocalStorageProp('token0_type') token0Type: string = '0';
  @LocalStorageProp('token0_counter') token0Counter: string = '0';
  @LocalStorageProp('token0_uuid') @Watch('resetCounter0') token0UUID: string = '';
  @LocalStorageProp('token1_issuer') token1Issuer: string = '';
  @LocalStorageProp('token1_name') token1Name: string = '';
  @LocalStorageProp('token1_secret') token1Secret: string = '';
  @LocalStorageProp('token1_algorithm') token1Algorithm: string = '';
  @LocalStorageProp('token1_digits') token1Digits: string = '6';
  @LocalStorageProp('token1_period') token1Period: string = '30';
  @LocalStorageProp('token1_type') token1Type: string = '0';
  @LocalStorageProp('token1_counter') token1Counter: string = '0';
  @LocalStorageProp('token1_uuid') @Watch('resetCounter1') token1UUID: string = '';
  @LocalStorageProp('nextMargin') nextMargin: number = 5;
  @LocalStorageProp('codeColor') codeColor: number = 0xFF254FF7;
  @LocalStorageProp('warningColor') warningColor: number = 0xFFD71616;
  @State flippedIndex: number = -1;
  @State currentCode: string = '';
  @State remaining: number = -1;
  private nextCounter0: number = 0;
  private nextCounter1: number = 0;

  private resetCounter0(): void {
    this.nextCounter0 = 0;
  }

  private resetCounter1(): void {
    this.nextCounter1 = 0;
  }

  private toggleToken(index: number): void {
    if (this.flippedIndex === index) {
      this.flippedIndex = -1;
      return;
    }
    const first = index === 0;
    const secret = first ? this.token0Secret : this.token1Secret;
    const algorithm = first ? this.token0Algorithm : this.token1Algorithm;
    const digits = Number(first ? this.token0Digits : this.token1Digits);
    const period = Number(first ? this.token0Period : this.token1Period);
    const tokenType = first ? this.token0Type : this.token1Type;
    const baseCounter = Number(first ? this.token0Counter : this.token1Counter);
    const nextCounter = first ? this.nextCounter0 : this.nextCounter1;
    const counter = tokenType === '2' ? Math.max(baseCounter, nextCounter) : -1;
    const snapshot = captureCardOTP(secret, algorithm, digits, period, tokenType, counter);
    this.currentCode = snapshot.code;
    this.remaining = snapshot.remaining;
    this.flippedIndex = index;
    if (tokenType === '2') {
      if (first) {
        this.nextCounter0 = counter + 1;
      } else {
        this.nextCounter1 = counter + 1;
      }
      postCardAction(this, {
        action: 'message',
        params: {
          action: 'increment_counter',
          tokenUUID: first ? this.token0UUID : this.token1UUID,
        }
      });
    }
  }

  private currentCodeColor(): number {
    return this.remaining >= 0 && this.remaining <= this.nextMargin ? this.warningColor : this.codeColor;
  }

  build() {
    Column() {
      if (this.hasToken !== 'true') {
        Column() {
          SymbolGlyph($r('sys.symbol.key_fill'))
            .fontSize(32)
            .fontColor([$r('app.color.card_text_primary')])
          Text('OTP令牌')
            .fontSize(16)
            .fontColor($r('app.color.card_text_primary'))
            .fontWeight(FontWeight.Bold)
            .margin({ top: 8 })
          Text('点击配置令牌')
            .fontSize(12)
            .fontColor($r('app.color.card_text_secondary'))
            .margin({ top: 4 })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .onClick(() => {
          postCardAction(this, {
            action: 'router',
            bundleName: 'smartcityshenzhen.yylx.totptoken',
            abilityName: 'EntryAbility',
            params: {
              action: 'card_config',
              formId: this.formId,
              formName: this.formName,
            }
          });
        })
      } else {
        Column({ space: 8 }) {
          if (this.token0Issuer !== '' || this.token0Name !== '') {
            Column() {
              if (this.flippedIndex !== 0) {
                this.TokenFrontView(this.token0Issuer, this.token0Name)
              } else {
                this.TokenBackView()
              }
            }
            .width('100%')
            .layoutWeight(1)
            .borderRadius(12)
            .backgroundColor($r('app.color.card_content_bg'))
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onClick(() => this.toggleToken(0))
          }

          if (this.token1Issuer !== '' || this.token1Name !== '') {
            Column() {
              if (this.flippedIndex !== 1) {
                this.TokenFrontView(this.token1Issuer, this.token1Name)
              } else {
                this.TokenBackView()
              }
            }
            .width('100%')
            .layoutWeight(1)
            .borderRadius(12)
            .backgroundColor($r('app.color.card_content_bg'))
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onClick(() => this.toggleToken(1))
          } else {
            Column() {
              Text('+')
                .fontSize(20)
                .fontColor($r('app.color.card_text_secondary'))
            }
            .width('100%')
            .layoutWeight(1)
            .borderRadius(12)
            .backgroundColor($r('app.color.card_content_bg'))
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .onClick(() => {
              postCardAction(this, {
                action: 'router',
                bundleName: 'smartcityshenzhen.yylx.totptoken',
                abilityName: 'EntryAbility',
                params: {
                  action: 'card_config',
                  formId: this.formId,
                  formName: this.formName,
                }
              });
            })
          }
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(16)
    .backgroundColor($r('app.color.card_bg'))
    .padding(12)
  }

  @Builder
  TokenFrontView(issuer: string, name: string) {
    Row() {
      // 注: 卡片环境对动态 $rawfile 路径支持受限, 运行时拼接可能致整卡渲染空白,
      // 图标暂用系统符号, 静态 rawfile 图标待卡片侧验证后接入
      SymbolGlyph($r('sys.symbol.key_fill'))
        .fontSize(18)
        .fontColor([$r('app.color.card_text_primary')])
      Column() {
        Text(issuer)
          .fontSize(13)
          .fontColor($r('app.color.card_text_primary'))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(name)
          .fontSize(11)
          .fontColor($r('app.color.card_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .margin({ left: 8 })
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  TokenBackView() {
    Column({ space: 3 }) {
      Text(this.currentCode)
        .fontSize(24)
        .minFontSize(10)
        .maxFontSize(24)
        .maxLines(1)
        .fontColor(this.currentCodeColor())
        .fontWeight(FontWeight.Bold)
        .letterSpacing(2)
        .fontFamily('monospace')
        .width('100%')
        .layoutWeight(1)
        .clip(true)
      Row({ space: 6 }) {
        Text(this.flippedIndex === 0 ? this.token0Name || this.token0Issuer : this.token1Name || this.token1Issuer)
          .fontSize(11)
          .fontColor($r('app.color.card_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.remaining >= 0) {
          Text(`${this.remaining}s`)
            .fontSize(11)
            .fontColor(this.currentCodeColor())
        }
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
