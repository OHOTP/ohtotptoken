import { SubItemButton } from '../../components/SubItemButton';

import { SettingItem } from '../../components/SettingItem';
import { common } from '@kit.AbilityKit';
import { throttle, startBrowsableAbility } from 'common';
import { ROUTE_NAMES, EXTERNAL_URLS } from 'common';
import { WebPage, WebPageParams } from '../WebPage';
import { hdsMaterial, HdsNavigation, HdsNavigationTitleMode, ScrollEffectType } from '@kit.UIDesignKit';
import { SubItemDivider } from '../../components/SubItemDivider';
import { SETTING_PAGE_INSET } from '../../components/SettingStyle';
import { MaterialTheme } from '../../components/MaterialTheme';
import { AppWindowInfo } from 'common';
import { AppStorageV2 } from '@kit.ArkUI';

@Preview
@ComponentV2
export struct FeedbackSheet {
  pageInfos: NavPathStack = new NavPathStack();
  @Require @Param scrollEffectType: ScrollEffectType = ScrollEffectType.IMMERSIVE_GRADIENT_BLUR;
  @Param embedded: boolean = false;
  @Local window: AppWindowInfo = AppStorageV2.connect(AppWindowInfo) as AppWindowInfo;
  private sheetScroller: Scroller = new Scroller();
  private appCtx = AppStorage.get<common.UIAbilityContext>('appContext') as common.UIAbilityContext;

  @Builder
  navDestinationBuilder(name: string, param: Object) {
    if (name === ROUTE_NAMES.WebPage) {
      WebPage({ scrollEffectType: this.scrollEffectType, pageParams: param as WebPageParams })
    }
  }

  build() {
    Column() {
      HdsNavigation(this.pageInfos) {
        Column() {
          List({ scroller: this.sheetScroller, space: 10 }) {
            ListItem() {
              SettingItem({ title: "" }) {
                SubItemButton({
                  navigation: true,
                  text: $r('app.string.feedback_survey')
                })
                  .onClick(throttle((event) => {
                    this.pageInfos.pushPathByName(ROUTE_NAMES.WebPage,
                      new WebPageParams(EXTERNAL_URLS.FEEDBACK_SURVEY, $r('app.string.feedback_survey')));
                  }, 1000))

                SubItemDivider()

                SubItemButton({
                  navigation: true,
                  text: $r('app.string.feedback_github')
                })
                  .onClick(throttle((event) => {
                    startBrowsableAbility(this.appCtx, EXTERNAL_URLS.FEEDBACK_GITHUB);
                  }, 1000))
                //
                // SubItemDivider()
                //
                // SubItemButton({
                //   symbol: $r('sys.symbol.exclamationmark_triangle'),
                //   text: $r('app.string.feedback_urgent')
                // })
                //   .onClick(throttle((event) => {
                //
                //   }, 1000))
              }
            }
            .padding({ left: SETTING_PAGE_INSET, right: SETTING_PAGE_INSET })
          }
          .clip(false)
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          // 滚动末端抬高底部避让区(导航条/小横条)，避免最后一项被遮挡
          .contentEndOffset(this.window.AvoidBottomHeight)
          // 沉浸档透明透出 Sheet 材质(Phase 5.4)，其余档位保持 window_background
          .backgroundColor(MaterialTheme.surfaceBackground($r('app.color.window_background')))
          .layoutWeight(1)
        }
        .width('100%')
        .height('100%')
        // 沉浸档透明透出 Sheet 材质(Phase 5.4)，其余档位保持 window_background
        .backgroundColor(MaterialTheme.surfaceBackground($r('app.color.window_background')))
      }
      .width('100%')
      .height('100%')
      // 嵌入分栏时与左侧设置列表同底色；半模态场景继续按材质策略透出背板。
      .clip(false)
      .backgroundColor(this.embedded ? $r('app.color.window_background') :
        MaterialTheme.surfaceBackground($r('app.color.window_background')))
      .mode(NavigationMode.Stack)
      .navDestination(this.navDestinationBuilder)
      .bindToScrollable([this.sheetScroller])
      .hideBackButton(this.embedded)
      .titleMode(this.embedded ? HdsNavigationTitleMode.MINI : HdsNavigationTitleMode.MODAL)
      .titleBar({
        avoidLayoutSafeArea: this.embedded,
        enableComponentSafeArea: true,
        style: {
          originalStyle: {
            contentStyle: {
              backIconStyle: MaterialTheme.navigationIconStyle(),
              menuStyle: MaterialTheme.navigationIconStyle(),
              titleStyle: {
                mainTitleColor: $r('sys.color.font_primary'),
                subTitleColor: $r('sys.color.font_secondary')
              }
            },
          },
          scrollEffectStyle: MaterialTheme.navigationScrollStyle(),
          scrollEffectOpts: {
            enableScrollEffect: true,
            scrollEffectType: this.scrollEffectType
          },
          systemMaterialEffect: {
            materialType: MaterialTheme.hdsMaterialType(),
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
          }
        },
        content: {
          title: {
            mainTitle: $r('app.string.setting_feedback'),
          },
        }
      })
    }
  }
}
