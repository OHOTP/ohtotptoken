import { MaterialTheme } from './MaterialTheme';
import {EnumSelectOption} from 'common';
import { SETTING_ROW_DESCRIPTION_HEIGHT, SETTING_ROW_MIN_HEIGHT, SETTING_ROW_PADDING } from './SettingStyle';
import { SettingRowText } from './SettingRowText';

/**
 * 增强版选择组件，支持枚举值映射
 * 解决enum index与UI index不对等的问题
 *
 * @example
 * ```typescript
 * SubItemEnumSelect({
 *   title: '选择效果',
 *   options: [
 *     { label: '通用模糊', value: 1 },
 *     { label: '过渡模糊', value: 2 },
 *   ],
 *   selected: 1,
 *   onChange: (value: number) => {
 *     console.log('选择了:', value);
 *   }
 * })
 * ```
 */
@Preview
@ComponentV2
export struct SubItemEnumSelect {
  /** 选择变化时的回调函数，参数为选中的枚举值 */
  @Require @Param onChange: (selected: number) => void = () => {};
  /** 标题文本，支持字符串或资源引用 */
  @Require @Param title: string | Resource = '';
  /** 选项数组，包含label和value */
  @Require @Param options: EnumSelectOption[] = [];
  /** 当前选中的枚举值 */
  @Require @Param selected: number;
  /** 是否禁用选择 */
  @Param disable: boolean = false;
  /** 描述文本，支持字符串或资源引用 */
  @Param description: string | Resource = '';

  build() {
    Column() {
      Row({ space: 12 }) {
        SettingRowText({ title: this.title, description: this.description }).layoutWeight(1)

        Select(this.options.map((option: EnumSelectOption) => {
          return { value: option.label as string } as SelectOption;
        }))
          .systemMaterial(MaterialTheme.systemMaterial('control'))
          .enabled(!this.disable)
          .value(this.options.find((opt: EnumSelectOption) => opt.value === this.selected)?.label as string ?? '')
          .selected(this.options.findIndex((opt: EnumSelectOption) => opt.value === this.selected))
          .menuSystemMaterial(MaterialTheme.systemMaterial())
          .onSelect((index: number) => {
            const selectedValue = this.options[index]?.value;
            if (selectedValue !== undefined) {
              this.onChange(selectedValue);
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .padding(SETTING_ROW_PADDING)
    .constraintSize({ minHeight: this.description === '' ? SETTING_ROW_MIN_HEIGHT : SETTING_ROW_DESCRIPTION_HEIGHT })
    .justifyContent(FlexAlign.Center)
  }
}
