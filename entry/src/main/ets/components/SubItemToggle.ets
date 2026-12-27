import { SETTING_ROW_MIN_HEIGHT, SETTING_ROW_PADDING, SETTING_ROW_DESCRIPTION_HEIGHT } from './SettingStyle';
import { SettingRowText } from './SettingRowText';
import { MaterialTheme } from './MaterialTheme';

@Preview
@ComponentV2
export struct SubItemToggle {
  @Require @Param onChange: (isOn: boolean) => void = () => {};
  @Require @Param title: ResourceStr = '';
  @Require @Param isOn: boolean = false;
  @Param disable: boolean = false;
  @Param description: ResourceStr = '';
  @Param descriptionColor: ResourceColor = $r('sys.color.ohos_id_color_text_secondary');

  build() {
    Row({ space: 12 }) {
      SettingRowText({ title: this.title, description: this.description, descriptionColor: this.descriptionColor })
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .systemMaterial(MaterialTheme.systemMaterial('control'))
        .id('ToggleSwitch')
        .width(36)
        .height(20)
        .responseRegion({ x: -6, y: -14, width: 48, height: 48 })
        .onChange((isOn: boolean) => this.onChange(isOn))
        .enabled(!this.disable)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(SETTING_ROW_PADDING)
    .constraintSize({ minHeight: this.description === '' ? SETTING_ROW_MIN_HEIGHT : SETTING_ROW_DESCRIPTION_HEIGHT })
  }
}
