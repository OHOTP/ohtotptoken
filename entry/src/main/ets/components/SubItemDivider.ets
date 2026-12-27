
import { SETTING_ROW_ICON_OFFSET, SETTING_TITLE_INSET_LEFT } from './SettingStyle';

@Preview
@ComponentV2
export struct SubItemDivider {
  @Param hasIcon: boolean = false;

  build() {
    Divider()
      .strokeWidth('1px')
      .color($r('sys.color.ohos_id_color_list_separator'))
      .margin({
        left: SETTING_TITLE_INSET_LEFT + (this.hasIcon ? SETTING_ROW_ICON_OFFSET : 0),
        right: SETTING_TITLE_INSET_LEFT
      })
  }
}
