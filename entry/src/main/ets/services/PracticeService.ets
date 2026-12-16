/**
 * 知跃 AI - 智能练习服务
 *
 * 把"算法"与"存储"粘在一起：
 *   · 读取全部知识点掌握度（BKT）
 *   · 读取题目曝光记录
 *   · 调用调度器生成处方
 *   · 练习结束后落盘练习记录、更新曝光、标记今日已完成
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import {
  ItemExposure,
  LearningEvent,
  PracticeRecord,
  SavedPracticeSession,
  WrongRecord
} from '../models/LearningModels'
import {
  getAllKnowledgePointIds,
  getKnowledgePointName,
  getKnowledgePointIdsByGoal,
  KnowledgeDomain,
  VOCAB_ACADEMIC_CORE
} from '../models/KnowledgeCatalog'
import { Exercise, getExerciseById } from '../models/ExerciseBank'
import {
  LearningModule,
  getModuleById,
  getModuleExercises
} from '../models/ModuleCatalog'
import { getBKTStates } from '../algorithms/BKTService'
import {
  PracticePlan,
  PlanOptions,
  ScheduledExercise,
  planSession,
  rankWrongCandidates,
  DEFAULT_SESSION_ITEMS
} from '../algorithms/AdaptiveExerciseScheduler'
import { saveLearningEvent } from './LearningDataService'
import { loadLearningGoal } from './GoalService'
import { getTodayString } from '../models/VocabularyData'

const STORE_NAME: string = 'learning_prefs'
const EXPOSURE_KEY: string = 'exercise_exposure'
const HISTORY_KEY: string = 'practice_history'
const DONE_DATE_KEY: string = 'practice_done_date'
const SESSION_COUNT_KEY: string = 'practice_session_count'
const WRONG_KEY: string = 'wrong_book'
// 错题"已答对清除"的时间戳 tombstone：防止旧的答对事件把新错误抹掉
const CLEARED_AT_KEY: string = 'wrong_cleared_at'
const SESSION_STATE_KEY: string = 'practice_session_state'
// 最多保留的历史练习次数
const MAX_HISTORY: number = 20
// 一次错题重做最多几道题
const MAX_WRONG_ITEMS: number = 8

// 练习模式：'auto' 为智能处方，'wrong' 为错题重做。
// 用模块级变量而不是路由参数，避免 ArkTS 里对 Object 参数做类型转换。
let pendingPracticeMode: string = 'auto'

export function requestPracticeMode(mode: string): void {
  pendingPracticeMode = mode
}

// 取一次即消费，防止下次进入练习页时误用上次的模式
export function consumePracticeMode(): string {
  const mode = pendingPracticeMode
  pendingPracticeMode = 'auto'
  return mode
}

// 读取题目曝光记录
export async function loadExposures(
  context: common.UIAbilityContext
): Promise<Record<string, ItemExposure>> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(EXPOSURE_KEY, '{}')
    return JSON.parse(raw as string) as Record<string, ItemExposure>
  } catch (err) {
    console.error('读取题目曝光记录失败，按空记录继续')
    return {}
  }
}

// 记录一次题目曝光
// eventId / timestamp 为幂等与乱序保护：同一事件重放不再累加，旧事件晚到不回退
export async function recordExposure(
  context: common.UIAbilityContext,
  exerciseId: string,
  knowledgePointId: string,
  isCorrect: boolean,
  eventId: string = '',
  timestamp: number = 0
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(EXPOSURE_KEY, '{}')
    const exposures = JSON.parse(raw as string) as Record<string, ItemExposure>

    const existing = exposures[exerciseId]
    if (existing === undefined) {
      exposures[exerciseId] = {
        exerciseId: exerciseId,
        knowledgePointId: knowledgePointId,
        timesSeen: 1,
        lastSeenAt: timestamp > 0 ? timestamp : Date.now(),
        lastCorrect: isCorrect,
        lastEventId: eventId,
        lastEventAt: timestamp
      }
    } else {
      // 同一事件重放：直接返回，避免曝光次数被重复抬高
      if (eventId !== '' && existing.lastEventId === eventId) {
        return
      }
      // 旧事件晚到：不回退曝光状态（保序队列下的第二道防线）
      let lastAt: number = 0
      const storedAt = existing.lastEventAt
      if (storedAt !== undefined) {
        lastAt = storedAt
      }
      if (timestamp > 0 && lastAt > 0 && timestamp < lastAt) {
        return
      }
      existing.timesSeen = existing.timesSeen + 1
      existing.lastSeenAt = timestamp > 0 ? timestamp : Date.now()
      existing.lastCorrect = isCorrect
      existing.lastEventId = eventId
      existing.lastEventAt = timestamp > 0 ? timestamp : existing.lastEventAt
      exposures[exerciseId] = existing
    }

    await store.put(EXPOSURE_KEY, JSON.stringify(exposures))
    await store.flush()
  } catch (err) {
    const error = err as BusinessError
    console.error('保存题目曝光记录失败：' + error.message)
    throw new Error('保存题目曝光记录失败：' + error.message)
  }
}

// 生成今日练习处方
// P1-02：学习目标决定候选范围；目标覆盖的知识点少于 3 个时退回全量，
// 避免"目标太窄导致排不出题"。
export async function buildPracticePlan(
  context: common.UIAbilityContext,
  itemCount: number = DEFAULT_SESSION_ITEMS,
  goal: string = ''
): Promise<PracticePlan> {
  const ids = getAllKnowledgePointIds()
  const states = await getBKTStates(context, ids)
  const exposures = await loadExposures(context)

  const effectiveGoal: string = goal === '' ? await loadLearningGoal(context) : goal
  let allowed: string[] = getKnowledgePointIdsByGoal(effectiveGoal)
  if (allowed.length < 3) {
    allowed = ids
  }

  return planSession(states, exposures, {
    itemCount: itemCount,
    strategy: 'expected-gain',
    allowedKnowledgePointIds: allowed
  })
}

/**
 * Agent 生成的练习处方：受控题量 + 可选领域，复用同一套 EGS 约束。
 * 用户在 Agent 对话里确认后，Practice 页用同一个请求重新生成题目，
 * 保证“Agent 说 3 题语法，进入练习也是 3 题语法”。
 */
export interface AgentPracticeRequest {
  itemCount: number
  // '' = 不限制；'grammar' / 'vocabulary'
  domain: string
}

export async function buildAgentPracticePlan(
  context: common.UIAbilityContext,
  request: AgentPracticeRequest
): Promise<PracticePlan> {
  const ids = getAllKnowledgePointIds()
  const states = await getBKTStates(context, ids)
  const exposures = await loadExposures(context)
  const goal = await loadLearningGoal(context)
  let allowed: string[] = getKnowledgePointIdsByGoal(goal)
  if (allowed.length < 3) {
    allowed = ids
  }

  let itemCount = Math.round(request.itemCount)
  if (!Number.isFinite(itemCount) || itemCount < 1) {
    itemCount = 1
  }
  if (itemCount > 10) {
    itemCount = 10
  }

  const options: PlanOptions = {
    itemCount: itemCount,
    strategy: 'expected-gain',
    allowedKnowledgePointIds: allowed
  }
  if (request.domain === 'grammar') {
    options.domain = 'grammar' as KnowledgeDomain
  } else if (request.domain === 'vocabulary') {
    options.domain = 'vocabulary' as KnowledgeDomain
  }
  return planSession(states, exposures, options)
}

/**
 * 语法专项：只从语法知识点里排题。
 * 与智能处方共用同一套诊断/前置/难度/去重逻辑，只是收窄了领域，
 * 避免"语法专项里冒出词汇题"这种尴尬。
 */
export async function buildGrammarPlan(
  context: common.UIAbilityContext,
  itemCount: number = 5
): Promise<PracticePlan> {
  const ids = getAllKnowledgePointIds()
  const states = await getBKTStates(context, ids)
  const exposures = await loadExposures(context)
  return planSession(states, exposures, {
    itemCount: itemCount,
    domain: 'grammar',
    strategy: 'expected-gain'
  })
}

/**
 * 复习中心：只排"已到期"的知识点。
 * 掌握度越高、半衰期越长，复习间隔越长；答对拉长半衰期，答错缩短。
 */
export async function buildReviewPlan(
  context: common.UIAbilityContext,
  itemCount: number = 6
): Promise<PracticePlan> {
  const ids = getAllKnowledgePointIds()
  const states = await getBKTStates(context, ids)
  const exposures = await loadExposures(context)
  return planSession(states, exposures, {
    itemCount: itemCount,
    strategy: 'expected-gain',
    reviewOnly: true
  })
}

// 读取练习历史（新的在前）
export async function loadPracticeHistory(
  context: common.UIAbilityContext
): Promise<PracticeRecord[]> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(HISTORY_KEY, '[]')
    return JSON.parse(raw as string) as PracticeRecord[]
  } catch (err) {
    return []
  }
}

// 取最近一次练习记录
export async function getLatestPracticeRecord(
  context: common.UIAbilityContext
): Promise<PracticeRecord | undefined> {
  const history = await loadPracticeHistory(context)
  return history.length === 0 ? undefined : history[0]
}

// 练习次数
export async function getPracticeSessionCount(
  context: common.UIAbilityContext
): Promise<number> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const value = await store.get(SESSION_COUNT_KEY, 0)
  return value as number
}

// 保存一次练习记录，并标记今日已完成
export async function savePracticeRecord(
  context: common.UIAbilityContext,
  record: PracticeRecord,
  mode: string = 'auto'
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)

    const history = await loadPracticeHistory(context)
    history.unshift(record)
    while (history.length > MAX_HISTORY) {
      history.pop()
    }
    await store.put(HISTORY_KEY, JSON.stringify(history))
    await store.put(DONE_DATE_KEY, record.date)
    // 语法专项也要点亮首页的"语法训练"任务
    if (mode === 'grammar') {
      await store.put('grammar_done_date', record.date)
    }

    const count = await store.get(SESSION_COUNT_KEY, 0)
    await store.put(SESSION_COUNT_KEY, (count as number) + 1)
    await store.flush()
  } catch (err) {
    const error = err as BusinessError
    console.error('保存练习记录失败：' + error.message)
  }
}

// 今日是否已经完成过一次智能练习
export async function isPracticeDoneToday(
  context: common.UIAbilityContext
): Promise<boolean> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const date = await store.get(DONE_DATE_KEY, '')
    return (date as string) === getTodayString()
  } catch (err) {
    return false
  }
}

// ---------- 断点续做 ----------

// 断点续做按模式分开存：自动处方 / 语法专项 / 错题重做互不覆盖
function sessionKey(mode: string): string {
  return SESSION_STATE_KEY + '_' + mode
}

// 保存当前练习会话（每答一题刷新一次）
export async function savePracticeSessionState(
  context: common.UIAbilityContext,
  state: SavedPracticeSession
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    await store.put(sessionKey(state.mode), JSON.stringify(state))
    await store.flush()
  } catch (err) {
    console.error('保存练习进度失败：' + JSON.stringify(err))
  }
}

// 读取上次未完成的练习；只接受"今天的、同一模式的"快照
export async function loadPracticeSessionState(
  context: common.UIAbilityContext,
  mode: string
): Promise<SavedPracticeSession | undefined> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(sessionKey(mode), '')
    const text = raw as string
    if (text === '') {
      return undefined
    }
    const state = JSON.parse(text) as SavedPracticeSession
    if (state.date !== getTodayString()) {
      return undefined
    }
    return state
  } catch (err) {
    console.error('读取练习进度失败，按无进度处理')
    return undefined
  }
}

// 完成或放弃练习后清除进度
export async function clearPracticeSessionState(
  context: common.UIAbilityContext,
  mode: string
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    await store.delete(sessionKey(mode))
    await store.flush()
  } catch (err) {
    // 键不存在时删除可能抛错，忽略
  }
}

// 把一次作答同时写入学习事件流（供统计与后续分析）
// eventId 由调用方给出时复用同一个 ID，保证重放不会产生两条统计事件
export async function savePracticeAnswerEvent(
  context: common.UIAbilityContext,
  exerciseId: string,
  knowledgePointId: string,
  isCorrect: boolean,
  eventType: string = 'exercise',
  eventId: string = ''
): Promise<void> {
  const event: LearningEvent = {
    eventId: eventId === '' ? 'practice_' + exerciseId + '_' + Date.now() : eventId,
    eventType: eventType === 'grammar' ? 'grammar' : 'exercise',
    contentId: exerciseId,
    knowledgePointId: knowledgePointId,
    outcome: isCorrect ? 'correct' : 'incorrect',
    timestamp: Date.now(),
    sessionDate: getTodayString()
  }
  await saveLearningEvent(context, event)
}

// ---------- 错题本 ----------

// 读取错题本
export async function loadWrongBook(
  context: common.UIAbilityContext
): Promise<WrongRecord[]> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(WRONG_KEY, '[]')
    return JSON.parse(raw as string) as WrongRecord[]
  } catch (err) {
    console.error('读取错题本失败，按空处理')
    return []
  }
}

// 记录一次答错：同一题累加次数并刷新时间
// eventId / timestamp 幂等 + 乱序保护：同一事件不重复加 1；
// tombstone（wrong_cleared_at）保证"旧的答对"不会把"新的答错"抹掉。
export async function recordWrongAnswer(
  context: common.UIAbilityContext,
  exerciseId: string,
  knowledgePointId: string,
  selectedIndex: number,
  eventId: string = '',
  timestamp: number = 0
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const clearedRaw = await store.get(CLEARED_AT_KEY, '{}')
    let clearedAt: Record<string, number> = {}
    try {
      clearedAt = JSON.parse(clearedRaw as string) as Record<string, number>
    } catch (err) {
      clearedAt = {}
    }
    // 这条答错事件早于最近一次"答对清除" → 属于旧事件重放，忽略
    let cleared: number = 0
    const storedCleared = clearedAt[exerciseId]
    if (storedCleared !== undefined) {
      cleared = storedCleared
    }
    if (timestamp > 0 && cleared > 0 && timestamp <= cleared) {
      return
    }

    const records = await loadWrongBook(context)
    let found = false
    for (let i = 0; i < records.length; i++) {
      if (records[i].exerciseId === exerciseId) {
        found = true
        if (eventId !== '' && records[i].lastEventId === eventId) {
          return
        }
        let lastAt: number = 0
        const storedAt = records[i].lastEventAt
        if (storedAt !== undefined) {
          lastAt = storedAt
        }
        if (timestamp > 0 && lastAt > 0 && timestamp < lastAt) {
          return
        }
        records[i].wrongCount = records[i].wrongCount + 1
        records[i].lastWrongAt = timestamp > 0 ? timestamp : Date.now()
        records[i].lastSelectedIndex = selectedIndex
        records[i].lastEventId = eventId
        records[i].lastEventAt = timestamp
      }
    }
    if (!found) {
      records.push({
        exerciseId: exerciseId,
        knowledgePointId: knowledgePointId,
        wrongCount: 1,
        lastWrongAt: timestamp > 0 ? timestamp : Date.now(),
        lastSelectedIndex: selectedIndex,
        lastEventId: eventId,
        lastEventAt: timestamp
      })
    }
    await store.put(WRONG_KEY, JSON.stringify(records))
    await store.flush()
  } catch (err) {
    console.error('写入错题本失败：' + JSON.stringify(err))
    throw new Error('写入错题本失败')
  }
}

// 答对后从错题本移出（说明已经掌握）
// 旧的"答对"事件不能删掉更新的"答错"记录：timestamp 落后时直接忽略。
export async function clearWrongAnswer(
  context: common.UIAbilityContext,
  exerciseId: string,
  eventId: string = '',
  timestamp: number = 0
): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const records = await loadWrongBook(context)
    const kept: WrongRecord[] = []
    let removed = false
    let blockedByNewer = false
    for (let i = 0; i < records.length; i++) {
      if (records[i].exerciseId === exerciseId) {
        if (timestamp > 0 && timestamp < records[i].lastWrongAt) {
          // 这条"答对"发生在新错误之前，属于旧事件，不能删
          blockedByNewer = true
          kept.push(records[i])
        } else {
          removed = true
        }
      } else {
        kept.push(records[i])
      }
    }
    if (removed) {
      await store.put(WRONG_KEY, JSON.stringify(kept))
      const clearedRaw = await store.get(CLEARED_AT_KEY, '{}')
      let clearedAt: Record<string, number> = {}
      try {
        clearedAt = JSON.parse(clearedRaw as string) as Record<string, number>
      } catch (err) {
        clearedAt = {}
      }
      clearedAt[exerciseId] = timestamp > 0 ? timestamp : Date.now()
      await store.put(CLEARED_AT_KEY, JSON.stringify(clearedAt))
      await store.flush()
    } else if (blockedByNewer) {
      // 记录保留，不写 tombstone：未来更新的答错仍然有效
      await store.flush()
    }
  } catch (err) {
    console.error('更新错题本失败：' + JSON.stringify(err))
    throw new Error('更新错题本失败')
  }
}

// 错题数量
export async function getWrongCount(
  context: common.UIAbilityContext
): Promise<number> {
  const records = await loadWrongBook(context)
  return records.length
}

/**
 * 生成"错题重做"处方：与智能处方同构，因此练习页可以零改动复用。
 * 排序规则见 rankWrongCandidates（错得多优先，其次最近错的）。
 */
export async function buildWrongBookPlan(
  context: common.UIAbilityContext,
  kpId: string = ''
): Promise<PracticePlan> {
  const allRecords = await loadWrongBook(context)
  const records = kpId === ''
    ? allRecords
    : allRecords.filter((r: WrongRecord) => r.knowledgePointId === kpId)
  const ranked = rankWrongCandidates(records, MAX_WRONG_ITEMS)

  const items: ScheduledExercise[] = []
  const focusIds: string[] = []
  let seconds = 0

  for (let i = 0; i < ranked.length; i++) {
    const record = ranked[i]
    const exercise = getExerciseById(record.exerciseId)
    if (exercise === undefined) {
      continue
    }
    items.push({
      exercise: exercise,
      role: 'review',
      reason: '这道题错过 ' + record.wrongCount + ' 次，重做一次确认掌握'
    })
    if (focusIds.indexOf(record.knowledgePointId) < 0) {
      focusIds.push(record.knowledgePointId)
    }
    seconds += exercise.estimatedSeconds
  }

  const rationale: string[] = []
  let headline = ''
  if (items.length === 0) {
    headline = '暂时没有错题，继续保持'
    rationale.push('错题本为空：答错的题会自动收录，答对后自动移出。')
  } else {
    headline = '错题重做：共 ' + items.length + ' 题'
    const names: string[] = []
    for (let i = 0; i < focusIds.length; i++) {
      names.push(getKnowledgePointName(focusIds[i]))
    }
    rationale.push('来源：错题本按「错误次数 → 最近出错时间」排序，取前 ' +
      items.length + ' 道重做。')
    rationale.push('涉及知识点：' + names.join('、') + '。')
    rationale.push('答对后该题会移出错题本；再次答错会累加错误次数。')
  }

  return {
    sessionId: 'wrong-' + Date.now(),
    createdAt: Date.now(),
    headline: headline,
    items: items,
    focusKnowledgePointIds: focusIds,
    rationale: rationale,
    estimatedMinutes: Math.max(1, Math.round(seconds / 60)),
    isMaintenance: false
  }
}

/**
 * 知识点定向练习：
 * 只针对指定知识点生成题目。
 * 如果前置知识未达标，调度器会优先安排前置知识。
 */
export async function buildTargetedPracticePlan(
  context: common.UIAbilityContext,
  knowledgePointId: string,
  itemCount: number = 4
): Promise<PracticePlan> {
  const ids = getAllKnowledgePointIds()
  const states = await getBKTStates(context, ids)
  const exposures = await loadExposures(context)

  return planSession(states, exposures, {
    itemCount: itemCount,
    strategy: 'expected-gain',
    targetKnowledgePointId: knowledgePointId
  })
}

/* ---------------------------------------------------------------------------
 * 自由练习：用户自己选模块、题量、难度
 *
 * 与智能处方的区别：
 *   · 智能处方由 EGS 决定"练什么"，会做前置替换；
 *   · 自由练习由用户决定"练什么"，只做模块轮转 + 曝光去重 + 难度过滤，
 *     不替用户改目标，也不因为前置没达标就把题换掉。
 * 练习结果仍然写回同一套 BKT / 错题本 / 曝光记录。
 * ------------------------------------------------------------------------- */

export interface FreePracticeRequest {
  moduleIds: string[]
  itemCount: number
  // 0 = 自适应（按当前掌握度匹配）；1 / 2 / 3 = 指定难度
  difficulty: number
}

let pendingFreeRequest: FreePracticeRequest | undefined = undefined

export function requestFreePractice(request: FreePracticeRequest): void {
  pendingFreeRequest = request
}

export function consumeFreePracticeRequest(): FreePracticeRequest | undefined {
  const request = pendingFreeRequest
  pendingFreeRequest = undefined
  return request
}

let pendingAgentRequest: AgentPracticeRequest | undefined = undefined

export function requestAgentPractice(request: AgentPracticeRequest): void {
  pendingAgentRequest = {
    itemCount: request.itemCount,
    domain: request.domain
  }
}

export function consumeAgentPracticeRequest(): AgentPracticeRequest | undefined {
  const request = pendingAgentRequest
  pendingAgentRequest = undefined
  return request
}

/** 简单确定性哈希：同一天、同一组模块、同一题量得到同一份题单 */
function stableScore(seed: number, text: string): number {
  let hash = seed % 1000003
  for (let i = 0; i < text.length; i++) {
    hash = (hash * 31 + text.charCodeAt(i)) % 1000003
  }
  return hash
}

function todaySeed(): number {
  const now = new Date()
  return now.getFullYear() * 10000 + (now.getMonth() + 1) * 100 + now.getDate()
}

function difficultyLabel(difficulty: number): string {
  if (difficulty === 1) {
    return '基础（难度 1）'
  }
  if (difficulty === 2) {
    return '进阶（难度 2）'
  }
  if (difficulty === 3) {
    return '挑战（难度 3）'
  }
  return '自适应（按当前掌握度匹配）'
}

function moduleTitle(modules: LearningModule[]): string {
  if (modules.length === 0) {
    return '自由练习'
  }
  if (modules.length <= 2) {
    const names: string[] = []
    for (let i = 0; i < modules.length; i++) {
      names.push(modules[i].name)
    }
    return '自由练习 · ' + names.join(' + ')
  }
  return '自由练习 · ' + modules[0].name + ' 等 ' + modules.length + ' 个模块'
}

/**
 * 生成自由练习题单。
 * 抽题规则：
 *   1. 只从用户选中的模块取题，不替用户换目标；
 *   2. 难度优先精确匹配；该难度题不足 3 道时放宽到相邻难度；
 *   3. 模块轮转，保证每个模块都有机会出现；
 *   4. 同轮不重复；未做过的题优先，做过的按曝光次数排序。
 */
export async function buildFreePracticePlan(
  context: common.UIAbilityContext,
  request: FreePracticeRequest
): Promise<PracticePlan> {
  const exposures = await loadExposures(context)
  const seed = todaySeed()
  const modules: LearningModule[] = []
  for (let i = 0; i < request.moduleIds.length; i++) {
    const module = getModuleById(request.moduleIds[i])
    if (module !== undefined) {
      modules.push(module)
    }
  }

  // 每个模块一个候选池
  const pools: Exercise[][] = []
  const moduleNames: string[] = []
  const focusIds: string[] = []
  const focusIndex: Record<string, boolean> = {}

  for (let m = 0; m < modules.length; m++) {
    const module = modules[m]
    const all: Exercise[] = getModuleExercises(module)
    let pool: Exercise[] = []
    if (request.difficulty > 0) {
      for (let i = 0; i < all.length; i++) {
        if (all[i].difficulty === request.difficulty) {
          pool.push(all[i])
        }
      }
      if (pool.length < 3) {
        pool = []
        for (let i = 0; i < all.length; i++) {
          const gap = all[i].difficulty - request.difficulty
          if (gap >= -1 && gap <= 1) {
            pool.push(all[i])
          }
        }
      }
    } else {
      pool = all
    }
    if (pool.length === 0) {
      continue
    }

    // 未做过的优先；同类里按稳定哈希打散，保证可复现
    pool.sort((a: Exercise, b: Exercise): number => {
      const exposureA = exposures[a.id]
      const exposureB = exposures[b.id]
      const seenA = exposureA === undefined ? 0 : exposureA.timesSeen
      const seenB = exposureB === undefined ? 0 : exposureB.timesSeen
      if (seenA !== seenB) {
        return seenA - seenB
      }
      return stableScore(seed, a.id) - stableScore(seed, b.id)
    })

    pools.push(pool)
    moduleNames.push(module.name)

    if (module.external === true) {
      // 导入题可以挂在任意语法知识点上，按题目实际归属收集焦点
      for (let i = 0; i < pool.length; i++) {
        const id = pool[i].knowledgePointId
        if (focusIndex[id] !== true) {
          focusIndex[id] = true
          focusIds.push(id)
        }
      }
    } else if (module.domain === 'vocabulary') {
      if (focusIndex[VOCAB_ACADEMIC_CORE] !== true) {
        focusIndex[VOCAB_ACADEMIC_CORE] = true
        focusIds.push(VOCAB_ACADEMIC_CORE)
      }
    } else {
      for (let i = 0; i < module.knowledgePointIds.length; i++) {
        const id = module.knowledgePointIds[i]
        if (focusIndex[id] !== true) {
          focusIndex[id] = true
          focusIds.push(id)
        }
      }
    }
  }

  const items: ScheduledExercise[] = []
  const used: Record<string, boolean> = {}
  const cursors: number[] = []
  for (let i = 0; i < pools.length; i++) {
    cursors.push(0)
  }

  // 模块轮转取题
  let guard = 0
  while (items.length < request.itemCount && guard < request.itemCount * 40) {
    let pickedThisRound = false
    for (let m = 0; m < pools.length && items.length < request.itemCount; m++) {
      const pool = pools[m]
      let cursor = cursors[m]
      while (cursor < pool.length && used[pool[cursor].id] === true) {
        cursor++
      }
      if (cursor >= pool.length) {
        cursors[m] = cursor
        continue
      }
      const exercise = pool[cursor]
      cursors[m] = cursor + 1
      if (used[exercise.id] === true) {
        continue
      }
      used[exercise.id] = true
      items.push({
        exercise: exercise,
        role: 'target',
        reason: '自由练习 · ' + moduleNames[m] + ' · 你主动选择的模块'
      })
      pickedThisRound = true
    }
    guard++
    if (!pickedThisRound) {
      break
    }
  }

  const nameText: string = moduleNames.length <= 2
    ? moduleNames.join(' + ')
    : moduleNames[0] + ' 等 ' + moduleNames.length + ' 个模块'
  const rationale: string[] = []
  rationale.push('你选择了 ' + modules.length + ' 个模块：' + nameText + '。')
  rationale.push('题量 ' + request.itemCount + ' 题；难度：' + difficultyLabel(request.difficulty) + '。')
  rationale.push('抽题规则：模块轮转 + 未做过的题优先 + 同轮不重复；不替用户做前置替换。')
  rationale.push('答完仍会写回 BKT 掌握度、曝光记录与错题本，和智能处方共用同一套学习闭环。')
  if (items.length < request.itemCount) {
    rationale.push('所选模块题量不足，本轮实际排 ' + items.length + ' 题；可以多选一个模块再练。')
  }

  let seconds = 0
  for (let i = 0; i < items.length; i++) {
    seconds += items[i].exercise.estimatedSeconds
  }

  const headline: string = items.length === 0
    ? '这些模块暂时没有匹配的题目'
    : moduleTitle(modules) + ' · ' + items.length + ' 题'

  return {
    sessionId: 'free-' + Date.now(),
    createdAt: Date.now(),
    headline: headline,
    items: items,
    focusKnowledgePointIds: focusIds,
    rationale: rationale,
    estimatedMinutes: Math.max(1, Math.round(seconds / 60)),
    isMaintenance: false
  }
}
