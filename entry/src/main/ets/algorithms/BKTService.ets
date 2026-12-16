/**
 * 知跃 AI - BKT 知识追踪服务
 *
 * 采用标准贝叶斯知识追踪（Bayesian Knowledge Tracing）四参数模型：
 *   P(L0) 初始掌握率、P(T) 学习率、P(G) 猜测率、P(S) 失误率
 *
 * 每次作答分两步更新：
 *   1) 观测更新：根据答对/答错，用贝叶斯公式求后验掌握概率；
 *   2) 学习更新：考虑"做题本身会带来学习"，叠加 P(T) 的增长。
 *
 * 与上一版的区别：参数不再全局统一，而是按知识点从知识目录读取，
 * 让"现在完成时"这类高阶知识点的失误率更高、学习率更低，更贴近真实学情。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { AnswerEvidence, BKTParameters } from '../models/LearningModels'
import { getKnowledgePointById, VOCAB_ACADEMIC_CORE } from '../models/KnowledgeCatalog'
import { ALL_VOCABULARY_WORDS } from '../models/VocabularyData'
import {
  RESPONSE_TIME_BETA,
  applyLogOddsShift,
  computeLogOddsShift
} from './EvidenceModel'

// 知识点掌握状态
export interface BKTState {
  knowledgePointId: string
  masteryProbability: number
  attempts: number
  correctCount: number
  updatedAt: number
  // 个性化遗忘半衰期（天）：复习答对变长、答错变短；旧数据缺失时按 7 天处理
  halfLifeDays: number
  // 最后一次计入本次状态更新的作答事件 ID（P0-01 幂等键）：
  // 同一事件重放时直接返回当前状态，不再增加 attempts / correctCount
  lastEventId?: string
  // 最后一次计入的事件时间戳：旧事件晚到时不回退新状态（乱序保护）
  lastEventAt?: number
}

// 默认模型参数（找不到知识点配置时兜底）
export const DEFAULT_BKT_PARAMETERS: BKTParameters = {
  initialMastery: 0.2,
  learnProbability: 0.1,
  guessProbability: 0.2,
  slipProbability: 0.1
}

const STORE_NAME: string = 'learning_prefs'
const BKT_KEY: string = 'bkt_knowledge_states'

// 掌握度的上下限：不让概率贴到 0 或 1。
// 现实中学情永远存在不确定性，100% 掌握既不符合教育常识，
// 也会让界面显示"已完全掌握"而误导学生。
export const MIN_MASTERY: number = 0.01
export const MAX_MASTERY: number = 0.99

// 遗忘半衰期默认值：7 天不练，掌握度与初始值之间的差距衰减一半
export const DECAY_HALF_LIFE_DAYS: number = 7
// 个性化半衰期的上下界：太短会让复习过于频繁，太长会让复习形同虚设
export const MIN_HALF_LIFE_DAYS: number = 3
export const MAX_HALF_LIFE_DAYS: number = 21

// 读取状态的半衰期，兼容升级前没有该字段的旧数据
export function stateHalfLifeDays(state: BKTState): number {
  if (state.halfLifeDays === undefined || state.halfLifeDays <= 0) {
    return DECAY_HALF_LIFE_DAYS
  }
  return Math.max(MIN_HALF_LIFE_DAYS, Math.min(MAX_HALF_LIFE_DAYS, state.halfLifeDays))
}

// 限制概率范围到 [MIN_MASTERY, MAX_MASTERY]
function clampProbability(value: number): number {
  return Math.max(MIN_MASTERY, Math.min(MAX_MASTERY, value))
}

// 读取某个知识点标定的 BKT 参数
export function getBKTParameters(knowledgePointId: string): BKTParameters {
  const point = getKnowledgePointById(knowledgePointId)
  return point === undefined ? DEFAULT_BKT_PARAMETERS : point.parameters
}

// 创建初始知识状态
export function createInitialBKTState(knowledgePointId: string): BKTState {
  const parameters: BKTParameters = getBKTParameters(knowledgePointId)
  return {
    knowledgePointId: knowledgePointId,
    masteryProbability: parameters.initialMastery,
    attempts: 0,
    correctCount: 0,
    updatedAt: 0,
    halfLifeDays: DECAY_HALF_LIFE_DAYS
  }
}

/**
 * 贝叶斯观测更新：只做"看到这次对错之后"的后验，不包含学习率。
 * 单拆出来是为了让证据融合（EF-BKT）与标准 BKT 共用同一段数学，
 * 避免两个版本各写一遍公式、日后改一个忘一个。
 */
export function bayesianPosterior(
  previousMastery: number,
  isCorrect: boolean,
  parameters: BKTParameters = DEFAULT_BKT_PARAMETERS
): number {
  const prior = clampProbability(previousMastery)

  const guess = parameters.guessProbability
  const slip = parameters.slipProbability

  if (isCorrect) {
    const numerator = prior * (1 - slip)
    const denominator = numerator + (1 - prior) * guess
    return denominator === 0 ? prior : numerator / denominator
  }

  const numerator = prior * slip
  const denominator = numerator + (1 - prior) * (1 - guess)
  return denominator === 0 ? prior : numerator / denominator
}

/**
 * 根据一次答题更新掌握概率。
 * 纯函数，便于单元自检与离线仿真。
 */
export function updateBKT(
  previousMastery: number,
  isCorrect: boolean,
  parameters: BKTParameters = DEFAULT_BKT_PARAMETERS
): number {
  const prior = clampProbability(previousMastery)
  const posterior = bayesianPosterior(prior, isCorrect, parameters)

  // 学习更新：做题过程本身带来的掌握度增长
  const nextMastery = posterior + (1 - posterior) * parameters.learnProbability

  return clampProbability(nextMastery)
}

/**
 * 证据融合版 BKT（Evidence-Fused BKT，EF-BKT）。
 *
 * 与 updateBKT 的唯一区别：贝叶斯后验先经过一次"对数几率修正"，
 * 修正量由作答时长与题目难度决定（见 EvidenceModel）。
 *
 * 当 beta = 0 或证据为中性（用时=预期、难度=2）时，与标准 BKT 完全等价。
 */
export function updateBKTWithEvidence(
  previousMastery: number,
  isCorrect: boolean,
  parameters: BKTParameters,
  evidence: AnswerEvidence,
  beta: number = RESPONSE_TIME_BETA
): number {
  const prior = clampProbability(previousMastery)
  if (evidence.skipped) {
    return prior
  }

  const posterior = bayesianPosterior(prior, isCorrect, parameters)
  const shift = computeLogOddsShift(evidence, beta)
  const fused = applyLogOddsShift(posterior, shift)
  const nextMastery = fused + (1 - fused) * parameters.learnProbability

  return clampProbability(nextMastery)
}

/**
 * 预测"再答一题"后的掌握度，用于推荐时估算收益。
 */
export function predictMastery(
  state: BKTState,
  isCorrect: boolean,
  knowledgePointId: string
): number {
  return updateBKT(
    state.masteryProbability,
    isCorrect,
    getBKTParameters(knowledgePointId)
  )
}

// 遗忘半衰期：默认 7 天；实际读取时用每个知识点自己的 halfLifeDays
export function decayMastery(
  knowledgePointId: string,
  mastery: number,
  lastUpdateAt: number,
  now: number,
  halfLifeDays: number = DECAY_HALF_LIFE_DAYS
): number {
  if (lastUpdateAt <= 0 || now <= lastUpdateAt) {
    return clampProbability(mastery)
  }
  const halfLife = Math.max(MIN_HALF_LIFE_DAYS, Math.min(MAX_HALF_LIFE_DAYS, halfLifeDays))
  const elapsedDays = (now - lastUpdateAt) / 86400000
  const retention = Math.pow(0.5, elapsedDays / halfLife)
  const initial = getBKTParameters(knowledgePointId).initialMastery
  const decayed = initial + (mastery - initial) * retention
  return clampProbability(decayed)
}

// 返回应用衰减后的状态副本（不修改入参）
export function withDecay(state: BKTState, now: number): BKTState {
  const halfLife = stateHalfLifeDays(state)
  const decayed = decayMastery(
    state.knowledgePointId,
    state.masteryProbability,
    state.updatedAt,
    now,
    halfLife
  )
  return {
    knowledgePointId: state.knowledgePointId,
    masteryProbability: decayed,
    attempts: state.attempts,
    correctCount: state.correctCount,
    updatedAt: state.updatedAt,
    halfLifeDays: halfLife,
    lastEventId: state.lastEventId,
    lastEventAt: state.lastEventAt
  }
}

// 读取全部知识点状态（一次读盘，避免逐条 get）
export async function getAllBKTStates(
  context: common.Context
): Promise<Record<string, BKTState>> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(BKT_KEY, '{}')
  try {
    return JSON.parse(raw as string) as Record<string, BKTState>
  } catch (err) {
    console.error('BKT 状态解析失败，已重置为初始状态')
    return {}
  }
}

// 保存知识点状态
export async function saveBKTState(
  context: common.UIAbilityContext,
  state: BKTState
): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const states = await getAllBKTStates(context)
  states[state.knowledgePointId] = state
  await store.put(BKT_KEY, JSON.stringify(states))
  await store.flush()
}

// 读取指定知识点状态（返回应用了时间衰减的视图）
export async function getBKTState(
  context: common.Context,
  knowledgePointId: string
): Promise<BKTState> {
  const states = await getAllBKTStates(context)
  const state = states[knowledgePointId]
  if (state !== undefined) {
    return withDecay(state, Date.now())
  }
  return createInitialBKTState(knowledgePointId)
}

// 批量读取多个知识点状态（同样返回衰减后的视图）
export async function getBKTStates(
  context: common.Context,
  knowledgePointIds: string[]
): Promise<BKTState[]> {
  const map = await getAllBKTStates(context)
  const now = Date.now()
  const result: BKTState[] = []
  for (let i = 0; i < knowledgePointIds.length; i++) {
    const id = knowledgePointIds[i]
    const state = map[id]
    result.push(state === undefined
      ? createInitialBKTState(id)
      : withDecay(state, now))
  }
  return result
}

/**
 * 更新并保存知识点状态。
 * 先读原始值 → 应用一次衰减 → 再做贝叶斯更新 → 写回，
 * 保证衰减只在作答这一刻结算一次。
 *
 * 传入 evidence 时走 EF-BKT（融合时长与难度）；不传则保持标准 BKT，
 * 这样单词自评等"没有作答时长"的场景不受影响。
 */
export async function updateAndSaveBKT(
  context: common.UIAbilityContext,
  knowledgePointId: string,
  isCorrect: boolean,
  evidence?: AnswerEvidence,
  isReview: boolean = false,
  eventId: string = '',
  eventTimestamp: number = 0
): Promise<BKTState> {
  const states = await getAllBKTStates(context)
  const stored = states[knowledgePointId]
  const state: BKTState = stored === undefined
    ? createInitialBKTState(knowledgePointId)
    : stored

  // 兼容旧数据：没有 halfLifeDays 的状态补上默认值
  state.halfLifeDays = stateHalfLifeDays(state)

  // 幂等 + 乱序保护：
  //   · 同一事件重放 → 直接返回，不重复计分；
  //   · 旧事件晚到（时间戳早于已计入的事件）→ 也不回退当前状态，
  //     否则"先恢复旧事件"会把新状态的掌握度覆盖掉。
  if (eventId !== '' && state.lastEventId === eventId) {
    return withDecay(state, Date.now())
  }
  if (eventTimestamp > 0 && state.lastEventAt !== undefined &&
    eventTimestamp < state.lastEventAt) {
    return withDecay(state, Date.now())
  }

  // 跳过不产生证据：直接返回当前（衰减后的）状态，不增加尝试次数
  if (evidence !== undefined && evidence.skipped) {
    return withDecay(state, Date.now())
  }

  const now = Date.now()
  const previousUpdatedAt = state.updatedAt
  const prior = decayMastery(
    knowledgePointId,
    state.masteryProbability,
    state.updatedAt,
    now,
    state.halfLifeDays
  )

  const parameters = getBKTParameters(knowledgePointId)
  state.masteryProbability = evidence === undefined
    ? updateBKT(prior, isCorrect, parameters)
    : updateBKTWithEvidence(prior, isCorrect, parameters, evidence)

  // 个性化遗忘：只有"到期复习"的结果才用来调整半衰期。
  // 用"观测结果 vs 预测保持率"的梯度更新，并轻微向 7 天收缩：
  //   retention = 0.5^(elapsed / h)
  //   h += lr × (outcome - retention) × ∂retention/∂h + reg × (7 - h)
  // 这样"隔了很久还答对"才会显著拉长半衰期，"刚复习完答对"几乎不改变它。
  if (isReview) {
    const elapsedDays = previousUpdatedAt > 0
      ? (now - previousUpdatedAt) / 86400000
      : DECAY_HALF_LIFE_DAYS
    const retention = Math.pow(0.5, elapsedDays / state.halfLifeDays)
    const gradient = retention * Math.LN2 * elapsedDays /
      (state.halfLifeDays * state.halfLifeDays)
    const outcome = isCorrect ? 1 : 0
    const nextHalfLife = state.halfLifeDays +
      20 * (outcome - retention) * gradient +
      0.05 * (DECAY_HALF_LIFE_DAYS - state.halfLifeDays)
    state.halfLifeDays = Math.max(
      MIN_HALF_LIFE_DAYS,
      Math.min(MAX_HALF_LIFE_DAYS, nextHalfLife)
    )
  }

  state.attempts += 1

  if (isCorrect) {
    state.correctCount += 1
  }

  state.updatedAt = now
  if (eventId !== '') {
    state.lastEventId = eventId
  }
  if (eventTimestamp > 0) {
    state.lastEventAt = eventTimestamp
  }

  await saveBKTState(context, state)

  return state
}

// ---------------------------------------------------------------------------
// 词汇分层：词级 BKT + 主题聚合
//
// 一个"高频学术词汇"知识点下挂 30 个单词。每次作答先更新该单词自己的 BKT，
// 再把所有已见单词的掌握度做平滑聚合，写回 VOCAB_ACADEMIC_CORE。
// 这样报告/图谱/EGS 仍然只看到一个知识点，但词表页可以显示"哪个词还没掌握"。
// ---------------------------------------------------------------------------

export interface VocabularyWordState {
  word: string
  masteryProbability: number
  attempts: number
  correctCount: number
  updatedAt: number
  // 最后一次计入词级 BKT 的作答事件 ID（幂等键）
  lastEventId?: string
  // 最后一次计入的事件时间戳（乱序保护）
  lastEventAt?: number
}

const VOCAB_WORD_KEY: string = 'vocab_word_states'

/**
 * 词级 → 主题聚合的纯函数：
 *   已见词掌握度之和 + 未词数 × 先验，再除以总词数。
 * 30 个词里只背会 1 个，主题掌握度只会动一点，不会从 12% 跳到 28%。
 * 单独抽出来是为了能离线单测，不依赖 Preferences。
 */
export function aggregateVocabularyMastery(
  seenMasteries: number[],
  prior: number,
  totalCount: number = 30
): number {
  if (totalCount <= 0) {
    return clampProbability(prior)
  }
  const seen = Math.min(seenMasteries.length, totalCount)
  const unseen = totalCount - seen
  let sum = 0
  for (let i = 0; i < seen; i++) {
    sum += seenMasteries[i]
  }
  return clampProbability((sum + prior * unseen) / totalCount)
}

async function getAllVocabularyWordStates(
  context: common.UIAbilityContext
): Promise<Record<string, VocabularyWordState>> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const raw = await store.get(VOCAB_WORD_KEY, '{}') as string
  try {
    return JSON.parse(raw) as Record<string, VocabularyWordState>
  } catch (err) {
    return {}
  }
}

async function saveVocabularyWordStates(
  context: common.UIAbilityContext,
  states: Record<string, VocabularyWordState>
): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(VOCAB_WORD_KEY, JSON.stringify(states))
  await store.flush()
}

export async function getVocabularyWordStates(
  context: common.UIAbilityContext
): Promise<Record<string, VocabularyWordState>> {
  return getAllVocabularyWordStates(context)
}

export async function getVocabularyWordState(
  context: common.UIAbilityContext,
  word: string
): Promise<VocabularyWordState> {
  const states = await getAllVocabularyWordStates(context)
  const existing = states[word]
  if (existing !== undefined) {
    return existing
  }
  return {
    word: word,
    masteryProbability: getBKTParameters(VOCAB_ACADEMIC_CORE).initialMastery,
    attempts: 0,
    correctCount: 0,
    updatedAt: 0
  }
}

/**
 * 更新一个单词的词级 BKT，并重新计算主题聚合。
 *
 * 聚合使用"已见词均值 + 先验"的平滑：
 *   (Σ 已见词掌握度 + prior × 2) / (已见词数 + 2)
 * 避免"背了一个词，主题掌握度就飙升"的假象。
 */
export async function updateVocabularyWord(
  context: common.UIAbilityContext,
  word: string,
  isCorrect: boolean,
  evidence?: AnswerEvidence,
  eventId: string = '',
  eventTimestamp: number = 0
): Promise<BKTState> {
  const states = await getAllVocabularyWordStates(context)
  const params: BKTParameters = getBKTParameters(VOCAB_ACADEMIC_CORE)
  const previous: VocabularyWordState = states[word] === undefined
    ? {
      word: word,
      masteryProbability: params.initialMastery,
      attempts: 0,
      correctCount: 0,
      updatedAt: 0
    }
    : states[word]

  // 幂等 + 乱序保护：同一事件不重复更新；旧事件晚到不覆盖新状态
  if (eventId !== '' && previous.lastEventId === eventId) {
    return getBKTState(context, VOCAB_ACADEMIC_CORE)
  }
  if (eventTimestamp > 0 && previous.lastEventAt !== undefined &&
    eventTimestamp < previous.lastEventAt) {
    return getBKTState(context, VOCAB_ACADEMIC_CORE)
  }

  let prior = previous.masteryProbability
  if (previous.updatedAt > 0) {
    prior = decayMastery(
      VOCAB_ACADEMIC_CORE, prior, previous.updatedAt, Date.now(),
      DECAY_HALF_LIFE_DAYS
    )
  }

  const nextMastery = evidence === undefined
    ? updateBKT(prior, isCorrect, params)
    : updateBKTWithEvidence(prior, isCorrect, params, evidence)

  states[word] = {
    word: word,
    masteryProbability: nextMastery,
    attempts: previous.attempts + 1,
    correctCount: previous.correctCount + (isCorrect ? 1 : 0),
    updatedAt: Date.now(),
    lastEventId: eventId === '' ? previous.lastEventId : eventId,
    lastEventAt: eventTimestamp > 0 ? eventTimestamp : previous.lastEventAt
  }
  await saveVocabularyWordStates(context, states)

  let attempts = 0
  let correct = 0
  const keys: string[] = Object.keys(states)
  for (let i = 0; i < keys.length; i++) {
    const item = states[keys[i]]
    attempts += item.attempts
    correct += item.correctCount
  }

  const topicState = await getBKTState(context, VOCAB_ACADEMIC_CORE)
  const aggregate = aggregateVocabularyMastery(
    keys.map((key: string) => states[key].masteryProbability),
    topicState.masteryProbability,
    ALL_VOCABULARY_WORDS.length
  )

  const topic: BKTState = {
    knowledgePointId: VOCAB_ACADEMIC_CORE,
    masteryProbability: clampProbability(aggregate),
    attempts: attempts,
    correctCount: correct,
    updatedAt: Date.now(),
    halfLifeDays: DECAY_HALF_LIFE_DAYS
  }
  await saveBKTState(context, topic)
  return topic
}

/**
 * 演示工具：把所有已学知识点的 updatedAt 回拨 N 天，用来造"到期复习"数据。
 * 只改时间戳，不改掌握度；下一次读取会按回拨后的时间正常衰减。
 * 仅用于答辩/录屏，不参与正常学习流程。
 */
export async function backdateAllBKTStates(
  context: common.UIAbilityContext,
  days: number
): Promise<number> {
  const states = await getAllBKTStates(context)
  const shift = Math.max(0, days) * 86400000
  const keys: string[] = Object.keys(states)
  let changed = 0
  for (let i = 0; i < keys.length; i++) {
    const state = states[keys[i]]
    if (state.attempts > 0) {
      state.updatedAt = Math.max(1, state.updatedAt - shift)
      changed++
    }
  }
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(BKT_KEY, JSON.stringify(states))
  await store.flush()
  return changed
}
