import { captureCardOTP } from '../utils/CardOTPUtils';

let cardStorage1x2 = new LocalStorage();

@Entry(cardStorage1x2)
@Component
struct TokenCard_1x2 {
  @LocalStorageProp('hasToken') hasToken: string = 'false';
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('formName') formName: string = 'tokenCard_1x2';
  @LocalStorageProp('token0_issuer') token0Issuer: string = '';
  @LocalStorageProp('token0_name') token0Name: string = '';
  @LocalStorageProp('token0_secret') token0Secret: string = '';
  @LocalStorageProp('token0_algorithm') token0Algorithm: string = '';
  @LocalStorageProp('token0_digits') token0Digits: string = '6';
  @LocalStorageProp('token0_period') token0Period: string = '30';
  @LocalStorageProp('token0_type') token0Type: string = '0';
  @LocalStorageProp('token0_counter') token0Counter: string = '0';
  @LocalStorageProp('token0_uuid') @Watch('resetCounter') token0UUID: string = '';
  @LocalStorageProp('nextMargin') nextMargin: number = 5;
  @LocalStorageProp('codeColor') codeColor: number = 0xFF254FF7;
  @LocalStorageProp('warningColor') warningColor: number = 0xFFD71616;
  @State isFlipped: boolean = false;
  @State currentCode: string = '';
  @State remaining: number = -1;
  private nextCounter: number = 0;

  private resetCounter(): void {
    this.nextCounter = 0;
  }

  private revealToken(): void {
    const isHOTP = this.token0Type === '2';
    const counter = isHOTP ? Math.max(Number(this.token0Counter), this.nextCounter) : -1;
    const snapshot = captureCardOTP(this.token0Secret, this.token0Algorithm, Number(this.token0Digits),
      Number(this.token0Period), this.token0Type, counter);
    this.currentCode = snapshot.code;
    this.remaining = snapshot.remaining;
    if (isHOTP) {
      this.nextCounter = counter + 1;
      postCardAction(this, {
        action: 'message',
        params: {
          action: 'increment_counter',
          tokenUUID: this.token0UUID,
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
        Row() {
          SymbolGlyph($r('sys.symbol.key_fill'))
            .fontSize(16)
            .fontColor([$r('app.color.card_text_primary')])
          Text('OTP令牌')
            .fontSize(12)
            .fontColor($r('app.color.card_text_primary'))
            .fontWeight(FontWeight.Bold)
            .margin({ left: 6 })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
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
        Column() {
          if (!this.isFlipped) {
            this.TokenFrontView()
          } else {
            this.TokenBackView()
          }
        }
        .width('100%')
        .height('100%')
        .borderRadius(8)
        .backgroundColor($r('app.color.card_content_bg'))
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .onClick(() => {
          if (!this.isFlipped) {
            this.revealToken();
          }
          this.isFlipped = !this.isFlipped;
        })
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(12)
    .backgroundColor($r('app.color.card_bg'))
    .padding(8)
  }

  @Builder
  TokenFrontView() {
    Row() {
      // 注: 卡片环境对动态 $rawfile 路径支持受限, 运行时拼接可能致整卡渲染空白,
      // 图标暂用系统符号, 静态 rawfile 图标待卡片侧验证后接入
      SymbolGlyph($r('sys.symbol.key_fill'))
        .fontSize(14)
        .fontColor([$r('app.color.card_text_primary')])
      Column() {
        Text(this.token0Issuer)
          .fontSize(11)
          .fontColor($r('app.color.card_text_primary'))
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.token0Name)
          .fontSize(9)
          .fontColor($r('app.color.card_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .margin({ left: 6 })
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
        .fontSize(18)
        .minFontSize(10)
        .maxFontSize(18)
        .maxLines(1)
        .fontColor(this.currentCodeColor())
        .fontWeight(FontWeight.Bold)
        .letterSpacing(1)
        .fontFamily('monospace')
        .width('100%')
        .layoutWeight(1)
        .clip(true)
      Row({ space: 4 }) {
        Text(this.token0Name || this.token0Issuer)
          .fontSize(9)
          .fontColor($r('app.color.card_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.remaining >= 0) {
          Text(`${this.remaining}s`)
            .fontSize(9)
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
