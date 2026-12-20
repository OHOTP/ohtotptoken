import { LengthMetrics } from '@kit.ArkUI';
import { alignedSymbolFontSize, SETTING_ROW_MIN_HEIGHT, SETTING_ROW_PADDING, SETTING_ROW_ICON_OFFSET } from './SettingStyle';

@Preview
@ComponentV2
export struct SubItemButton {
  @Param symbol: Resource | undefined = $r('sys.symbol.tip_fit_test');
  @Param icon: Resource | undefined = undefined;
  @Require @Param text: ResourceStr | string = 'TEST';
  @Param description: string  | Resource = '';
  @Param descriptionColor: ResourceColor = $r('sys.color.ohos_id_color_text_secondary');
  /** 副标题最大行数，默认 2 行超出省略；传 0 表示不限制行数、完整展示全部文字 */
  @Param descriptionMaxLines: number = 2;
  /** 宽屏设置分栏中当前详情项的选中态。 */
  @Param selected: boolean = false;

  build() {
    ListItem() {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Row({ space: 10 }) {
            if (this.icon !== undefined) {
              Image(this.icon)
                .width(LengthMetrics.vp(20).value)
                .height(LengthMetrics.vp(20).value)
                .fillColor(this.selected ? $r('sys.color.interactive_active') : $r('app.color.str_main'))
                .supportSvg2(true)
            } else {
              SymbolGlyph(this.symbol)
                .fontSize(alignedSymbolFontSize(this.getUIContext(), 20))
                .fontWeight(FontWeight.Medium)
                .fontColor([
                  this.selected ? $r('sys.color.interactive_active') : $r('app.color.str_main')
                ])
            }
            Text(this.text)
              .fontSize($r('sys.float.ohos_id_text_size_body1'))
              .fontColor(this.selected ?
                $r('sys.color.interactive_active') : $r('sys.color.ohos_id_color_text_primary'))
              .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
              .textAlign(TextAlign.Start)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          
          if (this.description != '') {
            if (this.descriptionMaxLines > 0) {
              Text(this.description)
                .width('100%')
                .padding({ left: SETTING_ROW_ICON_OFFSET })
                .fontSize($r('sys.float.ohos_id_text_size_body2'))
                .fontColor(this.descriptionColor)
                .fontWeight(FontWeight.Regular)
                .fontFamily('HarmonyHeiTi')
                .lineHeight(19)
                .textAlign(TextAlign.Start)
                .maxLines(this.descriptionMaxLines)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else {
              // 不设 maxLines：超长自动换行完整显示（官方 arkts-text-faq 推荐做法）
              Text(this.description)
                .width('100%')
                .padding({ left: SETTING_ROW_ICON_OFFSET })
                .fontSize($r('sys.float.ohos_id_text_size_body2'))
                .fontColor(this.descriptionColor)
                .fontWeight(FontWeight.Regular)
                .fontFamily('HarmonyHeiTi')
                .lineHeight(19)
                .textAlign(TextAlign.Start)
            }
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .justifyContent(FlexAlign.Start)
    }
    // 业务选中态使用低强调背板和前景强调色，避免与键盘焦点蓝色闭合框混淆。
    // 按压仅提供背景高亮，鼠标场景继续使用系统悬浮高亮。
    .hoverEffect(HoverEffect.Highlight)
    .selected(this.selected)
    .stateStyles({
      normal: {
        .backgroundColor(Color.Transparent)
      },
      selected: {
        .backgroundColor($r('app.color.itemActivated'))
      },
      pressed: {
        .backgroundColor($r('sys.color.interactive_pressed'))
      },
      clicked: {
        .backgroundColor($r('sys.color.interactive_pressed'))
      }
    })
    .borderRadius($r('sys.float.corner_radius_level8'))
    .accessibilitySelected(this.selected)
    .padding(SETTING_ROW_PADDING)
    .constraintSize({ minHeight: SETTING_ROW_MIN_HEIGHT })

  }
}
