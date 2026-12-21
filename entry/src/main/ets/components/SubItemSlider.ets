import { AppWindowInfo } from 'common';

import { AppStorageV2 } from "@kit.ArkUI";
import { alignedSymbolFontSize, SETTING_ROW_MIN_HEIGHT, SETTING_ROW_PADDING, SETTING_ROW_DESCRIPTION_HEIGHT } from './SettingStyle';
import { SettingRowText } from './SettingRowText';
import { MaterialTheme } from './MaterialTheme';

export class SliderItem {
  name: ResourceStr = '';
  default: number = 0;
  min: number = 0;
  max: number = 0;
  step?: number = 1;

  constructor() {
  }
}

@Preview
@ComponentV2
export struct SubItemSlider {
  @Require @Param onChange: (index: number, value: number) => void = () => {};
  @Require @Param title: string | Resource = 'aaaa';
  @Require @Param items: SliderItem[] = [{name: "a", default: 2, min: 0, max: 10}];
  @Param disable: boolean = false;
  @Param description: string  | Resource = 'aaa';
  @Local window: AppWindowInfo = AppStorageV2.connect(AppWindowInfo) as AppWindowInfo;
  @Local collapsed: boolean = true;

  // 拖动气泡的实时值；右侧已提交数值直接读 item.default（随偏好@Trace联动，
  // 恢复默认等外部变更也能同步），不再用 @Local 快照，避免两处状态脱节
  @Local tips_value: number[] = this.items.map((item) => item.default);

  build() {
    Column() {
      Row({ space: 12 }) {
        SettingRowText({ title: this.title, description: this.description }).layoutWeight(1)
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontColor([$r('sys.color.font_tertiary')])
            .fontSize(alignedSymbolFontSize(this.getUIContext(), 12))
            .align(Alignment.Center)
            .rotate(this.collapsed ? { angle: 0 } : { angle: 90 })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.window.uiContext?.animateTo({ duration: 200, curve: Curve.Sharp }, () => {
          this.collapsed = !this.collapsed;
        })
      })

      if (!this.collapsed) {
        Blank()
        ForEach(this.items, (item: SliderItem, index: number) => {
          Row() {
            Text(item.name)
              .width('30%')
              .textOverflow({ overflow: TextOverflow.MARQUEE })
            Slider({
              value: item.default,
              min: item.min,
              max: item.max,
              step: item.step
            })
              .systemMaterial(MaterialTheme.systemMaterial('control'))
              .width('60%')
              //.enableHapticFeedback(true)
              .showTips(true, this.tips_value[index].toFixed())
              .sliderInteractionMode(SliderInteraction.SLIDE_AND_CLICK_UP)
              .onChange((value, mode) => {
                this.tips_value[index] = value;
                if (mode === SliderChangeMode.End) {
                  this.onChange(index, value);
                }
              })
            Text(item.default.toString())
              .width('10%')
              .textAlign(TextAlign.End)
              .textOverflow({ overflow: TextOverflow.MARQUEE })
          }
          .justifyContent(FlexAlign.SpaceAround)

        })
      }
    }
    .padding(SETTING_ROW_PADDING)
    .constraintSize({ minHeight: this.description === '' ? SETTING_ROW_MIN_HEIGHT : SETTING_ROW_DESCRIPTION_HEIGHT })
    .justifyContent(FlexAlign.Center)
  }
}
