/**
 * 知跃 AI - 自适应练习调度器（Adaptive Exercise Scheduler）
 *
 * 这是把"推荐知识点"升级为"安排具体练习题"的核心模块，共四步：
 *
 *   ① 诊断（Diagnose）
 *      对每个知识点计算 优先级 = 缺口 × 置信系数 × 就绪系数
 *      · 缺口     = 目标掌握度 - 当前掌握度（BKT 输出）
 *      · 置信系数 = 1 - 1/(练习次数+1)，练习越多越可信
 *      · 就绪系数 = 前置知识点掌握度 / 达标基线，前置没学好会主动降权
 *
 *   ② 处方（Prescribe）
 *      对优先级最高的 1~3 个知识点分配题量；若其前置未达标，
 *      本轮改为"先补前置"，而不是硬推高阶题（避免无效挫败）。
 *
 *   ③ 选题（Select）
 *      在目标知识点内按"最近发展区"匹配难度：
 *      掌握度 < 0.40 → 难度 1；< 0.65 → 难度 2；否则难度 3。
 *      同难度内优先选：没做过的 > 间隔最久的 > 上次做错的。
 *
 *   ④ 解释（Explain）
 *      输出 headline / rationale，让推荐结果可被用户与评委检验。
 *
 * 全部为纯函数 + 确定性哈希，同样的输入必得同样的题单，方便复现与答辩演示。
 */

import {
  BKTState,
  getBKTParameters,
  stateHalfLifeDays,
  updateBKT
} from './BKTService'
import {
  KnowledgePoint,
  KnowledgeDomain,
  KNOWLEDGE_POINTS,
  getKnowledgePointById,
  getKnowledgePointName
} from '../models/KnowledgeCatalog'
import { Exercise, getExercisesForKnowledgePoint } from '../models/ExerciseBank'
import { ItemExposure, WrongRecord } from '../models/LearningModels'

// 一次练习的默认题量
export const DEFAULT_SESSION_ITEMS: number = 6
// 前置知识点就绪基线：低于该值视为"前置未ready"
export const READINESS_THRESHOLD: number = 0.5
// 单次练习中同一知识点的最大题量，避免"一个点刷到底"
export const MAX_ITEMS_PER_POINT: number = 4

// 题目在本次练习中的角色
export type ExerciseRole = 'target' | 'prerequisite' | 'review' | 'extra'

// 弱项诊断结果
export interface WeaknessReport {
  knowledgePointId: string
  name: string
  domain: KnowledgeDomain
  mastery: number
  target: number
  gap: number
  confidence: number
  readiness: number
  blockingPrerequisiteId: string
  priority: number
  attempts: number
  reason: string
}

// 排好的一道题
export interface ScheduledExercise {
  exercise: Exercise
  role: ExerciseRole
  reason: string
}

// 一次练习处方
export interface PracticePlan {
  sessionId: string
  createdAt: number
  headline: string
  items: ScheduledExercise[]
  focusKnowledgePointIds: string[]
  rationale: string[]
  estimatedMinutes: number
  isMaintenance: boolean
  // 期望收益调度会给出"本轮预计掌握度增益"（0~1），配额启发式不填
  expectedGain?: number
}

// 排题策略：quota = 原来的配额启发式；expected-gain = EGS 约束优化
export type PlanStrategy = 'quota' | 'expected-gain'

// 调度参数
export interface PlanOptions {
  itemCount?: number
  seed?: number
  now?: number
  // 只针对指定知识点生成定向练习
  targetKnowledgePointId?: string
  // 前置就绪基线，默认 0.5；用于阈值敏感性分析
  readinessThreshold?: number
  // 只在这些领域里排题（语法专项 / 词汇专项）；不传则全领域
  domain?: KnowledgeDomain
  // 排题策略，默认 quota（保持既有测试与演示行为不变）
  strategy?: PlanStrategy
  // 只排"到期复习"的知识点（复习中心专用）
  reviewOnly?: boolean
  // P1-02：按学习目标缩候选集（知识点 id 白名单）；空数组表示不限制
  allowedKnowledgePointIds?: string[]
}

// 掌握度 → 目标难度（最近发展区）
export function masteryToDifficulty(mastery: number): number {
  if (mastery < 0.4) {
    return 1
  }
  if (mastery < 0.65) {
    return 2
  }
  return 3
}

// 置信系数：练习次数越多，掌握度估计越可信
export function computeConfidence(attempts: number): number {
  if (attempts <= 0) {
    return 0
  }
  return 1 - 1 / (attempts + 1)
}

// 一次练习中最多安排多少道"到期复习"题
export const REVIEW_SLOTS_MAX: number = 2

/**
 * 间隔复习间隔（天）：掌握度越高，复习间隔越长；半衰期越长，间隔也按比例拉长。
 *
 * 基线仍是 1/3/7/14 天的分档（半衰期 = 7 天时完全一致），
 * 个性化半衰期通过 scale = h/7 平移：h=10.5 → 间隔 ×1.5，h=3 → 间隔 ×0.43。
 */
export function reviewIntervalDays(
  mastery: number,
  halfLifeDays: number = 7
): number {
  let base = 14
  if (mastery < 0.5) {
    base = 1
  } else if (mastery < 0.7) {
    base = 3
  } else if (mastery < 0.85) {
    base = 7
  }
  // 掌握度已经跌破 0.5：无论半衰期多长，都应该尽快复习，不能让个性化把复习推远
  if (base === 1) {
    return 1
  }
  const scale = Math.max(0.2, Math.min(4, halfLifeDays / 7))
  return Math.max(1, Math.round(base * scale))
}

/**
 * 是否到了复习时间。
 * updatedAt <= 0 表示"从未作答"，不参与复习调度（否则刚建的状态会被判成逾期）。
 */
export function isReviewDue(state: BKTState, now: number): boolean {
  if (state.updatedAt <= 0 || state.attempts <= 0) {
    return false
  }
  const intervalMs = reviewIntervalDays(
    state.masteryProbability, stateHalfLifeDays(state)
  ) * 86400000
  return now - state.updatedAt >= intervalMs
}

// 生成复习题的可读理由
export function reviewReason(
  knowledgePointId: string,
  map: Record<string, BKTState>,
  now: number
): string {
  const state = map[knowledgePointId]
  if (state === undefined) {
    return '按间隔复习计划巩固'
  }
  const days = Math.floor((now - state.updatedAt) / 86400000)
  return '上次练习在 ' + days + ' 天前，已到复习间隔，先巩固再攻坚'
}

/**
 * 错题排序：错得越多越靠前；错次数相同则最近错的优先。
 * 纯函数，便于自检与离线仿真。
 */
export function rankWrongCandidates(
  records: WrongRecord[],
  limit: number
): WrongRecord[] {
  const ranked: WrongRecord[] = []
  for (let i = 0; i < records.length; i++) {
    ranked.push(records[i])
  }
  ranked.sort((a: WrongRecord, b: WrongRecord): number => {
    if (a.wrongCount !== b.wrongCount) {
      return b.wrongCount - a.wrongCount
    }
    if (a.lastWrongAt !== b.lastWrongAt) {
      return b.lastWrongAt - a.lastWrongAt
    }
    return a.exerciseId < b.exerciseId ? -1 : 1
  })
  return ranked.slice(0, Math.max(0, limit))
}

// 确定性哈希：把字符串映射到 [0, 1)，用于可复现的"随机"排序
function hashUnit(key: string): number {
  let hash: number = 7
  for (let i = 0; i < key.length; i++) {
    hash = (hash * 31 + key.charCodeAt(i)) % 1000003
  }
  return hash / 1000003
}

// 把状态数组转成 id → 状态 的映射
export function indexStates(states: BKTState[]): Record<string, BKTState> {
  const map: Record<string, BKTState> = {}
  for (let i = 0; i < states.length; i++) {
    map[states[i].knowledgePointId] = states[i]
  }
  return map
}

// 取某知识点掌握度，缺失时按该知识点的初始掌握度兜底
function masteryOf(map: Record<string, BKTState>, knowledgePointId: string): number {
  const state = map[knowledgePointId]
  if (state !== undefined) {
    return state.masteryProbability
  }
  return getBKTParameters(knowledgePointId).initialMastery
}

function attemptsOf(map: Record<string, BKTState>, knowledgePointId: string): number {
  const state = map[knowledgePointId]
  return state === undefined ? 0 : state.attempts
}

/**
 * 沿前置链向下找"第一个真正就绪可以学的点"。
 *
 * 例：现在完成时被一般过去时卡住，但一般过去时又被动词基础卡住——
 * 此时本轮应该补动词基础，而不是直接考一般过去时。
 * 只做一层替换会在多级依赖里"补了个同样没学会的前置"。
 */
function resolveReadyPrerequisite(
  knowledgePointId: string,
  map: Record<string, BKTState>,
  readinessThreshold: number
): string {
  let current = knowledgePointId
  for (let guard = 0; guard < 6; guard++) {
    const point = getKnowledgePointById(current)
    if (point === undefined) {
      return current
    }
    let nextBlocker = ''
    for (let i = 0; i < point.prerequisiteIds.length; i++) {
      const preId = point.prerequisiteIds[i]
      if (masteryOf(map, preId) < readinessThreshold) {
        nextBlocker = preId
        break
      }
    }
    if (nextBlocker === '') {
      return current
    }
    current = nextBlocker
  }
  return current
}

/**
 * ① 弱项诊断：返回按优先级降序排列的知识点列表。
 *
 * @param readinessThreshold 前置就绪基线，默认 0.5。
 *        做成参数是为了支持"阈值敏感性分析"——调度器以为自己需要的就绪线，
 *        未必等于真实学习中前置起作用的位置。
 */
export function diagnoseWeaknesses(
  states: BKTState[],
  now: number,
  readinessThreshold: number = READINESS_THRESHOLD
): WeaknessReport[] {
  const map = indexStates(states)
  const reports: WeaknessReport[] = []

  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point: KnowledgePoint = KNOWLEDGE_POINTS[i]
    const mastery = masteryOf(map, point.id)
    const attempts = attemptsOf(map, point.id)
    const target = point.targetMastery
    const gap = Math.max(0, target - mastery)
    const confidence = computeConfidence(attempts)

    // 就绪度：所有前置里最低的那个决定"能不能学得动"
    let readiness = 1
    let blockingId = ''
    for (let p = 0; p < point.prerequisiteIds.length; p++) {
      const preId = point.prerequisiteIds[p]
      const preMastery = masteryOf(map, preId)
      if (preMastery < readinessThreshold) {
        const ratio = preMastery / readinessThreshold
        if (ratio < readiness) {
          readiness = ratio
          blockingId = preId
        }
      }
    }

    let priority = gap * (0.55 + 0.45 * confidence) * (0.35 + 0.65 * readiness)
    if (blockingId !== '') {
      // 前置未达标：本知识点降权，把机会让给前置知识点
      priority = priority * 0.5
    }

    let reason = ''
    if (attempts === 0) {
      reason = '还没练过，先摸个底（初始掌握度 ' + percent(mastery) + '）'
    } else if (gap <= 0.001) {
      reason = '已达标（' + percent(mastery) + '），做少量题保持手感'
    } else {
      reason = '掌握度 ' + percent(mastery) + '，距目标 ' + percent(target) +
        ' 还差 ' + percent(gap)
    }
    if (blockingId !== '') {
      reason = reason + '；前置「' + getKnowledgePointName(blockingId) +
        '」仅 ' + percent(masteryOf(map, blockingId)) + '，先补前置更划算'
    }

    reports.push({
      knowledgePointId: point.id,
      name: point.name,
      domain: point.domain,
      mastery: mastery,
      target: target,
      gap: gap,
      confidence: confidence,
      readiness: readiness,
      blockingPrerequisiteId: blockingId,
      priority: priority,
      attempts: attempts,
      reason: reason
    })
  }

  reports.sort((a: WeaknessReport, b: WeaknessReport): number => {
    if (Math.abs(a.priority - b.priority) > 0.0001) {
      return b.priority - a.priority
    }
    if (Math.abs(a.mastery - b.mastery) > 0.0001) {
      return a.mastery - b.mastery
    }
    return a.knowledgePointId < b.knowledgePointId ? -1 : 1
  })

  return reports
}

function percent(value: number): string {
  return (value * 100).toFixed(0) + '%'
}

/**
 * 为某个知识点挑题：难度匹配 + 曝光去重 + 间隔复习。
 */
function pickExercises(
  knowledgePointId: string,
  count: number,
  mastery: number,
  usedIds: string[],
  exposures: Record<string, ItemExposure>,
  seed: number,
  now: number
): Exercise[] {
  const all: Exercise[] = getExercisesForKnowledgePoint(knowledgePointId)
  const fresh: Exercise[] = []
  const reused: Exercise[] = []

  for (let i = 0; i < all.length; i++) {
    const exercise = all[i]
    if (usedIds.indexOf(exercise.id) >= 0) {
      continue
    }
    if (exposures[exercise.id] === undefined) {
      fresh.push(exercise)
    } else {
      reused.push(exercise)
    }
  }

  // 没做过的一律优先，做过的按"间隔 + 上次对错"排序
  const pool: Exercise[] = fresh.concat(reused)
  if (pool.length === 0) {
    return []
  }

  const targetDifficulty = masteryToDifficulty(mastery)
  const scored: Exercise[] = pool.slice()
  scored.sort((a: Exercise, b: Exercise): number => {
    return scoreExercise(b, targetDifficulty, exposures, seed, now) -
      scoreExercise(a, targetDifficulty, exposures, seed, now)
  })

  return scored.slice(0, count)
}

function scoreExercise(
  exercise: Exercise,
  targetDifficulty: number,
  exposures: Record<string, ItemExposure>,
  seed: number,
  now: number
): number {
  let score = 60 - Math.abs(exercise.difficulty - targetDifficulty) * 25

  const exposure = exposures[exercise.id]
  if (exposure === undefined) {
    score += 20
  } else {
    const days = (now - exposure.lastSeenAt) / 86400000
    score += Math.min(18, days * 3)
    if (!exposure.lastCorrect) {
      score += 12
    }
  }

  // 同一难度内做确定性打散，避免每次都从第 1 题开始
  score += hashUnit(exercise.id + '#' + seed) * 6
  return score
}

/**
 * ②③④ 生成一份练习处方。
 */
export function planSession(
  states: BKTState[],
  exposures: Record<string, ItemExposure>,
  options?: PlanOptions
): PracticePlan {
  const strategy: string = options !== undefined && options.strategy !== undefined
    ? options.strategy
    : 'quota'
  if (strategy === 'expected-gain') {
    return planExpectedGain(states, exposures, options)
  }

  const itemCount: number = options !== undefined && options.itemCount !== undefined
    ? options.itemCount
    : DEFAULT_SESSION_ITEMS
  const seed: number = options !== undefined && options.seed !== undefined
    ? options.seed
    : Math.floor(Date.now() / 86400000)
  const now: number = options !== undefined && options.now !== undefined
    ? options.now
    : Date.now()

  const readinessThreshold: number = options !== undefined &&
    options.readinessThreshold !== undefined
    ? options.readinessThreshold
    : READINESS_THRESHOLD

  const reports = diagnoseWeaknesses(states, now, readinessThreshold)
  const map = indexStates(states)

  // 领域过滤：语法专项只关心语法知识点，避免把词汇题混进来。
  // 放在诊断之后、处方之前，后面的配额/复习/补题都自然继承这个范围。
  let domainReports: WeaknessReport[] = reports
  if (options !== undefined && options.domain !== undefined) {
    domainReports = []
    for (let i = 0; i < reports.length; i++) {
      if (reports[i].domain === options.domain) {
        domainReports.push(reports[i])
      }
    }
  }
  // P1-02 目标过滤：只保留当前学习目标覆盖的知识点。
  // 与领域过滤一样放在候选生成之前，避免高阶用户被无关基础题占掉题位。
  if (options !== undefined && options.allowedKnowledgePointIds !== undefined &&
    options.allowedKnowledgePointIds.length > 0) {
    const allowed: string[] = options.allowedKnowledgePointIds
    const filtered: WeaknessReport[] = []
    for (let i = 0; i < domainReports.length; i++) {
      if (allowed.indexOf(domainReports[i].knowledgePointId) >= 0) {
        filtered.push(domainReports[i])
      }
    }
    domainReports = filtered
  }

  // 还有缺口的知识点
  const weak: WeaknessReport[] = []
  for (let i = 0; i < domainReports.length; i++) {
    if (domainReports[i].gap > 0.02) {
      weak.push(domainReports[i])
    }
  }
  const isMaintenance: boolean = weak.length === 0

  // 维护模式：全部达标时，挑掌握度最低的 3 个做保持练习
  const targets: WeaknessReport[] = []
  if (isMaintenance) {
    for (let i = 0; i < domainReports.length && targets.length < 3; i++) {
      targets.push(domainReports[i])
    }
  } else {
    for (let i = 0; i < weak.length && targets.length < 3; i++) {
      targets.push(weak[i])
    }
  }

  // 间隔复习：找出"到期该复习"的知识点。
  // 已进入本轮主攻目标的点不算复习——那属于补弱，不是记忆检验；
  // 否则两套标签会互相覆盖，复习统计也就失真了。
  const dueReports: WeaknessReport[] = []
  for (let i = 0; i < domainReports.length; i++) {
    const report = domainReports[i]
    const state = map[report.knowledgePointId]
    if (state === undefined || !isReviewDue(state, now)) {
      continue
    }
    let isTarget = false
    for (let t = 0; t < targets.length; t++) {
      if (targets[t].knowledgePointId === report.knowledgePointId) {
        isTarget = true
      }
    }
    if (!isTarget) {
      dueReports.push(report)
    }
  }
  // 复习题最多占 2 题，且必须保证主攻弱项至少还有 3 题
  let reviewSlots = Math.min(REVIEW_SLOTS_MAX, dueReports.length)
  if (itemCount - reviewSlots < 3) {
    reviewSlots = 0
  }
  const targetBudget = itemCount - reviewSlots

  // 题量分配：第一名 50%、第二名 30%、其余均分。
  // 注意这里必须给每个目标都留一个计数（可能是 0）：
  // 后面"前置替换"会按目标下标回查 counts[i]，缺项会读到 undefined，
  // 一旦参与算术就变成 NaN，直接让该知识点的选题返回 0 道。
  const counts: number[] = []
  let remaining: number = targetBudget
  for (let i = 0; i < targets.length; i++) {
    let share: number
    if (i === 0) {
      share = Math.ceil(targetBudget * 0.5)
    } else if (i === 1) {
      share = Math.ceil(targetBudget * 0.3)
    } else {
      share = 1
    }
    const take = Math.max(0, Math.min(share, remaining, MAX_ITEMS_PER_POINT))
    counts.push(take)
    remaining = remaining - take
  }
  // 还有剩余题量：均分给目标知识点（不超过单点上限）
  while (remaining > 0 && counts.length > 0) {
    let added = false
    for (let i = 0; i < counts.length && remaining > 0; i++) {
      if (counts[i] < MAX_ITEMS_PER_POINT) {
        counts[i] = counts[i] + 1
        remaining = remaining - 1
        added = true
      }
    }
    if (!added) {
      break
    }
  }

  const items: ScheduledExercise[] = []
  const usedIds: string[] = []
  const focusIds: string[] = []

  // 先按知识点合并槽位：同一个知识点被多个目标命中时只出一组题，
  // 避免"同一知识点在一轮里出现两次、角色标签还互相矛盾"。
  const assignIds: string[] = []
  const assignCounts: number[] = []
  const assignRoles: ExerciseRole[] = []
  const assignReasons: string[] = []
  const substitutions: string[] = []

  // 到期复习优先占位：这些题排在题单最前面，提醒"先巩固再攻坚"
  for (let i = 0; i < reviewSlots; i++) {
    const report = dueReports[i]
    const kpId = report.knowledgePointId
    if (assignIds.indexOf(kpId) >= 0) {
      continue
    }
    assignIds.push(kpId)
    assignCounts.push(1)
    assignRoles.push('review')
    assignReasons.push(reviewReason(kpId, map, now))
  }

  for (let i = 0; i < targets.length; i++) {
    const report = targets[i]
    let kpId = report.knowledgePointId
    let role: ExerciseRole = isMaintenance ? 'review' : 'target'
    let reason = report.reason

    // 前置未达标：本轮改为补前置，而不是硬推高阶题。
    // 多级依赖时要沿链找到第一个真正就绪的前置，否则会"补了个同样没学会的点"。
    if (!isMaintenance && report.blockingPrerequisiteId !== '') {
      kpId = resolveReadyPrerequisite(
        report.blockingPrerequisiteId, map, readinessThreshold
      )
      role = 'prerequisite'
      reason = '前置「' + getKnowledgePointName(kpId) + '」掌握度仅 ' +
        percent(masteryOf(map, kpId)) + '，先补齐再练「' + report.name + '」'
      substitutions.push('「' + report.name + '」→ 改练前置「' +
        getKnowledgePointName(kpId) + '」')
    }

    const existing = assignIds.indexOf(kpId)
    if (existing >= 0) {
      assignCounts[existing] = Math.min(
        MAX_ITEMS_PER_POINT, assignCounts[existing] + counts[i]
      )
      // 合并时角色取"更强的那个"：只要有一个槽位是目标弱项，
      // 这组题就按"针对弱项"标注；全部槽位都是补前置才标"补前置"。
      if (role === 'target') {
        assignRoles[existing] = 'target'
      }
    } else {
      assignIds.push(kpId)
      assignCounts.push(Math.min(MAX_ITEMS_PER_POINT, counts[i]))
      assignRoles.push(role)
      assignReasons.push(reason)
    }
  }

  for (let i = 0; i < assignIds.length; i++) {
    const kpId = assignIds[i]
    // 合并"前置替换"后配额可能超过总题量，这里统一按剩余名额截断
    const budget = Math.max(0, itemCount - items.length)
    const want = Math.min(assignCounts[i], budget)
    if (want <= 0) {
      continue
    }
    const mastery = masteryOf(map, kpId)
    const picked = pickExercises(
      kpId, want, mastery, usedIds, exposures, seed + i, now
    )

    for (let p = 0; p < picked.length; p++) {
      usedIds.push(picked[p].id)
      items.push({
        exercise: picked[p],
        role: assignRoles[i],
        reason: assignReasons[i]
      })
    }
    if (picked.length > 0 && focusIds.indexOf(kpId) < 0) {
      focusIds.push(kpId)
    }
  }

  // 题量不足时（题库耗尽/目标太少），从其他知识点补充。
  // 原则：只用"前置已就绪"的知识点补题；被前置卡住的知识点永远不直接出题，
  // 否则会出现"算法说先补前置，题单里却还在考高阶题"的自相矛盾。
  if (items.length < itemCount) {
    const pool: WeaknessReport[] = []
    for (let i = 0; i < weak.length; i++) {
      if (weak[i].blockingPrerequisiteId === '') {
        pool.push(weak[i])
      }
    }
    for (let i = 0; i < domainReports.length; i++) {
      if (domainReports[i].blockingPrerequisiteId === '' && pool.indexOf(domainReports[i]) < 0) {
        pool.push(domainReports[i])
      }
    }

    for (let i = 0; i < pool.length && items.length < itemCount; i++) {
      const report = pool[i]
      if (focusIds.indexOf(report.knowledgePointId) >= 0) {
        continue
      }
      const filler = pickExercises(
        report.knowledgePointId, itemCount - items.length,
        report.mastery, usedIds, exposures, seed + 90 + i, now
      )
      for (let p = 0; p < filler.length; p++) {
        usedIds.push(filler[p].id)
        items.push({
          exercise: filler[p],
          role: 'extra',
          reason: report.reason
        })
      }
      if (filler.length > 0 && focusIds.indexOf(report.knowledgePointId) < 0) {
        focusIds.push(report.knowledgePointId)
      }
    }
  }

  // 估算时长
  let seconds = 0
  for (let i = 0; i < items.length; i++) {
    seconds += items[i].exercise.estimatedSeconds
  }
  const estimatedMinutes = Math.max(1, Math.round(seconds / 60))

  // ④ 可解释性：把决策过程写成用户看得懂的理由
  const rationale: string[] = []
  const topReport = targets.length > 0 ? targets[0] : undefined
  let headline = ''

  if (targets.length === 0) {
    headline = '先做一组基础题，建立你的学习画像'
    rationale.push('当前还没有答题记录，先随机抽取基础题完成一次诊断。')
  } else if (isMaintenance) {
    headline = '全部知识点已达标，做一组题保持手感'
    rationale.push('所有知识点都达到目标掌握度，本轮转为间隔复习，防止遗忘。')
  } else {
    const topName = getKnowledgePointName(targets[0].knowledgePointId)
    if (targets[0].blockingPrerequisiteId !== '') {
      headline = '先补「' + getKnowledgePointName(targets[0].blockingPrerequisiteId) +
        '」，为「' + topName + '」打基础'
      rationale.push(
        '诊断：你当前最薄弱的是「' + topName + '」（' + percent(targets[0].mastery) +
          '），但它依赖的前置「' + getKnowledgePointName(targets[0].blockingPrerequisiteId) +
          '」只有 ' + percent(masteryOf(map, targets[0].blockingPrerequisiteId)) +
          '，低于 ' + percent(readinessThreshold) + ' 的就绪基线。'
      )
      rationale.push('策略：本轮先安排前置知识点的题目，避免直接做高阶题带来的挫败感。')
    } else {
      headline = '集中攻克「' + topName + '」'
      rationale.push(
        '诊断：你的「' + topName + '」掌握度为 ' + percent(targets[0].mastery) +
          '，低于 ' + percent(targets[0].target) + ' 的目标线。'
      )
    }

    if (targets.length > 1) {
      const names: string[] = []
      for (let i = 1; i < targets.length; i++) {
        names.push(getKnowledgePointName(targets[i].knowledgePointId) +
          '（' + percent(targets[i].mastery) + '）')
      }
      rationale.push('兼顾：本轮同时安排 ' + names.join('、') + ' 的题目，保持知识面均衡。')
    }

    const focusMastery = masteryOf(map, targets[0].knowledgePointId)
    const difficulty = masteryToDifficulty(focusMastery)
    rationale.push(
      '难度：按"最近发展区"把题目难度匹配到 ' + difficulty + ' 级' +
        '（掌握度 ' + percent(focusMastery) + '），既不会太简单也不会打击信心。'
    )
    rationale.push(
      '去重：优先选没做过的题；做过的题按"间隔天数"和"上次是否做错"排序，兼顾间隔复习。'
    )
  }

  if (reviewSlots > 0) {
    const names: string[] = []
    for (let i = 0; i < reviewSlots && i < dueReports.length; i++) {
      names.push(dueReports[i].name)
    }
    rationale.push('间隔复习：' + names.join('、') + ' 已到复习期，本轮先安排 ' +
      reviewSlots + ' 题巩固，避免边学边忘。')
  }

  if (substitutions.length > 0 && !isMaintenance) {
    rationale.push('补前置：本轮有 ' + substitutions.length + ' 处调整——' +
      substitutions.join('；') + '，先把地基补牢再上台阶。')
  }

  if (topReport !== undefined && topReport.confidence < 0.5 && topReport.attempts < 3) {
    rationale.push('注意：该知识点练习次数较少，掌握度估计置信度偏低，本次结果会更有参考价值。')
  }

  const sessionId = 'session-' + now + '-' + seed
  const createdAt = now

  return {
    sessionId: sessionId,
    createdAt: createdAt,
    headline: headline,
    items: items,
    focusKnowledgePointIds: focusIds,
    rationale: rationale,
    estimatedMinutes: estimatedMinutes,
    isMaintenance: isMaintenance
  }
}

// ---------- EGS：约束下的期望收益排题 ----------

interface GainEstimate {
  probability: number
  gain: number
}

interface GainTarget {
  knowledgePointId: string
  role: ExerciseRole
  reason: string
  readiness: number
}

interface GainCandidate {
  exercise: Exercise
  knowledgePointId: string
  role: ExerciseRole
  utility: number
  expectedGain: number
  probability: number
  reason: string
}

/**
 * 预测"掌握度 m 的学生做难度 d 的题"答对的概率。
 *
 * BKT 本身给出 P(正确) = m(1-S) + (1-m)G；再叠加一个难度修正：
 * 难度 1 比难度 2 更容易（+0.08），难度 3 更难（-0.08）。
 * 这个修正只是排题时的经验项，不写回 BKT。
 */
export function predictCorrectProbability(
  mastery: number,
  difficulty: number,
  knowledgePointId: string
): number {
  const params = getBKTParameters(knowledgePointId)
  const bkt = mastery * (1 - params.slipProbability) +
    (1 - mastery) * params.guessProbability
  const adjusted = bkt + (2 - difficulty) * 0.08
  return Math.max(0.05, Math.min(0.95, adjusted))
}

/**
 * 一道题的期望掌握度增益：
 *   E[Δ] = p · Δ(答对) + (1-p) · Δ(答错)
 * 其中 Δ 由 BKT 的两次更新得到（含学习率 T）。
 */
export function estimateItemGain(
  mastery: number,
  difficulty: number,
  knowledgePointId: string
): GainEstimate {
  const params = getBKTParameters(knowledgePointId)
  const p = predictCorrectProbability(mastery, difficulty, knowledgePointId)
  const afterCorrect = updateBKT(mastery, true, params)
  const afterWrong = updateBKT(mastery, false, params)
  const gain = p * (afterCorrect - mastery) + (1 - p) * (afterWrong - mastery)
  return { probability: p, gain: gain }
}

function addGainTarget(
  targets: GainTarget[],
  targetIndex: Record<string, number>,
  knowledgePointId: string,
  role: ExerciseRole,
  reason: string,
  readiness: number
): void {
  const existing = targetIndex[knowledgePointId]
  if (existing !== undefined) {
    // 同一个知识点被多个目标命中：目标角色优先于"补前置/复习"
    if (role === 'target' && targets[existing].role !== 'target') {
      targets[existing].role = 'target'
      targets[existing].reason = reason
    }
    return
  }
  targetIndex[knowledgePointId] = targets.length
  targets.push({
    knowledgePointId: knowledgePointId,
    role: role,
    reason: reason,
    readiness: readiness
  })
}

/**
 * EGS 排题：从所有可出题目里选期望收益最大、且满足约束的 itemCount 道。
 *
 * 与配额启发式的区别：
 *   · 不是先按 50%/30% 分题量再选，而是逐题选当前期望增益最高的；
 *   · 单知识点题目越多，边际收益按 0.82^count 递减，自然避免"一个点刷到底"；
 *   · 约束显式：单点 ≤4、复习题 ≤2（维护模式除外）、同轮不重复、前置未达标不直接考。
 */
function planExpectedGain(
  states: BKTState[],
  exposures: Record<string, ItemExposure>,
  options?: PlanOptions
): PracticePlan {
  const itemCount: number = options !== undefined && options.itemCount !== undefined
    ? options.itemCount
    : DEFAULT_SESSION_ITEMS
  const seed: number = options !== undefined && options.seed !== undefined
    ? options.seed
    : Math.floor(Date.now() / 86400000)
  const now: number = options !== undefined && options.now !== undefined
    ? options.now
    : Date.now()
  const readinessThreshold: number = options !== undefined &&
    options.readinessThreshold !== undefined
    ? options.readinessThreshold
    : READINESS_THRESHOLD

  let reports = diagnoseWeaknesses(states, now, readinessThreshold)
  if (options !== undefined && options.domain !== undefined) {
    const filtered: WeaknessReport[] = []
    for (let i = 0; i < reports.length; i++) {
      if (reports[i].domain === options.domain) {
        filtered.push(reports[i])
      }
    }
    reports = filtered
  }
  // P1-02：目标白名单过滤（与 quota 路径保持一致）
  if (options !== undefined && options.allowedKnowledgePointIds !== undefined &&
    options.allowedKnowledgePointIds.length > 0) {
    const allowed: string[] = options.allowedKnowledgePointIds
    const filtered: WeaknessReport[] = []
    for (let i = 0; i < reports.length; i++) {
      if (allowed.indexOf(reports[i].knowledgePointId) >= 0) {
        filtered.push(reports[i])
      }
    }
    reports = filtered
  }

  // 定向练习：只诊断指定知识点。
  // 如果该知识点存在未达标前置，后续逻辑仍会自动替换为前置知识点。
  if (options !== undefined &&
    options.targetKnowledgePointId !== undefined) {
    const targeted: WeaknessReport[] = []

    for (let i = 0; i < reports.length; i++) {
      if (reports[i].knowledgePointId === options.targetKnowledgePointId) {
        targeted.push(reports[i])
      }
    }

    reports = targeted
  }

  const reviewOnly: boolean = options !== undefined && options.reviewOnly === true
  const map = indexStates(states)
  if (reviewOnly) {
    const dueReports: WeaknessReport[] = []
    for (let i = 0; i < reports.length; i++) {
      const state = map[reports[i].knowledgePointId]
      if (state !== undefined && isReviewDue(state, now)) {
        dueReports.push(reports[i])
      }
    }
    reports = dueReports
  }

  const targets: GainTarget[] = []
  const targetIndex: Record<string, number> = {}
  const substitutions: string[] = []

  for (let i = 0; i < reports.length; i++) {
    const report = reports[i]
    if (!reviewOnly && report.gap > 0.02 && report.blockingPrerequisiteId !== '') {
      // 前置未达标：不直接考目标，沿前置链找到第一个真正就绪的点
      const readyId = resolveReadyPrerequisite(
        report.blockingPrerequisiteId, map, readinessThreshold
      )
      addGainTarget(
        targets, targetIndex, readyId, 'prerequisite',
        '前置链上「' + getKnowledgePointName(readyId) +
          '」仅 ' + percent(masteryOf(map, readyId)) +
          '，先补齐再练「' + report.name + '」',
        1
      )
      substitutions.push('「' + report.name + '」→ 补前置「' +
        getKnowledgePointName(readyId) + '」')
    } else {
      const role: ExerciseRole = reviewOnly
        ? 'review'
        : (report.gap > 0.02 ? 'target' : 'review')
      addGainTarget(
        targets, targetIndex, report.knowledgePointId, role,
        report.reason,
        report.readiness
      )
    }
  }

  // 到期复习：不在主攻目标里的知识点，按到期时间给额外收益
  for (let i = 0; i < reports.length; i++) {
    const report = reports[i]
    const state = map[report.knowledgePointId]
    if (state === undefined || !isReviewDue(state, now)) {
      continue
    }
    addGainTarget(
      targets, targetIndex, report.knowledgePointId, 'review',
      reviewReason(report.knowledgePointId, map, now), 1
    )
  }

  const hasWeakTarget = reports.some((r: WeaknessReport) => r.gap > 0.02)
  const isMaintenance = !hasWeakTarget
  const hasNonReviewTarget = targets.some((t: GainTarget) => t.role !== 'review')
  const reviewLimit = hasNonReviewTarget ? REVIEW_SLOTS_MAX : itemCount

  const candidates: GainCandidate[] = []
  for (let t = 0; t < targets.length; t++) {
    const target = targets[t]
    const mastery = masteryOf(map, target.knowledgePointId)
    const targetDifficulty = masteryToDifficulty(mastery)
    const all: Exercise[] = getExercisesForKnowledgePoint(target.knowledgePointId)

    for (let i = 0; i < all.length; i++) {
      const exercise = all[i]
      const estimate = estimateItemGain(mastery, exercise.difficulty, target.knowledgePointId)

      // 期望收益 × 就绪度折扣：前置越差，收益越难兑现
      let utility = estimate.gain * (0.4 + 0.6 * target.readiness)

      // 到期复习的紧迫度：拖得越久，bonus 越高
      if (target.role === 'review') {
        const state = map[target.knowledgePointId]
        let overdueDays = 0
        if (state !== undefined) {
          const interval = reviewIntervalDays(state.masteryProbability)
          overdueDays = Math.max(0,
            Math.floor((now - state.updatedAt) / 86400000) - interval)
        }
        utility = utility + 0.03 + Math.min(3, overdueDays) * 0.01
      }

      // 曝光惩罚：同一道题做得越多，新增信息越少（不是简单按天数打折）。
      // 用 1/(1+0.7×timesSeen) 做平滑衰减，既避免反复刷同一批题，也不会把旧题一棍子打死。
      const exposure = exposures[exercise.id]
      if (exposure === undefined) {
        utility = utility + 0.01
      } else {
        utility = utility / (1 + 0.3 * exposure.timesSeen)
        if (!exposure.lastCorrect) {
          utility = utility * 1.15
        }
      }

      // 目标达成激励：掌握度已经接近目标线时，把它推过线的边际价值更高。
      // 否则 EGS 会把收益摊在每个点上，目标达成率反而低于"集中攻坚"。
      const point = getKnowledgePointById(target.knowledgePointId)
      if (point !== undefined && mastery < point.targetMastery &&
        mastery >= point.targetMastery - 0.20) {
        utility = utility * 1.20
      }

      // 难度偏离最近发展区两级以上：收益打折（太难会挫败，太简单没增益）
      if (Math.abs(exercise.difficulty - targetDifficulty) >= 2) {
        utility = utility * 0.65
      }

      candidates.push({
        exercise: exercise,
        knowledgePointId: target.knowledgePointId,
        role: target.role,
        utility: utility,
        expectedGain: estimate.gain,
        probability: estimate.probability,
        reason: target.reason
      })
    }
  }

  const chosen: GainCandidate[] = []
  const chosenIds: Record<string, boolean> = {}
  const kpCounts: Record<string, number> = {}
  let reviewCount = 0

  while (chosen.length < itemCount) {
    let best: GainCandidate | undefined = undefined
    let bestScore = -1000000

    for (let i = 0; i < candidates.length; i++) {
      const candidate = candidates[i]
      if (chosenIds[candidate.exercise.id] === true) {
        continue
      }
      const count = kpCounts[candidate.knowledgePointId] === undefined
        ? 0
        : kpCounts[candidate.knowledgePointId]
      if (count >= MAX_ITEMS_PER_POINT) {
        continue
      }
      if (candidate.role === 'review' && reviewCount >= reviewLimit) {
        continue
      }

      // 边际收益递减：同一个知识点每多选一题，收益乘 0.82
      const diversity = Math.pow(0.82, count)
      const score = candidate.utility * diversity +
        hashUnit(candidate.exercise.id + '#' + seed) * 0.000001
      if (score > bestScore) {
        bestScore = score
        best = candidate
      }
    }

    if (best === undefined) {
      break
    }

    chosen.push(best)
    chosenIds[best.exercise.id] = true
    kpCounts[best.knowledgePointId] = kpCounts[best.knowledgePointId] === undefined
      ? 1
      : kpCounts[best.knowledgePointId] + 1
    if (best.role === 'review') {
      reviewCount++
    }
  }

  const items: ScheduledExercise[] = []
  const focusIds: string[] = []
  let totalGain = 0
  let seconds = 0

  for (let i = 0; i < chosen.length; i++) {
    const candidate = chosen[i]
    items.push({
      exercise: candidate.exercise,
      role: candidate.role,
      reason: candidate.reason
    })
    if (focusIds.indexOf(candidate.knowledgePointId) < 0) {
      focusIds.push(candidate.knowledgePointId)
    }
    totalGain = totalGain + candidate.expectedGain
    seconds = seconds + candidate.exercise.estimatedSeconds
  }

  const estimatedMinutes = Math.max(1, Math.round(seconds / 60))

  // 标题与理由
  let headline = ''
  if (reviewOnly && chosen.length === 0) {
    headline = '暂无到期复习，继续保持'
  } else if (reviewOnly && chosen.length > 0) {
    headline = '到期复习：' + focusIds.length + ' 个知识点'
  } else if (targets.length === 0 || chosen.length === 0) {
    headline = '先做一组基础题，建立你的学习画像'
  } else if (isMaintenance) {
    headline = '全部知识点已达标，按期望收益做一组保持题'
  } else {
    // 标题跟"实际排在第一道的题"走，避免"标题说 A、第一题是 B"
    const topCandidate = chosen[0]
    if (topCandidate.role === 'prerequisite') {
      headline = '先补「' + getKnowledgePointName(topCandidate.knowledgePointId) +
        '」，为高阶内容打基础'
    } else {
      headline = '集中攻克「' + getKnowledgePointName(topCandidate.knowledgePointId) + '」'
    }
  }

  const rationale: string[] = []
  if (reviewOnly) {
    rationale.push(
      '复习：本轮只排到期复习，不引入新的弱项目标；答对会拉长该知识点的半衰期，答错会缩短。'
    )
  } else {
    rationale.push(
      '策略：按"期望掌握度增益"从高到低选题，而不是先按 50%/30% 分题量。'
    )
  }
  rationale.push(
    '收益：按当前 BKT 估计，本轮期望提升 ' +
      (totalGain >= 0 ? '+' : '') + (totalGain * 100).toFixed(1) +
      'pt（题目越贴近最近发展区，期望收益越高）。'
  )
  rationale.push(
    '约束：单知识点 ≤ ' + MAX_ITEMS_PER_POINT + ' 题、复习题 ≤ ' +
      (hasNonReviewTarget ? REVIEW_SLOTS_MAX : itemCount) +
      ' 题、同轮不重复、前置未达标不直接考。'
  )
  if (reviewCount > 0) {
    rationale.push('复习：本轮含 ' + reviewCount + ' 道到期复习题，优先抵消遗忘。')
  }
  if (substitutions.length > 0 && !isMaintenance) {
    const unique: string[] = []
    for (let i = 0; i < substitutions.length; i++) {
      if (unique.indexOf(substitutions[i]) < 0) {
        unique.push(substitutions[i])
      }
    }
    rationale.push('补前置：' + unique.join('；') + '。')
  }
  if (items.length < itemCount) {
    rationale.push('注意：题库可用题目不足，本轮只排出 ' + items.length + ' 题。')
  }

  return {
    sessionId: 'egs-' + now + '-' + seed,
    createdAt: now,
    headline: headline,
    items: items,
    focusKnowledgePointIds: focusIds,
    rationale: rationale,
    estimatedMinutes: estimatedMinutes,
    isMaintenance: reviewOnly ? false : isMaintenance,
    expectedGain: totalGain
  }
}

/**
 * 估算"再答对一题"能带来多少掌握度提升，用于首页展示预期收益。
 */
export function estimateGain(state: BKTState, knowledgePointId: string): number {
  const next = updateBKT(
    state.masteryProbability,
    true,
    getBKTParameters(knowledgePointId)
  )
  return Math.max(0, next - state.masteryProbability)
}
