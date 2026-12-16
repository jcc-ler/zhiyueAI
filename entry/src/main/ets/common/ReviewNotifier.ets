/**
 * 到期复习提醒（系统通知）
 *
 * 为什么需要：首页横幅只在用户主动打开 App 时可见，
 * 而"该复习了"这件事恰恰发生在用户没打开 App 的时候。
 *
 * 策略：
 *   · 每天最多通知一次（按日期去重），避免刷屏；
 *   · 用户可在「设置 → 学习设置」里关掉；
 *   · 首次触发时向系统申请通知授权，被拒绝就静默跳过，不影响其它功能。
 */

import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { notificationManager } from '@kit.NotificationKit'
import { wantAgent } from '@kit.AbilityKit'
import { hilog } from '@kit.PerformanceAnalysisKit'

const DOMAIN: number = 0x0001
const TAG: string = 'ReviewNotifier'
const STORE_NAME: string = 'learning_prefs'
const ENABLED_KEY: string = 'notify_review'
const LAST_DATE_KEY: string = 'notify_last_date'
const NOTIFICATION_ID: number = 1001

function todayKey(): string {
  const now = new Date()
  const month = now.getMonth() + 1
  const day = now.getDate()
  return now.getFullYear() + '-' + (month < 10 ? '0' + month : '' + month) + '-' + (day < 10 ? '0' + day : '' + day)
}

export async function isReviewNotifyEnabled(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const value = await store.get(ENABLED_KEY, true)
    return value as boolean
  } catch (err) {
    return true
  }
}

export async function setReviewNotifyEnabled(
  context: common.UIAbilityContext,
  enabled: boolean
): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(ENABLED_KEY, enabled)
  await store.flush()
  if (!enabled) {
    try {
      await notificationManager.cancel(NOTIFICATION_ID)
    } catch (err) {
      hilog.warn(DOMAIN, TAG, '取消通知失败 %{public}s', JSON.stringify(err))
    }
  }
}

/** 申请通知授权；已授权或被拒绝都返回是否可用 */
export async function ensureNotificationPermission(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const enabled = await notificationManager.isNotificationEnabled()
    if (enabled) {
      return true
    }
    // requestEnableNotification 只负责弹授权框，返回值不可靠；弹完再查一次真实状态
    await notificationManager.requestEnableNotification(context)
    return await notificationManager.isNotificationEnabled()
  } catch (err) {
    hilog.warn(DOMAIN, TAG, '申请通知授权失败 %{public}s', JSON.stringify(err))
    return false
  }
}

/**
 * 有到期知识点时发一条通知；一天只发一次。
 * 返回是否真的发出去了，便于调用方打日志。
 */
/**
 * 通知点击后直接落到复习中心。
 * EntryAbility 已支持 want.parameters.page（practice/module/review 白名单），
 * 所以这里只把 page=review 塞进 WantAgent，冷启动和热启动走同一条路由。
 */
async function buildReviewWantAgent() {
  const info: wantAgent.WantAgentInfo = {
    wants: [{
      bundleName: 'com.zhiyue.app',
      abilityName: 'EntryAbility',
      parameters: { page: 'review' }
    }],
    actionType: wantAgent.OperationType.START_ABILITY,
    requestCode: 1001,
    wantAgentFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
  }
  return await wantAgent.getWantAgent(info)
}

export async function notifyDueReview(
  context: common.UIAbilityContext,
  dueCount: number
): Promise<boolean> {
  if (dueCount <= 0) {
    return false
  }
  try {
    if (!await isReviewNotifyEnabled(context)) {
      return false
    }
    const store = await preferences.getPreferences(context, STORE_NAME)
    const last = await store.get(LAST_DATE_KEY, '') as string
    if (last === todayKey()) {
      return false
    }
    if (!await ensureNotificationPermission(context)) {
      return false
    }
    const request: notificationManager.NotificationRequest = {
      id: NOTIFICATION_ID,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: '该复习了',
          text: '有 ' + dueCount + ' 个知识点到期，花 3 分钟清一下',
          additionalText: '知跃学习 · 间隔复习'
        }
      },
    }
    try {
      request.wantAgent = await buildReviewWantAgent()
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'wantAgent 构建失败 %{public}s', JSON.stringify(err))
    }
    await notificationManager.publish(request)
    await store.put(LAST_DATE_KEY, todayKey())
    await store.flush()
    hilog.info(DOMAIN, TAG, '到期复习通知已发送 due=%{public}d', dueCount)
    return true
  } catch (err) {
    hilog.warn(DOMAIN, TAG, '发送通知失败 %{public}s', JSON.stringify(err))
    return false
  }
}

/**
 * 立即发一条到期复习通知（不等每日去重）。
 * 用在"用户刚授权完/设置里手动测一下"的场景，避免第一次授权时
 * requestEnableNotification 弹框尚未返回就被判定为无权限而错过当天。
 */
export async function sendReviewNotificationNow(
  context: common.UIAbilityContext,
  dueCount: number
): Promise<boolean> {
  try {
    if (!await ensureNotificationPermission(context)) {
      return false
    }
    const count = dueCount > 0 ? dueCount : 1
    const request: notificationManager.NotificationRequest = {
      id: NOTIFICATION_ID,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: '该复习了',
          text: '有 ' + count + ' 个知识点到期，花 3 分钟清一下',
          additionalText: '知跃学习 · 间隔复习'
        }
      }
    }
    try {
      request.wantAgent = await buildReviewWantAgent()
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'wantAgent 构建失败 %{public}s', JSON.stringify(err))
    }
    await notificationManager.publish(request)
    const store = await preferences.getPreferences(context, STORE_NAME)
    await store.put(LAST_DATE_KEY, todayKey())
    await store.flush()
    hilog.info(DOMAIN, TAG, '手动通知已发送 count=%{public}d', count)
    return true
  } catch (err) {
    hilog.warn(DOMAIN, TAG, '手动通知失败 %{public}s', JSON.stringify(err))
    return false
  }
}
