/**
 * 知跃 AI - 诊断测评状态
 *
 * 诊断测评只做一次：做完后首页的推荐才从"按先验排"变成"按你排"。
 * 这里只记录"是否做过"，具体掌握度仍然写在 BKT 状态里，不另存一份。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { getTodayString } from '../models/VocabularyData'

const STORE_NAME: string = 'learning_prefs'
const PLACEMENT_DONE_KEY: string = 'placement_done_date'
// 显式重置时间：有值时一律视为"未诊断"，压过下面的老用户兼容判断
const PLACEMENT_RESET_KEY: string = 'placement_reset_at'

// 是否已经完成过诊断测评（做过一次即为 true，不按天重置）
export async function isPlacementDone(
  context: common.UIAbilityContext
): Promise<boolean> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const resetAt = await store.get(PLACEMENT_RESET_KEY, '')
    const value = await store.get(PLACEMENT_DONE_KEY, '')
    const sessions = await store.get('practice_session_count', 0)
    if ((resetAt as string) !== '') {
      // 用户主动重置过诊断：即使以前练过，也回到"未诊断"
      return false
    }
    if ((value as string) !== '') {
      return true
    }
    // 兼容升级前已有练习记录的用户：不强迫他们重做诊断
    return (sessions as number) > 0
  } catch (err) {
    console.error('读取诊断测评状态失败：' + JSON.stringify(err))
    return false
  }
}

// 标记诊断测评完成
export async function markPlacementDone(
  context: common.UIAbilityContext
): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(PLACEMENT_DONE_KEY, getTodayString())
  try {
    await store.delete(PLACEMENT_RESET_KEY)
  } catch (err) {
    // 键不存在，忽略
  }
  await store.flush()
}

// 重置诊断状态（用于"清除学习数据"或重新测评）
export async function resetPlacement(
  context: common.UIAbilityContext
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    await store.delete(PLACEMENT_DONE_KEY)
    await store.put(PLACEMENT_RESET_KEY, getTodayString())
    await store.flush()
  } catch (err) {
    // 键不存在时删除可能抛错，忽略
  }
}
