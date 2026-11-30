import { common } from '@kit.AbilityKit';
import { wearEngine } from '@kit.WearEngine';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BleTokenServer, WearEngineServer } from 'common';

const TAG: string = 'ReceiveChannels';

/** 接收通道启动结果：两条通道独立启动，任一就绪即可接收 */
export class ReceiveChannelStatus {
  p2p: boolean = false;
  ble: boolean = false;

  /** 至少一条通道就绪 */
  anyReady(): boolean {
    return this.p2p || this.ble;
  }
}

async function startP2p(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const deviceClient: wearEngine.DeviceClient = wearEngine.getDeviceClient(context);
    const connected: Array<wearEngine.Device> = await deviceClient.getConnectedDevices();
    const randomIds: Array<string> = connected.map((device: wearEngine.Device) => device.randomId);
    await WearEngineServer.getInstance().registerReceiver(randomIds);
    return true;
  } catch (err) {
    hilog.error(0x0000, TAG, `start P2P receive failed: ${JSON.stringify(err)}`);
    return false;
  }
}

async function startBle(): Promise<boolean> {
  try {
    await BleTokenServer.getInstance().start();
    return true;
  } catch (err) {
    hilog.error(0x0000, TAG, `start BLE receive failed: ${JSON.stringify(err)}`);
    return false;
  }
}

/**
 * 启动手表端令牌接收通道（Wear Engine P2P + BLE GATT Server）。
 *
 * **前置条件：隐私政策已同意、ACCESS_BLUETOOTH 已授予。** 本方法不申请权限。
 *
 * 两条通道**并行**启动、互不阻塞（避免 P2P 注册慢/失败拖住 BLE），
 * 返回各自结果供页面提示：
 * - 至少一条就绪 → 显示「等待手机端同步」
 * - 两条都失败 → 页面明确提示失败并允许重试
 */
export async function startReceiveChannels(context: common.UIAbilityContext): Promise<ReceiveChannelStatus> {
  const results: boolean[] = await Promise.all([startP2p(context), startBle()]);
  const status = new ReceiveChannelStatus();
  status.p2p = results[0];
  status.ble = results[1];
  hilog.info(0x0000, TAG, `receive channels ready: p2p=${status.p2p}, ble=${status.ble}`);
  return status;
}
