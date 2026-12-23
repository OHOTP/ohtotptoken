import { alignedSymbolFontSize, SETTING_ROW_MIN_HEIGHT, SETTING_ROW_PADDING, SETTING_ROW_DESCRIPTION_HEIGHT } from './SettingStyle';
import { SettingRowText } from './SettingRowText';

@Preview
@ComponentV2
export struct SubItemButton {
  @Param symbol: Resource | undefined = undefined;
  @Param navigation: boolean = false;
  @Require @Param text: ResourceStr = 'TEST';
  @Param description: ResourceStr = '';
  @Param descriptionColor: ResourceColor = $r('sys.color.ohos_id_color_text_secondary');
  /** 副标题最大行数，传 0 表示不限制行数。 */
  @Param descriptionMaxLines: number = 2;
  @Param selected: boolean = false;

  build() {
    ListItem() {
      Row({ space: 10 }) {
        if (this.symbol !== undefined) {
          SymbolGlyph(this.symbol)
            .fontSize(alignedSymbolFontSize(this.getUIContext(), 20))
            .fontWeight(FontWeight.Medium)
            .fontColor([this.selected ? $r('sys.color.interactive_active') : $r('app.color.str_main')])
        }
        SettingRowText({
          title: this.text, description: this.description, descriptionColor: this.descriptionColor,
          descriptionMaxLines: this.descriptionMaxLines, selected: this.selected
        }).layoutWeight(1)
        if (this.navigation) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(alignedSymbolFontSize(this.getUIContext(), 12))
            .fontColor([$r('sys.color.font_tertiary')])
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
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
    .constraintSize({ minHeight: this.description === '' ? SETTING_ROW_MIN_HEIGHT : SETTING_ROW_DESCRIPTION_HEIGHT })
  }
}
