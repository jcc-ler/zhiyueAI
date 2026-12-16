/**
 * 新手引导状态
 *
 * 只做一件事：记住用户是否已经看过首次进入的引导。
 * 存在 learning_prefs 里，和其余本地设置同一个 preferences 仓。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'

const STORE_NAME: string = 'learning_prefs'
const DONE_KEY: string = 'onboarding_done_v1'

async function openStore(context: common.UIAbilityContext): Promise<preferences.Preferences> {
  return await preferences.getPreferences(context, STORE_NAME)
}

export function isOnboardingDoneSync(context: Context): boolean {
  try {
    const store = preferences.getPreferencesSync(context, { name: STORE_NAME })
    return store.getSync(DONE_KEY, false) as boolean
  } catch (err) {
    console.error('读取引导状态失败：' + JSON.stringify(err))
    return false
  }
}

export async function isOnboardingDone(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const store = await openStore(context)
    return store.getSync(DONE_KEY, false) as boolean
  } catch (err) {
    return false
  }
}

export async function markOnboardingDone(context: common.UIAbilityContext): Promise<void> {
  try {
    const store = await openStore(context)
    store.putSync(DONE_KEY, true)
    await store.flush()
  } catch (err) {
    console.error('记录引导状态失败：' + JSON.stringify(err))
  }
}

export async function resetOnboarding(context: common.UIAbilityContext): Promise<void> {
  try {
    const store = await openStore(context)
    store.putSync(DONE_KEY, false)
    await store.flush()
  } catch (err) {
    console.error('重置引导状态失败：' + JSON.stringify(err))
  }
}
