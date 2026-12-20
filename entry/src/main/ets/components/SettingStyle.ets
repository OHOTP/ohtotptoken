import { UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';

/**
 * SettingStyle — 设置分组列表的统一设计规范
 *
 * 统一分组列表的设计数值：普通卡片圆角使用系统 16vp Token、行内边距 16/14、0.5px 系统分隔线
 * （左缩进 46 与“我的”页图标后的文字对齐，无图标行也保持一致）、页面级左右留白 16。
 * SettingItem 与 SubItem* 系列统一从这里取值，避免数值散落各处。
 *
 * 分组容器是唯一的卡片背景层，子项保持透明，避免叠加背景。
 */
export const SETTING_GROUP_RADIUS: Length = $r('sys.float.corner_radius_level8');

export const SETTING_ROW_PADDING: Padding = { left: 16, right: 16, top: 14, bottom: 14 };

// 描述与标题文字对齐：跳过 20vp 图标和 10vp 图文间距。
export const SETTING_ROW_ICON_OFFSET: number = 30;

/**
 * 行最小高度，取官方 UX 规范效率型列表单行档 56vp（通用高度档：48/56/64/72/96）。
 * 高度按内容分档而非完全等高：无副标题的单行补齐到 56 档（内容垂直居中）；
 * 带副标题的行内容高约 73vp，自然落入官方双行 72 档，不做强制约束。
 */
export const SETTING_ROW_MIN_HEIGHT: number = 56;

export const SETTING_PAGE_INSET: number = 16;

// 行边距 16vp + 图标 20vp + 图文间距 10vp。
export const SETTING_DIVIDER_INSET_LEFT: number = 46;

export const SETTING_DIVIDER_INSET_RIGHT: number = 16;

export const SETTING_TITLE_INSET_LEFT: number = 16;

export const SETTING_TITLE_INSET_VERTICAL: number = 8;

/**
 * 设置行图标字号对齐到**整数物理像素**（修复 Issue #229 问题 2 的 SymbolGlyph 锯齿）。
 *
 * SymbolGlyph 的 fontSize 单位是 fp：实际 px = fp × 屏幕密度 × 字体缩放。
 * 例如 20fp 在 1.896 px/vp 的 PC 屏上等于 37.92px，字形被光栅化在非整数像素网格上，
 * 曲线边缘出现锯齿（审核实测锯齿值 92~104，阈值 90）。
 * 这里把目标 px 四舍五入到整数（38px）后再按当前密度/字体缩放换算回 fp，
 * 字形按整数像素渲染，同时保持声明的 vp 尺寸不变（仍是 20vp 量级）。
 *
 * 取不到密度等异常场景直接回退为原字号，不影响布局。
 */
/** 纯函数：按屏幕密度与字体缩放，把 fp 字号对齐到整数物理像素（见 alignedSymbolFontSize） */
export function alignSymbolFontSizeToPx(fpSize: number, density: number, fontScale: number): number {
  if (!(fpSize > 0) || !(density > 0)) {
    return fpSize;
  }
  const scale: number = fontScale > 0 ? fontScale : 1;
  const pxPerFp: number = density * scale;
  const px: number = Math.max(1, Math.round(fpSize * pxPerFp));
  return px / pxPerFp;
}

export function alignedSymbolFontSize(uiContext: UIContext, fpSize: number = 20): number {
  try {
    const density: number = uiContext.vp2px(1);
    const host: common.UIAbilityContext | undefined = uiContext.getHostContext() as common.UIAbilityContext | undefined;
    const rawScale: number = host?.config?.fontSizeScale ?? 1;
    return alignSymbolFontSizeToPx(fpSize, density, rawScale);
  } catch (_) {
    return fpSize;
  }
}
