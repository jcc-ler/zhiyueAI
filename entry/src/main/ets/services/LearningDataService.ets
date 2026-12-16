/**
 * 知跃 AI - 统一学习数据服务
 *
 * 所有页面产生的学习行为都写入同一条事件流（learning_events），
 * 统计、报告、算法诊断都从这里派生，保证"一个事实只有一份数据"。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import {
  LearningEvent,
  LearningStatistics,
  MAX_LEARNING_EVENTS
} from '../models/LearningModels'
import { registerExternalExercises } from '../models/ExerciseBank'
import { runDataExclusive } from './DataWriteLock'

const STORE_NAME: string = 'learning_prefs'
const EVENTS_KEY: string = 'learning_events'

/**
 * 最近一次读取失败的说明。
 * 空字符串表示读取正常；非空时页面应展示"数据读取异常"，而不是装作新用户。
 * 这是任务书 P0-01 第 6 条 / P2-03 的最小落地：读取失败不再被静默伪装成空数据。
 */
let lastReadFailure: string = ''

export function getLastDataReadFailure(): string {
  return lastReadFailure
}

export function clearLastDataReadFailure(): void {
  lastReadFailure = ''
}

// 保存一次学习行为
// eventId 幂等：同一条事件重复提交时直接返回，不产生第二条统计事实
export async function saveLearningEvent(
  context: common.UIAbilityContext,
  event: LearningEvent
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)

    const data = await store.get(EVENTS_KEY, '[]')
    const events: LearningEvent[] = JSON.parse(data as string)

    for (let i = 0; i < events.length; i++) {
      if (events[i].eventId === event.eventId) {
        return
      }
    }

    events.push(event)

    // 只保留最近 MAX_LEARNING_EVENTS 条，防止 Preferences 无限增长
    let trimmed: LearningEvent[] = events
    if (events.length > MAX_LEARNING_EVENTS) {
      trimmed = events.slice(events.length - MAX_LEARNING_EVENTS)
    }

    await store.put(EVENTS_KEY, JSON.stringify(trimmed))
    await store.flush()
    lastReadFailure = ''

  } catch (err) {
    const error = err as BusinessError
    console.error('保存学习行为失败：' + error.message)
    throw new Error('保存学习行为失败：' + error.message)
  }
}

// 获取全部学习记录
export async function getLearningEvents(
  context: common.UIAbilityContext
): Promise<LearningEvent[]> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const data = await store.get(EVENTS_KEY, '[]')
    const events = JSON.parse(data as string) as LearningEvent[]
    lastReadFailure = ''
    return events
  } catch (err) {
    const error = err as BusinessError
    console.error('读取学习行为失败：' + error.message)
    // 记录失败原因，供页面提示"数据读取异常"；不再让调用方误以为这是空进度
    lastReadFailure = '学习事件读取失败：' + error.message
    return []
  }
}

// 取指定日期的学习记录
export async function getLearningEventsByDate(
  context: common.UIAbilityContext,
  date: string
): Promise<LearningEvent[]> {
  const events = await getLearningEvents(context)
  const result: LearningEvent[] = []
  for (let i = 0; i < events.length; i++) {
    if (events[i].sessionDate === date) {
      result.push(events[i])
    }
  }
  return result
}

// 把日期格式化成 YYYY-MM-DD，用于按天去重与连续天数计算
function formatDate(date: Date): string {
  const year = date.getFullYear()
  const month = date.getMonth() + 1
  const day = date.getDate()
  const mm = month < 10 ? '0' + month : '' + month
  const dd = day < 10 ? '0' + day : '' + day
  return year + '-' + mm + '-' + dd
}

// 取出所有"有学习记录"的日期（去重，倒序）
async function getLearningDates(context: common.UIAbilityContext): Promise<string[]> {
  const events = await getLearningEvents(context)
  const dates: string[] = []
  for (let i = events.length - 1; i >= 0; i--) {
    const date = events[i].sessionDate
    if (date !== '' && dates.indexOf(date) < 0) {
      dates.push(date)
    }
  }
  return dates
}

// 累计学习天数（按天去重）
export async function getLearningDays(
  context: common.UIAbilityContext
): Promise<number> {
  const dates = await getLearningDates(context)
  return dates.length
}

/**
 * 连续学习天数：从今天往前数，遇到没有记录的一天就停。
 * 只统计"包含今天"的连续；今天还没学就是 0。
 */
export async function getLearningStreak(
  context: common.UIAbilityContext
): Promise<number> {
  const dates = await getLearningDates(context)
  if (dates.length === 0) {
    return 0
  }
  let streak = 0
  const cursor = new Date()
  while (true) {
    if (dates.indexOf(formatDate(cursor)) < 0) {
      break
    }
    streak++
    cursor.setDate(cursor.getDate() - 1)
  }
  return streak
}

/**
 * 学习数据涉及的全部存储键（P0-02：覆盖新增的提交链数据结构）。
 * 分为三类，清理时按用户选择处理：
 *   · 学习数据：事件、BKT、曝光、错题、练习历史、会话、今日标记
 *   · 提交链：原始事件、待恢复队列、幂等账本、阶段检查点、失败隔离
 *   · 内容包 / 备份：默认保留，只有用户明确选择才删除
 */
const LEARNING_DATA_KEYS: string[] = [
  'learning_events',
  'bkt_knowledge_states',
  'exercise_exposure',
  'practice_history',
  'practice_done_date',
  'practice_session_count',
  'practice_session_state_auto',
  'practice_session_state_grammar',
  'practice_session_state_wrong',
  'practice_session_state_review',
  'placement_done_date',
  'wrong_book',
  'wrong_cleared_at',
  'vocab_done_date',
  'vocab_last_result',
  'vocab_word_states',
  'grammar_last_result',
  'grammar_done_date'
]

// 提交链数据：必须与学习数据一起清理，否则重启恢复会把旧事件重新写回来
export const SUBMISSION_DATA_KEYS: string[] = [
  'answer_event_log',
  'answer_pending_queue',
  'answer_applied_ids',
  'answer_event_progress',
  'answer_failed_events',
  'answer_failed_events_raw',
  'answer_failed_events_raw_log'
]

// 内容包（题库）与备份：清理学习记录时默认保留
export const CONTENT_PACK_KEYS: string[] = [
  'imported_packs',
  'imported_packs_pending',
  'imported_packs_backup',
  'imported_packs_rolledback',
  'imported_questions'
]

export interface ClearDataOptions {
  // 同时删除"我的题库"内容包
  clearContentPacks: boolean
  // 同时删除本地备份快照（data_backup_*）
  clearBackups: boolean
}

export interface ClearDataResult {
  deleted: number
  keptContentPacks: boolean
  keptBackups: boolean
}

/** 供"清除范围说明"与测试使用 */
export function getLearningDataKeys(): string[] {
  const keys: string[] = []
  for (let i = 0; i < LEARNING_DATA_KEYS.length; i++) {
    keys.push(LEARNING_DATA_KEYS[i])
  }
  for (let i = 0; i < SUBMISSION_DATA_KEYS.length; i++) {
    keys.push(SUBMISSION_DATA_KEYS[i])
  }
  return keys
}

/**
 * 清除学习数据（含提交链数据），可选清除内容包与备份。
 *
 * 与写入互斥：清理期间不会插入答题提交/恢复（P0-02 第 3 条）。
 * 清理完成后重置内容包内存注册，保证"我的题库"计数与磁盘一致。
 */
export async function clearLearningData(
  context: common.UIAbilityContext,
  options: ClearDataOptions
): Promise<ClearDataResult> {
  let deleted = 0
  await runDataExclusive(async () => {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const keys: string[] = getLearningDataKeys()
    if (options.clearContentPacks) {
      for (let i = 0; i < CONTENT_PACK_KEYS.length; i++) {
        keys.push(CONTENT_PACK_KEYS[i])
      }
    }
    for (let i = 0; i < keys.length; i++) {
      try {
        await store.delete(keys[i])
        deleted++
      } catch (err) {
        // 键不存在时 delete 可能抛错，忽略即可
      }
    }
    if (options.clearBackups) {
      const all = await store.getAll() as Record<string, string>
      const backupKeys: string[] = Object.keys(all)
        .filter((key: string) => key.indexOf('data_backup_') === 0)
      for (let i = 0; i < backupKeys.length; i++) {
        try {
          await store.delete(backupKeys[i])
          deleted++
        } catch (err) {
          // 忽略
        }
      }
    }
    await store.flush()
  })

  // 清理后重置内存态：内容包注册表（否则界面仍按旧题库计数）
  if (options.clearContentPacks) {
    registerExternalExercises([])
  }
  return {
    deleted: deleted,
    keptContentPacks: !options.clearContentPacks,
    keptBackups: !options.clearBackups
  }
}

/**
 * 兼容旧调用：只清学习数据（含提交链），保留内容包与备份。
 */
export async function clearAllLearningData(
  context: common.UIAbilityContext
): Promise<void> {
  await clearLearningData(context, {
    clearContentPacks: false,
    clearBackups: false
  })
}

// 兜底：练习轮次的偏好计数可能被"清除数据"重置，但答题事件还在。
// 出现这种情况时按"有答题的不同日期数"给一个下限，避免显示 0 轮却又有正确率。
export async function getSessionCountFromEvents(
  context: common.UIAbilityContext
): Promise<number> {
  const events = await getLearningEvents(context)
  const days: string[] = []
  for (let i = 0; i < events.length; i++) {
    const e = events[i]
    if (e.eventType === 'grammar' || e.eventType === 'exercise') {
      if (days.indexOf(e.sessionDate) < 0) {
        days.push(e.sessionDate)
      }
    }
  }
  return days.length
}

// 获取学习统计
export async function getLearningStatistics(
  context: common.UIAbilityContext
): Promise<LearningStatistics> {
  const events = await getLearningEvents(context)

  let vocabularyTotal = 0
  let vocabularyKnown = 0
  let grammarTotal = 0
  let grammarCorrect = 0
  let practiceTotal = 0
  let practiceCorrect = 0

  for (let i = 0; i < events.length; i++) {
    const event = events[i]

    if (event.eventType === 'vocabulary') {
      vocabularyTotal++
      if (event.outcome === 'known') {
        vocabularyKnown++
      }
    }

    if (event.eventType === 'grammar') {
      grammarTotal++
      if (event.outcome === 'correct') {
        grammarCorrect++
      }
    }

    if (event.eventType === 'exercise') {
      practiceTotal++
      if (event.outcome === 'correct') {
        practiceCorrect++
      }
    }
  }

  return {
    vocabularyTotal: vocabularyTotal,
    vocabularyKnown: vocabularyKnown,
    grammarTotal: grammarTotal,
    grammarCorrect: grammarCorrect,
    practiceTotal: practiceTotal,
    practiceCorrect: practiceCorrect,
    totalStudyTime: 0
  }
}
