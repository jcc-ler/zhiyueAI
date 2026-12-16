import { vibrator } from '@kit.SensorServiceKit'
import { BusinessError } from '@kit.BasicServicesKit'

/**
 * 答题触觉反馈：答对短震、答错长一点，帮助不看屏也能感知对错。
 * 失败静默——有些设备/模拟器没有马达，不能因为震动影响答题。
 */
export function answerFeedback(isCorrect: boolean): void {
  try {
    vibrator.startVibration(
      { type: 'time', duration: isCorrect ? 12 : 26 },
      { id: 0, usage: 'notification' }
    ).catch((err: BusinessError) => {
      console.info('震动失败（可忽略）：' + JSON.stringify(err))
    })
  } catch (err) {
    console.info('震动不可用（可忽略）')
  }
}
