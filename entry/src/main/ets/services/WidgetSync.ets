/**
 * 知跃 AI - 服务卡片数据同步
 *
 * 卡片展示「今日处方」：最弱知识点、掌握度、到期复习数、更新时间。
 * 数据流：
 *   本地 Preferences（BKT 状态） → WidgetSync 快照 → FormBindingData → 桌面卡片
 *
 * 卡片进程可能先于应用启动，因此这里不依赖任何页面内存状态，
 * 每次刷新都从 Preferences 重新读取，保证卡片与 App 展示同一份数据。
 */

import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { formBindingData, formProvider } from '@kit.FormKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import {
  getAllKnowledgePointIds,
  getKnowledgePointName
} from '../models/KnowledgeCatalog'
import { BKTState, getBKTStates } from '../algorithms/BKTService'
import { diagnoseWeaknesses, isReviewDue } from '../algorithms/AdaptiveExerciseScheduler'
import { buildWeeklyPlan } from '../algorithms/WeeklyPlanner'
import { getLearningEventsByDate } from './LearningDataService'
import { getTodayString } from '../models/VocabularyData'

const DOMAIN: number = 0x0001
const TAG: string = 'WidgetSync'
const STORE_NAME: string = 'learning_prefs'
const FORM_IDS_KEY: string = 'widget_form_ids'
const SNAPSHOT_KEY: string = 'widget_snapshot'

/** 卡片快照：键名与 WidgetCard 的 LocalStorageProp 一一对应 */
export interface WidgetSnapshot {
  headline: string
  weakest: string
  mastery: string
  due: string
  today: string
  plan1: string
  plan2: string
  updated: string
}

function twoDigits(value: number): string {
  return value < 10 ? '0' + value : '' + value
}

function timeText(): string {
  const now = new Date()
  return twoDigits(now.getHours()) + ':' + twoDigits(now.getMinutes())
}

export class WidgetSync {
  /** 首次添加卡片时的占位数据，真实数据随后刷新 */
  static placeholder(): Record<string, string> {
    return {
      'headline': '正在生成今日处方',
      'weakest': '读取本地学习数据',
      'mastery': '--',
      'due': '0',
      'today': '今日 0 题',
      'plan1': '正在读取今日计划',
      'plan2': '',
      'updated': '--'
    }
  }

  /** 读取已添加卡片的 formId 列表 */
  static async cachedFormIds(context: common.Context): Promise<string[]> {
    try {
      const store = await preferences.getPreferences(context, STORE_NAME)
      const raw = await store.get(FORM_IDS_KEY, '[]')
      const array = JSON.parse(raw as string) as string[]
      const ids: string[] = []
      for (let i = 0; i < array.length; i++) {
        if (typeof array[i] === 'string' && (array[i] as string).length > 0) {
          ids.push(array[i] as string)
        }
      }
      return ids
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'read form ids failed %{public}s', JSON.stringify(err))
      return []
    }
  }

  /** 添加卡片时缓存 formId（去重） */
  static async cacheFormId(context: common.Context, formId: string): Promise<void> {
    if (formId.length === 0) {
      return
    }
    try {
      const ids = await WidgetSync.cachedFormIds(context)
      if (ids.indexOf(formId) >= 0) {
        return
      }
      ids.push(formId)
      const store = await preferences.getPreferences(context, STORE_NAME)
      await store.put(FORM_IDS_KEY, JSON.stringify(ids))
      await store.flush()
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'cache form id failed %{public}s', JSON.stringify(err))
    }
  }

  /** 卡片移除时清理 formId */
  static async uncacheFormId(context: common.Context, formId: string): Promise<void> {
    try {
      const ids = await WidgetSync.cachedFormIds(context)
      const next: string[] = []
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] !== formId) {
          next.push(ids[i])
        }
      }
      const store = await preferences.getPreferences(context, STORE_NAME)
      await store.put(FORM_IDS_KEY, JSON.stringify(next))
      await store.flush()
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'uncache form id failed %{public}s', JSON.stringify(err))
    }
  }

  /**
   * 生成快照：
   *   · 从未作答：提示先做 6 题诊断；
   *   · 已作答：最弱知识点 + 掌握度 + 到期复习数。
   */
  static async buildSnapshot(context: common.Context): Promise<WidgetSnapshot> {
    const snapshot: WidgetSnapshot = {
      headline: '先做 6 题诊断',
      weakest: '生成你的起点画像',
      mastery: '--',
      due: '0',
      today: '今日 0 题',
      plan1: '正在读取今日计划',
      plan2: '',
      updated: timeText()
    }
    try {
      const ids = getAllKnowledgePointIds()
      const states: BKTState[] = await getBKTStates(context, ids)
      let weakest: BKTState | undefined = undefined
      let attempts = 0
      let due = 0
      const now = Date.now()
      for (let i = 0; i < states.length; i++) {
        const state = states[i]
        attempts += state.attempts
        if (state.attempts > 0 &&
          (weakest === undefined || state.masteryProbability < weakest.masteryProbability)) {
          weakest = state
        }
        if (isReviewDue(state, now)) {
          due++
        }
      }

      if (attempts === 0 || weakest === undefined) {
        snapshot.headline = '先做 6 题诊断'
        snapshot.weakest = '生成你的起点画像'
        snapshot.mastery = '--'
      } else {
        snapshot.headline = '今天主攻「' + getKnowledgePointName(weakest.knowledgePointId) + '」'
        snapshot.weakest = getKnowledgePointName(weakest.knowledgePointId)
        snapshot.mastery = (weakest.masteryProbability * 100).toFixed(0) + '%'
      }
      snapshot.due = due.toString()
      snapshot.today = await WidgetSync.buildTodayLine(context)
      const planNames = await WidgetSync.buildPlanLines(context, states)
      snapshot.plan1 = planNames[0]
      snapshot.plan2 = planNames[1]
      snapshot.updated = timeText()
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'build snapshot failed %{public}s', JSON.stringify(err))
    }
    return snapshot
  }

  /** 今日计划：本周计划里今天排到的两个知识点（与首页今日任务同源） */
  static async buildPlanLines(context: common.Context, states: BKTState[]): Promise<string[]> {
    try {
      const reports = diagnoseWeaknesses(states, Date.now())
      const plan = buildWeeklyPlan(reports, (new Date().getDay() + 6) % 7)
      for (let i = 0; i < plan.days.length; i++) {
        const day = plan.days[i]
        if (day.isToday) {
          const names: string[] = []
          for (let k = 0; k < day.names.length && k < 2; k++) {
            names.push(day.names[k])
          }
          if (names.length === 0) {
            return ['今天没有排期', '']
          }
          return [names[0], names.length > 1 ? names[1] : '']
        }
      }
      return ['本周计划生成中', '']
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'build plan lines failed %{public}s', JSON.stringify(err))
      return ['读取今日计划失败', '']
    }
  }

  /** 今日进度：已答题数 / 每日目标（与 App 首页同源，读 Preferences） */
  static async buildTodayLine(context: common.Context): Promise<string> {
    try {
      const store = await preferences.getPreferences(context, STORE_NAME)
      const goalValue = await store.get('daily_goal', 20)
      const goal = goalValue as number
      const events = await getLearningEventsByDate(context as common.UIAbilityContext, getTodayString())
      const answered = events.length
      if (answered >= goal) {
        return '今日已完成 ' + answered + ' 题'
      }
      return '今日 ' + answered + ' / ' + goal + ' 题'
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'build today line failed %{public}s', JSON.stringify(err))
      return '今日 -- 题'
    }
  }

  /** 把快照写入本地，供卡片进程读取 */
  static async persist(context: common.Context, snapshot: WidgetSnapshot): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, STORE_NAME)
      await store.put(SNAPSHOT_KEY, JSON.stringify(snapshot))
      await store.flush()
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'persist snapshot failed %{public}s', JSON.stringify(err))
    }
  }

  /** 推送最新快照到指定卡片 */
  static async pushUpdate(context: common.Context, formIds: string[]): Promise<void> {
    if (formIds.length === 0) {
      return
    }
    const snapshot = await WidgetSync.buildSnapshot(context)
    await WidgetSync.persist(context, snapshot)
    const data = formBindingData.createFormBindingData(snapshot)
    for (let i = 0; i < formIds.length; i++) {
      try {
        await formProvider.updateForm(formIds[i], data)
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'update form %{public}s failed %{public}s',
          formIds[i], JSON.stringify(err))
      }
    }
  }

  /** App 侧一键刷新：读取缓存的卡片 ID，没有卡片时静默跳过 */
  static async refresh(context: common.Context): Promise<void> {
    const ids = await WidgetSync.cachedFormIds(context)
    await WidgetSync.pushUpdate(context, ids)
  }
}
