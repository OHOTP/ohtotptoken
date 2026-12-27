import { describe, it, expect } from '@ohos/hypium';
import { alignSymbolFontSizeToPx } from '../main/ets/components/SettingStyle';

/** Issue #229 问题 2：设置行图标字号对齐到整数物理像素（SymbolGlyph 防锯齿） */
export default function settingStyleTest() {
  describe('settingStyleTest', () => {
    it('aligns_symbol_font_size_to_integer_device_px', 0, () => {
      // PC 实测密度 ≈1.8958 px/vp：20fp = 37.92px（非整数）→ 对齐到 38px 后换算回 fp
      const aligned: number = alignSymbolFontSizeToPx(20, 1.8958, 1);
      const px: number = aligned * 1.8958;
      expect(Math.abs(px - 38) < 1e-6).assertTrue();
      expect(aligned !== 20).assertTrue();
      // 声明尺寸量级不变（仍是 ~20vp，不改变布局）
      expect(Math.abs(aligned - 20) < 0.1).assertTrue();

      // 已经落在整数像素的字号保持不变：2 px/vp 下 20fp = 40px
      expect(alignSymbolFontSizeToPx(20, 2, 1)).assertEqual(20);
      // 24fp × 1.8958 = 45.4992px → 四舍五入对齐到 45px
      const chevronPx: number = alignSymbolFontSizeToPx(24, 1.8958, 1) * 1.8958;
      expect(Math.abs(chevronPx - 45) < 1e-6).assertTrue();

      // 字体缩放也参与换算，保证最终仍是整数物理像素
      const scaled: number = alignSymbolFontSizeToPx(20, 1.8958, 1.15);
      const scaledPx: number = scaled * 1.8958 * 1.15;
      expect(Math.abs(scaledPx - Math.round(scaledPx)) < 1e-6).assertTrue();

      // 异常入参回退原字号
      expect(alignSymbolFontSizeToPx(20, 0, 1)).assertEqual(20);
      expect(alignSymbolFontSizeToPx(20, 1.8958, 0)).assertEqual(alignSymbolFontSizeToPx(20, 1.8958, 1));
    });
  });
}
