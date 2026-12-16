/**
 * 知跃 AI - 作答证据模型（Evidence Model）
 *
 * 标准 BKT 只消费一个比特：答对 / 答错。但一次作答还带着两路证据：
 *   · 用了多久（相对这道题的预期时长）
 *   · 这道题有多难
 *
 * 本模块把这两路证据折算成"对数几率修正量"，直接在几率空间里融合：
 *
 *   logit P(L | 作答) = logit P(L | 对错) + β · z(t) + η · (d - 2)
 *
 *   z(t) = clamp(log2(实际时长 / 预期时长), -1, 1)
 *
 * 为什么是"对数几率"而不是"乘一个权重"：
 *   1. 贝叶斯更新本来就在几率空间里做加法，时长证据与对错证据可以同层融合；
 *   2. β 有直接语义——用时每翻一倍，掌握几率乘以 e^(-β)。
 *      β = 0.7 时约等于 ×0.50，答辩时一句话能讲清；
 *   3. 无信号时严格退化：时长 = 预期、难度 = 2 时修正量为 0，与标准 BKT 完全一致。
 *
 * 方向约定（这是一个显式假设，需要真人数据检验）：
 *   · 用时短 → 流畅提取 → 支持"已掌握"；用时很长 → 可能是勉强想起或蒙对 → 打折
 *   · 答错但很快 → 更像"会但失误"；答错且犹豫 → 更像"确实不会"
 *   · 难题答对 → 证据更强；简单题答错 → 证据更强
 */

import { AnswerEvidence } from '../models/LearningModels'

// β：用时每翻一倍，掌握几率的对数修正量。0.7 ≈ 几率减半
export const RESPONSE_TIME_BETA: number = 0.7
// η：题目难度每高一级带来的对数几率修正
export const DIFFICULTY_BETA: number = 0.15
// 单次作答的最大修正量，避免一道题把掌握度打穿
export const MAX_LOG_ODDS_SHIFT: number = 1.2
// 明显偏快 / 偏慢的判定线（用于界面文案）
export const FAST_RATIO: number = 0.7
export const SLOW_RATIO: number = 1.4

// 实际耗时 / 预期耗时。缺少任一时返回 1（视为"正常速度"）
export function responseTimeRatio(durationMs: number, expectedSeconds: number): number {
  if (durationMs <= 0 || expectedSeconds <= 0) {
    return 1
  }
  return durationMs / (expectedSeconds * 1000)
}

/**
 * 把时长比映射成"翻倍次数"，并截断到 [-1, 1]：
 *   实际用时 = 预期的一半 → -1（快一倍）
 *   实际用时 = 预期的两倍 → +1（慢一倍）
 */
export function normalizedLogTime(ratio: number): number {
  if (ratio <= 0) {
    return 0
  }
  const doublings = Math.log(ratio) / Math.LN2
  return Math.max(-1, Math.min(1, doublings))
}

/**
 * 计算一次作答的对数几率修正量。
 *
 * @param evidence 作答证据
 * @param beta 时长证据的强度，默认 RESPONSE_TIME_BETA；实验里用它做敏感性分析
 */
export function computeLogOddsShift(
  evidence: AnswerEvidence,
  beta: number = RESPONSE_TIME_BETA
): number {
  if (evidence.skipped) {
    return 0
  }

  const ratio = responseTimeRatio(evidence.durationMs, evidence.expectedSeconds)
  const z = normalizedLogTime(ratio)

  // 快 → z < 0 → 修正为正（提高掌握几率）；慢 → 修正为负
  const timeShift = -beta * z

  let difficultyShift = 0
  if (evidence.difficulty >= 1 && evidence.difficulty <= 3) {
    difficultyShift = DIFFICULTY_BETA * (evidence.difficulty - 2)
  }

  const shift = timeShift + difficultyShift
  return Math.max(-MAX_LOG_ODDS_SHIFT, Math.min(MAX_LOG_ODDS_SHIFT, shift))
}

/**
 * 在几率空间里施加修正量。
 * 先夹住概率避免 logit 发散，再 exp 回概率。
 */
export function applyLogOddsShift(probability: number, shift: number): number {
  const clamped = Math.max(1e-6, Math.min(1 - 1e-6, probability))
  const logit = Math.log(clamped / (1 - clamped)) + shift
  const boundedLogit = Math.max(-12, Math.min(12, logit))
  const odds = Math.exp(boundedLogit)
  return odds / (1 + odds)
}

// 修正量换算成"掌握几率倍数"，供界面展示：1.5 表示这次作答让几率变成 1.5 倍
export function oddsMultiplier(shift: number): number {
  return Math.exp(shift)
}

// 证据的可读解释，供界面直接展示（让"算法在用时"这件事可见）
export function describeEvidence(evidence: AnswerEvidence): string {
  if (evidence.skipped) {
    return '已跳过，不产生掌握度证据'
  }
  const ratio = responseTimeRatio(evidence.durationMs, evidence.expectedSeconds)
  if (evidence.isCorrect) {
    if (ratio < FAST_RATIO) {
      return '答对 · 用时快 · 更像真会'
    }
    if (ratio > SLOW_RATIO) {
      return '答对 · 用时偏慢 · 可能蒙对，打折'
    }
    return '答对 · 用时正常'
  }
  if (ratio < FAST_RATIO) {
    return '答错 · 用时快 · 更像失误，少扣'
  }
  if (ratio > SLOW_RATIO) {
    return '答错 · 用时偏慢 · 更像没掌握'
  }
  return '答错 · 用时正常'
}
