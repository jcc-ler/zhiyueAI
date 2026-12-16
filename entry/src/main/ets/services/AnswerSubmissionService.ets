/**
 * 知跃 AI - 答题提交服务（P0-01：阶段检查点 + 幂等边界）
 *
 * 设计目标（对应第二版任务书 P0-01）：
 *   1. 每个派生阶段成功后**立即持久化阶段检查点**，进程被强杀后从检查点继续；
 *   2. 队列按 FIFO 严格保序：前一条没派生完，后一条不会先应用（避免乱序重放）；
 *   3. 幂等边界三层：
 *        · 已完成账本 answer_applied_ids（整条事件不再处理）
 *        · 阶段检查点 answer_event_progress（从哪一步继续）
 *        · 每个派生记录自己的 lastEventId / 时间戳保护（同一条事件不重复计分）
 *   4. 检查点写入失败时**停止后续阶段**并返回失败：宁可下次重放，也不在无记录的情况下继续。
 *   5. 错题本删除有 tombstone 保护：旧的"答对"事件不会删掉新的"答错"记录。
 *
 * 提交链：
 *   点击 → 构造 AnswerEvent → 原始事件 + 队列落盘 → 阶段派生（BKT→曝光→错题→统计）
 *   → 每步写检查点 → 完成后记账并出队。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import {
  AnswerEvent,
  AnswerProgress,
  AnswerSubmitResult,
  AnswerSubmitStatus,
  PendingAnswer,
  StorageFailure,
  StorageFailureCode,
  AnswerDeriveStage,
  ANSWER_EVENT_SCHEMA_VERSION,
  MAX_ANSWER_SUBMIT_ATTEMPTS,
  MAX_PENDING_ANSWERS,
  MAX_RAW_ANSWER_EVENTS
} from '../models/LearningModels'
import { updateAndSaveBKT, updateVocabularyWord } from '../algorithms/BKTService'
import {
  clearWrongAnswer,
  recordExposure,
  recordWrongAnswer,
  savePracticeAnswerEvent
} from './PracticeService'
import { runDataExclusive } from './DataWriteLock'

export const STORE_NAME: string = 'learning_prefs'
// 原始作答事实（只追加，不修改；用于审计与重放）
export const RAW_KEY: string = 'answer_event_log'
// 待提交队列（FIFO，冷启动恢复入口）
export const PENDING_KEY: string = 'answer_pending_queue'
// 已完成事件账本（可查询、可清理的去重账本）
export const APPLIED_KEY: string = 'answer_applied_ids'
// 阶段检查点：eventId → 已完成到哪一步
export const PROGRESS_KEY: string = 'answer_event_progress'
// 连续失败超过上限的事件转存到这里，避免无限重试，同时保留证据
export const QUARANTINE_KEY: string = 'answer_failed_events'

// 构造 AnswerEvent 的入参
export interface AnswerEventInput {
  sessionId: string
  eventType: string
  exerciseId: string
  knowledgePointId: string
  selectedIndex: number
  isCorrect: boolean
  durationMs: number
  expectedSeconds: number
  difficulty: number
  role: string
  isReview: boolean
  vocabWord: string
  errorCause: string
  timestamp: number
  sessionDate: string
  // 作答前掌握度（可为空；用于导出真实实验数据时计算校准）
  predictedP?: number
}

// 用时间戳 + 会话 + 题目生成唯一事件 ID。
// 不用随机数是为了可复现：同一会话同一题同一毫秒只可能是同一次点击。
export function makeAnswerEventId(sessionId: string, exerciseId: string, timestamp: number): string {
  return 'ans_' + sessionId + '_' + exerciseId + '_' + timestamp
}

export function buildAnswerEvent(input: AnswerEventInput): AnswerEvent {
  return {
    eventId: makeAnswerEventId(input.sessionId, input.exerciseId, input.timestamp),
    sessionId: input.sessionId,
    eventType: input.eventType === 'grammar' ? 'grammar' : 'exercise',
    exerciseId: input.exerciseId,
    knowledgePointId: input.knowledgePointId,
    selectedIndex: input.selectedIndex,
    isCorrect: input.isCorrect,
    durationMs: input.durationMs,
    expectedSeconds: input.expectedSeconds,
    difficulty: input.difficulty,
    role: input.role,
    isReview: input.isReview,
    vocabWord: input.vocabWord,
    errorCause: input.errorCause,
    timestamp: input.timestamp,
    sessionDate: input.sessionDate,
    schemaVersion: ANSWER_EVENT_SCHEMA_VERSION,
    predictedP: input.predictedP
  }
}

// ---------------------------------------------------------------------------
// 存储读写
// ---------------------------------------------------------------------------

function toRecord(value: Object | undefined): Record<string, AnswerProgress> {
  if (value === undefined || value === null) {
    return {} as Record<string, AnswerProgress>
  }
  return value as Record<string, AnswerProgress>
}

async function loadPending(context: common.UIAbilityContext): Promise<PendingAnswer[]> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(PENDING_KEY, '[]')
  try {
    const list = JSON.parse(raw as string) as PendingAnswer[]
    return Array.isArray(list) ? list : []
  } catch (err) {
    const error = err as BusinessError
    console.error('待提交队列解析失败：' + error.message)
    await store.put(QUARANTINE_KEY + '_raw', raw as string)
    await store.flush()
    return []
  }
}

async function savePending(context: common.UIAbilityContext, queue: PendingAnswer[]): Promise<void> {
  const trimmed: PendingAnswer[] = queue.length > MAX_PENDING_ANSWERS
    ? queue.slice(queue.length - MAX_PENDING_ANSWERS)
    : queue
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(PENDING_KEY, JSON.stringify(trimmed))
  await store.flush()
}

async function loadAppliedIds(context: common.UIAbilityContext): Promise<string[]> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(APPLIED_KEY, '[]')
  try {
    return JSON.parse(raw as string) as string[]
  } catch (err) {
    return []
  }
}

async function saveAppliedIds(context: common.UIAbilityContext, ids: string[]): Promise<void> {
  const trimmed: string[] = ids.length > MAX_RAW_ANSWER_EVENTS
    ? ids.slice(ids.length - MAX_RAW_ANSWER_EVENTS)
    : ids
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(APPLIED_KEY, JSON.stringify(trimmed))
  await store.flush()
}

async function loadProgress(context: common.UIAbilityContext): Promise<Record<string, AnswerProgress>> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(PROGRESS_KEY, '{}')
  try {
    return toRecord(JSON.parse(raw as string) as Object)
  } catch (err) {
    return {} as Record<string, AnswerProgress>
  }
}

/**
 * 写阶段检查点。
 * 这是"强杀后不丢进度、不重复计分"的关键：写失败时上层必须停止继续派生。
 */
async function saveProgress(
  context: common.UIAbilityContext,
  progress: Record<string, AnswerProgress>,
  eventId: string,
  stage: AnswerDeriveStage
): Promise<void> {
  progress[eventId] = { stage: stage, updatedAt: Date.now() }
  const ids = Object.keys(progress)
  // 防止检查点无限增长：只保留最近 500 条写入存储（ArkTS 不支持 delete，
  // 所以裁剪发生在序列化这一层；内存里的旧条目会因账本去重而无害）。
  let payload: Record<string, AnswerProgress> = progress
  if (ids.length > 500) {
    ids.sort((a: string, b: string) =>
      (progress[a].updatedAt || 0) - (progress[b].updatedAt || 0))
    const trimmed: Record<string, AnswerProgress> = {}
    const drop = ids.length - 500
    for (let i = drop; i < ids.length; i++) {
      trimmed[ids[i]] = progress[ids[i]]
    }
    payload = trimmed
  }
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(PROGRESS_KEY, JSON.stringify(payload))
  await store.flush()
}

/**
 * 完成一条事件后清理检查点。
 * ArkTS 不支持 delete：直接置为 done，账本会阻止它被再次处理；
 * 存储层有 500 条上限，不会无限增长。
 */
async function clearProgress(
  context: common.UIAbilityContext,
  progress: Record<string, AnswerProgress>,
  eventId: string
): Promise<void> {
  if (progress[eventId] === undefined || progress[eventId].stage === 'done') {
    return
  }
  progress[eventId] = { stage: 'done', updatedAt: Date.now() }
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(PROGRESS_KEY, JSON.stringify(progress))
  await store.flush()
}

/**
 * 追加原始事件。已经存在同 ID 事件时直接返回（幂等），
 * 因此"失败重试"不会在日志里堆出重复事实。
 */
async function appendRawEvent(
  event: AnswerEvent,
  store: preferences.Preferences
): Promise<void> {
  const raw = await store.get(RAW_KEY, '[]')
  let events: AnswerEvent[] = []
  try {
    events = JSON.parse(raw as string) as AnswerEvent[]
  } catch (err) {
    await store.put(QUARANTINE_KEY + '_raw_log', raw as string)
    events = []
  }
  for (let i = 0; i < events.length; i++) {
    if (events[i].eventId === event.eventId) {
      return
    }
  }
  events.push(event)
  const trimmed: AnswerEvent[] = events.length > MAX_RAW_ANSWER_EVENTS
    ? events.slice(events.length - MAX_RAW_ANSWER_EVENTS)
    : events
  await store.put(RAW_KEY, JSON.stringify(trimmed))
}

// 读取原始作答日志（审计/测试用）
export async function loadRawAnswerEvents(
  context: common.UIAbilityContext
): Promise<AnswerEvent[]> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(RAW_KEY, '[]')
  try {
    return JSON.parse(raw as string) as AnswerEvent[]
  } catch (err) {
    return []
  }
}

// 待恢复的作答条数（页面可据此提示"有 N 条作答待恢复"）
export async function pendingAnswerCount(context: common.UIAbilityContext): Promise<number> {
  const queue = await loadPending(context)
  return queue.length
}

// 阶段检查点快照（数据体检/诊断用）
export async function loadAnswerProgress(
  context: common.UIAbilityContext
): Promise<Record<string, AnswerProgress>> {
  return loadProgress(context)
}

// ---------------------------------------------------------------------------
// 错误分类
// ---------------------------------------------------------------------------

export function classifyFailure(err: Object): StorageFailure {
  const error = err as BusinessError
  const message: string = error.message === undefined ? '' + err : error.message
  let code: StorageFailureCode = 'storage'
  if (message.indexOf('解析') >= 0 || message.indexOf('JSON') >= 0 || message.indexOf('parse') >= 0) {
    code = 'parse'
  } else if (message.indexOf('版本') >= 0 || message.indexOf('version') >= 0) {
    code = 'version'
  }
  return {
    code: code,
    message: message,
    retryable: code !== 'version'
  }
}

// 给界面用的一句话说明：区分"可以重试"和"需要升级"
export function describeFailure(failure: StorageFailure): string {
  if (failure.code === 'parse') {
    return '本地数据解析失败，本次作答已进入待恢复队列'
  }
  if (failure.code === 'version') {
    return '数据版本不兼容，请升级应用后再试'
  }
  return '本次作答未保存成功，可点击重试'
}

// ---------------------------------------------------------------------------
// 提交主链
// ---------------------------------------------------------------------------

interface SubmitOutcome {
  status: AnswerSubmitStatus
  failure?: StorageFailure
}

const STAGE_ORDER: string[] = ['raw', 'bkt', 'exposure', 'wrong', 'stats', 'done']

function nextStage(stage: string): AnswerDeriveStage {
  const index = STAGE_ORDER.indexOf(stage)
  if (index < 0 || index >= STAGE_ORDER.length - 1) {
    return 'done'
  }
  return STAGE_ORDER[index + 1] as AnswerDeriveStage
}

async function persistStart(
  context: common.UIAbilityContext,
  event: AnswerEvent,
  queue: PendingAnswer[]
): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  await appendRawEvent(event, store)
  await store.put(PENDING_KEY, JSON.stringify(queue))
  await store.flush()
}

/**
 * 按检查点执行派生阶段。
 * 每个阶段成功后立即写检查点；检查点写失败 → 返回失败并停止后续阶段。
 */
async function runStages(
  context: common.UIAbilityContext,
  event: AnswerEvent,
  progress: Record<string, AnswerProgress>,
  startStage: string
): Promise<StorageFailure | undefined> {
  let stage: string = startStage

  // 1) BKT / 词级 BKT
  if (stage === 'raw' || stage === 'bkt') {
    try {
      if (event.vocabWord !== '') {
        await updateVocabularyWord(
          context, event.vocabWord, event.isCorrect, undefined, event.eventId,
          event.timestamp
        )
      } else {
        await updateAndSaveBKT(
          context,
          event.knowledgePointId,
          event.isCorrect,
          {
            isCorrect: event.isCorrect,
            durationMs: event.durationMs,
            expectedSeconds: event.expectedSeconds,
            difficulty: event.difficulty,
            skipped: false
          },
          event.isReview,
          event.eventId,
          event.timestamp
        )
      }
      stage = 'bkt'
      await saveProgress(context, progress, event.eventId, 'bkt')
    } catch (err) {
      return classifyFailure(err)
    }
  }

  // 2) 题目曝光
  if (stage === 'bkt' || stage === 'exposure') {
    try {
      await recordExposure(
        context, event.exerciseId, event.knowledgePointId, event.isCorrect,
        event.eventId, event.timestamp
      )
      stage = 'exposure'
      await saveProgress(context, progress, event.eventId, 'exposure')
    } catch (err) {
      return classifyFailure(err)
    }
  }

  // 3) 错题本（写入/移除都有事件顺序保护）
  if (stage === 'exposure' || stage === 'wrong') {
    try {
      if (event.isCorrect) {
        await clearWrongAnswer(context, event.exerciseId, event.eventId, event.timestamp)
      } else {
        await recordWrongAnswer(
          context, event.exerciseId, event.knowledgePointId,
          event.selectedIndex, event.eventId, event.timestamp
        )
      }
      stage = 'wrong'
      await saveProgress(context, progress, event.eventId, 'wrong')
    } catch (err) {
      return classifyFailure(err)
    }
  }

  // 4) 统一统计事件
  if (stage === 'wrong' || stage === 'stats') {
    try {
      await savePracticeAnswerEvent(
        context, event.exerciseId, event.knowledgePointId,
        event.isCorrect, event.eventType, event.eventId
      )
      stage = 'stats'
      await saveProgress(context, progress, event.eventId, 'stats')
    } catch (err) {
      return classifyFailure(err)
    }
  }

  return undefined
}

/** 把一条事件走到完成：记账 → 出队 → 删除检查点 */
async function finishEvent(
  context: common.UIAbilityContext,
  event: AnswerEvent,
  queue: PendingAnswer[],
  progress: Record<string, AnswerProgress>,
  applied: string[]
): Promise<void> {
  applied.push(event.eventId)
  await saveAppliedIds(context, applied)
  const rest: PendingAnswer[] = []
  for (let i = 0; i < queue.length; i++) {
    if (queue[i].event.eventId !== event.eventId) {
      rest.push(queue[i])
    }
  }
  await savePending(context, rest)
  await clearProgress(context, progress, event.eventId)
  queue.splice(0, queue.length)
  for (let i = 0; i < rest.length; i++) {
    queue.push(rest[i])
  }
}

/**
 * 应用单条事件（调用方必须已持有写锁）。
 */
async function applyOne(
  context: common.UIAbilityContext,
  event: AnswerEvent,
  queue: PendingAnswer[],
  progress: Record<string, AnswerProgress>,
  applied: string[]
): Promise<SubmitOutcome> {
  const saved = progress[event.eventId]
  const startStage: string = saved === undefined ? 'raw' : saved.stage

  // 原始事件 + 队列只需在第一次进入时落盘
  if (startStage === 'raw') {
    try {
      await persistStart(context, event, queue)
      await saveProgress(context, progress, event.eventId, 'raw')
    } catch (err) {
      return { status: 'failed', failure: classifyFailure(err) }
    }
  }

  const failure = await runStages(context, event, progress, startStage)
  if (failure !== undefined) {
    return { status: 'failed', failure: failure }
  }

  try {
    await finishEvent(context, event, queue, progress, applied)
  } catch (err) {
    // 记账失败：派生已完成，下次重放会被记录级 lastEventId 拦住，不会重复计分
    return { status: 'failed', failure: classifyFailure(err) }
  }
  return { status: 'applied' }
}

/**
 * 按 FIFO 处理队列，遇到失败立即停止（保持事件顺序）。
 * 返回本次成功处理的条数。
 */
async function drainQueue(
  context: common.UIAbilityContext,
  queue: PendingAnswer[],
  progress: Record<string, AnswerProgress>,
  applied: string[]
): Promise<number> {
  let done = 0
  let guard = 0
  while (queue.length > 0 && guard < 100) {
    guard++
    const head = queue[0]
    const outcome = await applyOne(context, head.event, queue, progress, applied)
    if (outcome.status !== 'applied') {
      head.attempts = head.attempts + 1
      head.lastError = outcome.failure === undefined ? '未知错误' : outcome.failure.message
      if (head.attempts >= MAX_ANSWER_SUBMIT_ATTEMPTS) {
        await quarantine(context, queue)
        continue
      }
      try {
        await savePending(context, queue)
      } catch (err) {
        // 队列都写不进去时只能停在这里，数据仍在原始日志中
      }
      break
    }
    done++
  }
  return done
}

async function quarantine(
  context: common.UIAbilityContext,
  queue: PendingAnswer[]
): Promise<void> {
  if (queue.length === 0) {
    return
  }
  const entry = queue.shift()
  if (entry === undefined) {
    return
  }
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(QUARANTINE_KEY, '[]')
  let list: PendingAnswer[] = []
  try {
    list = JSON.parse(raw as string) as PendingAnswer[]
  } catch (err) {
    list = []
  }
  list.push(entry)
  await store.put(QUARANTINE_KEY, JSON.stringify(list))
  await store.flush()
  await savePending(context, queue)
}

async function doSubmit(
  context: common.UIAbilityContext,
  event: AnswerEvent
): Promise<SubmitOutcome> {
  const applied = await loadAppliedIds(context)
  for (let i = 0; i < applied.length; i++) {
    if (applied[i] === event.eventId) {
      return { status: 'duplicate' }
    }
  }

  const queue = await loadPending(context)
  const progress = await loadProgress(context)

  let index = -1
  for (let i = 0; i < queue.length; i++) {
    if (queue[i].event.eventId === event.eventId) {
      index = i
    }
  }

  // 队列里有积压时，先尝试按顺序排空；排不空才把当前事件入队等待。
  // 这样既保证顺序，又不会让队列无限增长（离线积压也能逐步消化）。
  if (index < 0 && queue.length > 0) {
    await drainQueue(context, queue, progress, applied)
    if (queue.length > 0) {
      queue.push({
        event: event,
        stage: 'raw',
        attempts: 0,
        lastError: '',
        queuedAt: Date.now()
      })
      try {
        await persistStart(context, event, queue)
        await saveProgress(context, progress, event.eventId, 'raw')
      } catch (err) {
        return { status: 'failed', failure: classifyFailure(err) }
      }
      return { status: 'queued' }
    }
  }

  if (index < 0) {
    queue.push({
      event: event,
      stage: 'raw',
      attempts: 0,
      lastError: '',
      queuedAt: Date.now()
    })
    index = queue.length - 1
  }

  const outcome = await applyOne(context, event, queue, progress, applied)
  if (outcome.status === 'applied') {
    // 成功后再把队列里积压的事件按顺序处理掉
    await drainQueue(context, queue, progress, applied)
  } else {
    const entry = queue[index]
    if (entry !== undefined) {
      entry.attempts = entry.attempts + 1
      entry.lastError = outcome.failure === undefined ? '未知错误' : outcome.failure.message
      try {
        await savePending(context, queue)
      } catch (err) {
        // 忽略：原始事件已落盘，重启后仍可恢复
      }
    }
  }
  return outcome
}

/**
 * 提交一次作答。
 * 返回 applied / duplicate / queued / failed 四态：
 *   queued 表示已安全落盘，但因保序等待前一条事件，稍后自动派生。
 */
export async function submitAnswer(
  context: common.UIAbilityContext,
  event: AnswerEvent
): Promise<AnswerSubmitResult> {
  let outcome: SubmitOutcome = {
    status: 'failed',
    failure: {
      code: 'business',
      message: '提交未执行',
      retryable: true
    }
  }
  await runDataExclusive(async () => {
    outcome = await doSubmit(context, event)
  })
  return {
    status: outcome.status,
    eventId: event.eventId,
    failure: outcome.failure
  }
}

/**
 * 冷启动 / 进入练习页时的续传：按 FIFO 重放队列，返回本次处理成功的条数。
 * 幂等：重复调用不会重复计分（记录级 lastEventId + 已完成账本）。
 */
export async function recoverPendingAnswers(
  context: common.UIAbilityContext
): Promise<number> {
  let recovered = 0
  await runDataExclusive(async () => {
    const queue = await loadPending(context)
    if (queue.length === 0) {
      return
    }
    const progress = await loadProgress(context)
    const applied = await loadAppliedIds(context)
    recovered = await drainQueue(context, queue, progress, applied)
  })
  return recovered
}

// 被隔离的失败事件（用于"数据体检"页面展示，不再自动重试）
export async function loadQuarantinedAnswers(
  context: common.UIAbilityContext
): Promise<PendingAnswer[]> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(QUARANTINE_KEY, '[]')
  try {
    return JSON.parse(raw as string) as PendingAnswer[]
  } catch (err) {
    return []
  }
}
