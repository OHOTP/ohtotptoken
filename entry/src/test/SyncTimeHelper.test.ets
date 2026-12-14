import { describe, it, expect } from '@ohos/hypium';
import { SyncTimeHelper } from 'common';

/**
 * SyncTimeHelper 单元测试(云同步时间戳的格式化/解析/边界)。
 * 从固定 UTC 时间戳的本地字段构造期望值，避免 Windows Previewer 的
 * 本地 Date 构造器与 epoch getter 使用不同夏令时规则导致环境相关误报。
 */
function expectedLocalTime(timestamp: number): string {
  const date = new Date(timestamp);
  const fields = [date.getMonth() + 1, date.getDate(), date.getHours(), date.getMinutes()]
    .map((value: number) => value.toString().padStart(2, '0'));
  return `${date.getFullYear()}-${fields[0]}-${fields[1]} ${fields[2]}:${fields[3]}`;
}

export default function syncTimeHelperTest() {
  describe('syncTimeHelperTest', () => {
    it('formatTimestamp_invalid_returns_empty', 0, () => {
      expect(SyncTimeHelper.formatTimestamp(0)).assertEqual('');
      expect(SyncTimeHelper.formatTimestamp(-5)).assertEqual('');
    });

    it('formatTimestamp_local_time_format', 0, () => {
      const ts = Date.UTC(2026, 3, 23, 6, 30);
      expect(SyncTimeHelper.formatTimestamp(ts)).assertEqual(expectedLocalTime(ts));
      expect(SyncTimeHelper.formatTimestamp(ts).length).assertEqual(16);
    });

    it('formatTimestamp_pads_single_digits', 0, () => {
      const ts = Date.UTC(2026, 0, 4, 19, 7);
      const formatted = SyncTimeHelper.formatTimestamp(ts);
      expect(formatted).assertEqual(expectedLocalTime(ts));
      expect(formatted.substring(5, 7)).assertEqual('01');
      expect(formatted.substring(14, 16)).assertEqual('07');
    });

    it('parseStoredTimestamp_number_passthrough', 0, () => {
      expect(SyncTimeHelper.parseStoredTimestamp(1745385600000)).assertEqual(1745385600000);
      expect(SyncTimeHelper.parseStoredTimestamp(0)).assertEqual(0);
    });

    it('parseStoredTimestamp_numeric_string', 0, () => {
      expect(SyncTimeHelper.parseStoredTimestamp('1745385600000')).assertEqual(1745385600000);
    });

    it('parseStoredTimestamp_empty_or_invalid_returns_zero', 0, () => {
      expect(SyncTimeHelper.parseStoredTimestamp('')).assertEqual(0);
      expect(SyncTimeHelper.parseStoredTimestamp('garbage')).assertEqual(0);
    });

    it('parseStoredTimestamp_legacy_date_string', 0, () => {
      // 旧格式 "YYYY-MM-DD HH:mm" 兼容解析
      let expected = new Date(2026, 3, 23, 14, 30).getTime();
      expect(SyncTimeHelper.parseStoredTimestamp('2026-04-23 14:30')).assertEqual(expected);
    });

    it('yesterday_end_adjacent_to_today_start', 0, () => {
      expect(SyncTimeHelper.getYesterdayEndTs()).assertEqual(SyncTimeHelper.getTodayStartTs() - 1);
    });

    it('isToday_and_isWithinMinutes_reject_nonpositive', 0, () => {
      expect(SyncTimeHelper.isToday(0)).assertFalse();
      expect(SyncTimeHelper.isWithinMinutes(0, 5)).assertFalse();
    });

    it('isSameLocalDay_compares_local_calendar_day_with_explicit_timestamps', 0, () => {
      // 全部使用显式时间戳，不做任何墙钟对齐断言
      const noon = new Date(2026, 5, 15, 12, 0, 0).getTime();
      const sameDayEarly = new Date(2026, 5, 15, 0, 5, 0).getTime();
      const sameDayLate = new Date(2026, 5, 15, 23, 50, 0).getTime();
      const nextDay = new Date(2026, 5, 16, 12, 0, 0).getTime();
      // 任一入参为 0 或负 → 不同日
      expect(SyncTimeHelper.isSameLocalDay(0, 0)).assertFalse();
      expect(SyncTimeHelper.isSameLocalDay(0, noon)).assertFalse();
      expect(SyncTimeHelper.isSameLocalDay(noon, 0)).assertFalse();
      expect(SyncTimeHelper.isSameLocalDay(-1, noon)).assertFalse();
      expect(SyncTimeHelper.isSameLocalDay(noon, -5)).assertFalse();
      // 同一天两端（00:05 与 23:50）→ 同一日
      expect(SyncTimeHelper.isSameLocalDay(sameDayEarly, sameDayLate)).assertTrue();
      // 相邻两天 → 不同日
      expect(SyncTimeHelper.isSameLocalDay(noon, nextDay)).assertFalse();
      // 跨月边界：05-31 23:00 与 06-01 01:00 → 不同日
      const may31 = new Date(2026, 4, 31, 23, 0, 0).getTime();
      const jun1 = new Date(2026, 5, 1, 1, 0, 0).getTime();
      expect(SyncTimeHelper.isSameLocalDay(may31, jun1)).assertFalse();
      // 跨年边界：2026-12-31 23:00 与 2027-01-01 01:00 → 不同日
      const dec31 = new Date(2026, 11, 31, 23, 0, 0).getTime();
      const jan1 = new Date(2027, 0, 1, 1, 0, 0).getTime();
      expect(SyncTimeHelper.isSameLocalDay(dec31, jan1)).assertFalse();
    });
  });
}
