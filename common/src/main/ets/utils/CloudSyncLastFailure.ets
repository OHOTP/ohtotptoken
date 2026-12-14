import { AppPreference, PREF_KEYS } from './AppPreference';
import { CloudBackupFailureReason } from './CloudBackupResult';

/**
 * 最近一次云备份失败的持久化状态（PREF_KEYS.CLOUD_SYNC_LAST_FAILURE）。
 *
 * 设计要点：
 * - 值为固定结构 JSON `{ failedAt, stage, reason[, detail] }`，字段全部为枚举或时间戳，
 *   不落任何文件名、令牌数量、错误文本——与 cloud-backup-diagnostics 的隐私边界一致。
 * - detail 为可选子原因枚举（当前仅发布后校验阶段使用），存在时追加在 JSON 末尾；
 *   无 detail 的 JSON 与旧版本字节级相同，旧版本读取新 JSON 会忽略未知字段。
 * - 备份整体成功时清除；清除前跨进程重启持续可见（AppPreference 持久化天然保证）。
 * - 结构非法（第三方脏数据、版本变更）一律按"无记录"处理，不抛异常；
 *   detail 脏数据只让 detail 视为缺失，不让失败记录本身失效。
 */

/** 失败所处管线的固定阶段枚举；只表达位置，不携带文件名或数量。 */
export enum CloudSyncFailureStage {
  UNKNOWN = 'UNKNOWN',
  /** 设备身份读取失败 */
  DEVICE_INFO = 'DEVICE_INFO',
  /** 令牌/分组快照读取失败 */
  SNAPSHOT = 'SNAPSHOT',
  /** 备份加密失败 */
  ENCRYPT = 'ENCRYPT',
  /** 暂存写入/关闭失败 */
  WRITE = 'WRITE',
  /** 暂存产物回读校验失败 */
  STAGED_VERIFY = 'STAGED_VERIFY',
  /** 发布（移动到正式名）失败 */
  PUBLISH = 'PUBLISH',
  /** 发布后一致性校验未通过 */
  POST_PUBLISH_VERIFY = 'POST_PUBLISH_VERIFY',
  /** 轮换剪除/清理扫描阶段失败 */
  ROTATE = 'ROTATE',
  /** 图标包备份失败 */
  ICON = 'ICON',
  /** 同步提交失败 */
  SYNC = 'SYNC',
}

/**
 * 失败子原因的固定字符串枚举：只表达分类结论，不携带文件名、数量、路径或错误文本。
 * 当前只由发布后一致性校验阶段（POST_PUBLISH_VERIFY）产生并消费。
 */
export enum CloudSyncFailureDetail {
  /** 正式备份文件重读失败或缺失 */
  POST_VERIFY_READ_FAILED = 'POST_VERIFY_READ_FAILED',
  /** 读回的备份文件内容为空 */
  POST_VERIFY_EMPTY = 'POST_VERIFY_EMPTY',
  /** 读回内容非空但 header 非法 */
  POST_VERIFY_INVALID_HEADER = 'POST_VERIFY_INVALID_HEADER',
  /** Base64/JSON 解码服务不可用 */
  POST_VERIFY_DECODE_UNAVAILABLE = 'POST_VERIFY_DECODE_UNAVAILABLE',
  /** 备份文件头与本次备份不一致（令牌数量或设备标识） */
  POST_VERIFY_MISMATCH = 'POST_VERIFY_MISMATCH',
}

const DETAILS: CloudSyncFailureDetail[] = [
  CloudSyncFailureDetail.POST_VERIFY_READ_FAILED, CloudSyncFailureDetail.POST_VERIFY_EMPTY,
  CloudSyncFailureDetail.POST_VERIFY_INVALID_HEADER, CloudSyncFailureDetail.POST_VERIFY_DECODE_UNAVAILABLE,
  CloudSyncFailureDetail.POST_VERIFY_MISMATCH,
];

/** detail 只配发布后校验阶段；其余阶段不携带子原因。 */
function detailAllowedForStage(detail: CloudSyncFailureDetail, stage: CloudSyncFailureStage): boolean {
  return DETAILS.indexOf(detail) >= 0 && stage === CloudSyncFailureStage.POST_PUBLISH_VERIFY;
}

/** 持久化的失败记录；字段全部为枚举或时间戳。 */
export class CloudSyncLastFailure {
  failedAt: number = 0;
  stage: CloudSyncFailureStage = CloudSyncFailureStage.UNKNOWN;
  reason: CloudBackupFailureReason = CloudBackupFailureReason.UNKNOWN;
  /** 可选子原因；不落值时该键不出现在 JSON 中（字节级与旧格式一致）。 */
  detail?: CloudSyncFailureDetail;
}

/** 详情页渲染分支的纯分类结果（LocalUnit 可测，不持有资源引用）。 */
export interface CloudSyncFailureView {
  stage: CloudSyncFailureStage;
  reason: CloudBackupFailureReason;
  /** 阶段枚举可映射为已知文案；false 时页面展示通用"未知阶段" */
  knownStage: boolean;
  /** 原因枚举可映射为已知文案；false 时页面展示通用失败文案 */
  knownReason: boolean;
  /** 校验子原因；仅当记录携带与阶段匹配的白名单 detail 时存在 */
  detail?: CloudSyncFailureDetail;
}

const STAGES: CloudSyncFailureStage[] = [
  CloudSyncFailureStage.UNKNOWN, CloudSyncFailureStage.DEVICE_INFO, CloudSyncFailureStage.SNAPSHOT,
  CloudSyncFailureStage.ENCRYPT, CloudSyncFailureStage.WRITE, CloudSyncFailureStage.STAGED_VERIFY,
  CloudSyncFailureStage.PUBLISH, CloudSyncFailureStage.POST_PUBLISH_VERIFY, CloudSyncFailureStage.ROTATE,
  CloudSyncFailureStage.ICON, CloudSyncFailureStage.SYNC,
];

const REASONS: CloudBackupFailureReason[] = [
  CloudBackupFailureReason.NONE, CloudBackupFailureReason.NOT_READY, CloudBackupFailureReason.NOT_SIGNED_IN,
  CloudBackupFailureReason.IDENTITY_UNAVAILABLE, CloudBackupFailureReason.BUSY, CloudBackupFailureReason.CLEANUP_PENDING,
  CloudBackupFailureReason.INVALID_TARGET, CloudBackupFailureReason.READ_FAILED, CloudBackupFailureReason.WRITE_FAILED,
  CloudBackupFailureReason.FORMAT_INVALID, CloudBackupFailureReason.DECRYPT_FAILED, CloudBackupFailureReason.DELETE_FAILED,
  CloudBackupFailureReason.ICON_FAILED, CloudBackupFailureReason.SYNC_FAILED, CloudBackupFailureReason.POST_VERIFY_FAILED,
  CloudBackupFailureReason.UNKNOWN,
];

function isValidFailure(record: CloudSyncLastFailure): boolean {
  return record !== null && typeof record === 'object' && Number.isFinite(record.failedAt) && record.failedAt >= 0 &&
    STAGES.indexOf(record.stage) >= 0 && REASONS.indexOf(record.reason) >= 0;
}

/**
 * 记录 → 视图模型的纯映射：null 表示无失败记录（页面不渲染失败行）。
 * 枚举值超出白名单（脏数据）降级为"未知阶段/未知原因"的已知占位，不抛异常。
 * detail 仅在与阶段配对且在白名单内时透出，其余情况视为缺失（不渲染 detail 行）。
 */
export function cloudSyncFailureView(record: CloudSyncLastFailure | null): CloudSyncFailureView | null {
  if (record === null || !isValidFailure(record)) {
    return null;
  }
  const view: CloudSyncFailureView = {
    stage: record.stage, reason: record.reason,
    knownStage: record.stage !== CloudSyncFailureStage.UNKNOWN,
    knownReason: record.reason !== CloudBackupFailureReason.UNKNOWN,
  };
  if (record.detail !== undefined && record.detail !== null &&
    detailAllowedForStage(record.detail, record.stage)) {
    view.detail = record.detail;
  }
  return view;
}

/** CLOUD_SYNC_LAST_FAILURE 键的读写收口；业务层不直接拼装 JSON。 */
export class CloudSyncFailureState {
  /**
   * 记录最近一次备份失败；只写枚举字段。failedAt 为墙钟毫秒时间戳，
   * 仅用于排查定位（诊断/日志对照），当前 UI 不展示、不作任何时效判断。
   * detail 可选：非法值或与阶段不匹配时照常落记录、只省略 detail（不让脏输入丢记录）。
   */
  static record(stage: CloudSyncFailureStage, reason: CloudBackupFailureReason,
    detail?: CloudSyncFailureDetail): void {
    const entry = new CloudSyncLastFailure();
    entry.failedAt = Date.now();
    entry.stage = STAGES.indexOf(stage) >= 0 ? stage : CloudSyncFailureStage.UNKNOWN;
    entry.reason = REASONS.indexOf(reason) >= 0 ? reason : CloudBackupFailureReason.UNKNOWN;
    if (detail !== undefined && detailAllowedForStage(detail, entry.stage)) {
      entry.detail = detail;
    }
    AppPreference.setPreference(PREF_KEYS.CLOUD_SYNC_LAST_FAILURE, JSON.stringify(entry));
  }

  /** 备份整体成功时清除失败状态；键值为空字符串即视为无记录。 */
  static clear(): void {
    AppPreference.setPreference(PREF_KEYS.CLOUD_SYNC_LAST_FAILURE, '');
  }

  /**
   * 读回持久化记录；缺失或结构非法（含第三方脏数据）一律返回 null。
   * detail 脏数据（未知枚举或与 stage 不配对）只视为缺失，记录本身仍然有效。
   */
  static read(): CloudSyncLastFailure | null {
    const raw = AppPreference.getPreference(PREF_KEYS.CLOUD_SYNC_LAST_FAILURE) as string;
    if (typeof raw !== 'string' || raw.length === 0) {
      return null;
    }
    try {
      const parsed = JSON.parse(raw) as CloudSyncLastFailure;
      if (!isValidFailure(parsed)) {
        return null;
      }
      // 重建干净的记录实例：只透出白名单内的字段，不给渲染层泄漏任意 JSON 键。
      const restored = new CloudSyncLastFailure();
      restored.failedAt = parsed.failedAt;
      restored.stage = parsed.stage;
      restored.reason = parsed.reason;
      if (parsed.detail !== undefined && parsed.detail !== null &&
        detailAllowedForStage(parsed.detail, restored.stage)) {
        restored.detail = parsed.detail;
      }
      return restored;
    } catch (_) {
      return null;
    }
  }
}
