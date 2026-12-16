/**
 * 知跃 AI - 算法自检（Algorithm Self-Test）
 *
 * 用途：在没有真机的情况下，也能用控制台输出证明算法"算得对、排得合理"。
 * 覆盖四类断言：
 *   A. BKT 数学正确性（与手算结果比对）
 *   B. BKT 行为合理性（答对上升、答错下降、概率不越界、长期收敛）
 *   C. 弱项诊断（前置未达标时降权、排序稳定）
 *   D. 题目调度（题量、去重、难度匹配、确定性复现、前置替换）
 *
 * 打开方式：Index.ets 里把 DEBUG_SELF_TEST 置为 true，或直接调用 runSelfTests()。
 * 输出为纯文本，可以原样贴进答辩 PPT 或技术文档。
 */

import {
  DEFAULT_BKT_PARAMETERS,
  BKTState,
  updateBKT,
  updateBKTWithEvidence,
  decayMastery,
  MIN_MASTERY,
  MAX_MASTERY,
  DECAY_HALF_LIFE_DAYS,
  MIN_HALF_LIFE_DAYS,
  MAX_HALF_LIFE_DAYS,
  stateHalfLifeDays,
  aggregateVocabularyMastery
} from './BKTService'
import {
  AnswerEvidence
} from '../models/LearningModels'
import {
  computeLogOddsShift,
  oddsMultiplier,
  MAX_LOG_ODDS_SHIFT
} from './EvidenceModel'
import {
  PLACEMENT_ITEM_COUNT,
  PLACEMENT_MIN_DISTINCT_POINTS,
  distinctPointCount,
  selectPlacementExercise
} from './PlacementSelector'
import {
  WeaknessReport,
  PracticePlan,
  diagnoseWeaknesses,
  planSession,
  masteryToDifficulty,
  isReviewDue,
  reviewIntervalDays,
  rankWrongCandidates,
  MAX_ITEMS_PER_POINT,
  REVIEW_SLOTS_MAX
} from './AdaptiveExerciseScheduler'
import { WrongRecord } from '../models/LearningModels'
import {
  GRAMMAR_VERB_BASE,
  GRAMMAR_THIRD_PERSON,
  GRAMMAR_PRESENT_CONTINUOUS,
  GRAMMAR_PAST_SIMPLE,
  GRAMMAR_PRESENT_PERFECT,
  VOCAB_ACADEMIC_CORE,
  KNOWLEDGE_POINTS
} from '../models/KnowledgeCatalog'
import { Exercise, getExercisesForKnowledgePoint, getExerciseById, getExerciseBankSize, getGenerationReport } from '../models/ExerciseBank'
import { generateGrammarExercises } from './QuestionGenerator'
import { classifyError } from './ErrorDiagnosis'
import { GraphSlot, layoutKnowledgeGraph } from './GraphLayout'
import { buildWeeklyPlan } from './WeeklyPlanner'
import {
  compareReviewPriority,
  reviewUrgency,
  reviewUrgencyLabel
} from './ReviewPriority'
import { parseLongSentence } from './LongSentenceParser'

export interface SelfTestResult {
  name: string
  passed: boolean
  detail: string
}

export interface SelfTestReport {
  total: number
  passed: number
  failed: number
  results: SelfTestResult[]
}

function approx(actual: number, expected: number, tolerance: number): boolean {
  return Math.abs(actual - expected) < tolerance
}

function makeState(id: string, mastery: number, attempts: number): BKTState {
  return {
    knowledgePointId: id,
    masteryProbability: mastery,
    attempts: attempts,
    correctCount: Math.round(attempts * mastery),
    updatedAt: 0,
    halfLifeDays: DECAY_HALF_LIFE_DAYS
  }
}

// 构造一组知识点状态：默认 0.95（已掌握），可对指定知识点覆盖掌握度
function makeBaseline(ids: string[], values: number[]): BKTState[] {
  const states: BKTState[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point = KNOWLEDGE_POINTS[i]
    let mastery = 0.95
    for (let k = 0; k < ids.length; k++) {
      if (ids[k] === point.id) {
        mastery = values[k]
      }
    }
    states.push(makeState(point.id, mastery, 8))
  }
  return states
}

// A. BKT 数学正确性
function testBKTMath(results: SelfTestResult[]): void {
  const afterCorrect = updateBKT(0.2, true, DEFAULT_BKT_PARAMETERS)
  results.push({
    name: 'A1 答对一次的后验掌握度 = 0.5765',
    passed: approx(afterCorrect, 0.57647, 0.0005),
    detail: '实际 ' + afterCorrect.toFixed(4)
  })

  const afterWrong = updateBKT(afterCorrect, false, DEFAULT_BKT_PARAMETERS)
  results.push({
    name: 'A2 再答错一次的后验掌握度 = 0.2309',
    passed: approx(afterWrong, 0.23086, 0.0005),
    detail: '实际 ' + afterWrong.toFixed(4)
  })

  const zero = updateBKT(0, true, DEFAULT_BKT_PARAMETERS)
  results.push({
    name: 'A3 先验为 0 时不会出现 NaN',
    passed: !isNaN(zero) && zero >= 0 && zero <= 1,
    detail: '实际 ' + zero.toFixed(4)
  })
}

// B. BKT 行为合理性
function testBKTBehavior(results: SelfTestResult[]): void {
  let mastery = DEFAULT_BKT_PARAMETERS.initialMastery
  const before = mastery
  mastery = updateBKT(mastery, true, DEFAULT_BKT_PARAMETERS)
  results.push({
    name: 'B1 答对后掌握度上升',
    passed: mastery > before,
    detail: before.toFixed(3) + ' → ' + mastery.toFixed(3)
  })

  const beforeWrong = mastery
  mastery = updateBKT(mastery, false, DEFAULT_BKT_PARAMETERS)
  results.push({
    name: 'B2 答错后掌握度下降',
    passed: mastery < beforeWrong,
    detail: beforeWrong.toFixed(3) + ' → ' + mastery.toFixed(3)
  })

  // 长期：80% 正确率下的收敛
  let simulated = 0.2
  for (let i = 0; i < 60; i++) {
    simulated = updateBKT(simulated, i % 5 !== 0, DEFAULT_BKT_PARAMETERS)
  }
  results.push({
    name: 'B3 80% 正确率练 60 题后掌握度 > 0.85',
    passed: simulated > 0.85,
    detail: '收敛到 ' + (simulated * 100).toFixed(1) + '%'
  })

  let low = 0.9
  for (let i = 0; i < 30; i++) {
    low = updateBKT(low, false, DEFAULT_BKT_PARAMETERS)
  }
  results.push({
    name: 'B4 连续答错后掌握度收敛到低位（< 0.2）',
    passed: low < 0.2,
    detail: '收敛到 ' + (low * 100).toFixed(1) + '%'
  })

  let bounded = 0.5
  let inRange = true
  for (let i = 0; i < 200; i++) {
    bounded = updateBKT(bounded, i % 3 !== 0, DEFAULT_BKT_PARAMETERS)
    if (bounded < 0 || bounded > 1) {
      inRange = false
    }
  }
  results.push({
    name: 'B5 连算 200 次概率始终在 [0,1]',
    passed: inRange,
    detail: '末值 ' + bounded.toFixed(4)
  })
}

// G. 证据融合（EF-BKT）
function makeEvidence(
  isCorrect: boolean,
  ratio: number,
  difficulty: number
): AnswerEvidence {
  const expectedSeconds = 20
  return {
    isCorrect: isCorrect,
    durationMs: Math.round(expectedSeconds * ratio * 1000),
    expectedSeconds: expectedSeconds,
    difficulty: difficulty,
    skipped: false
  }
}

function testEvidenceFusion(results: SelfTestResult[]): void {
  const params = DEFAULT_BKT_PARAMETERS
  const prior = 0.4

  // G1：快速答对比缓慢答对带来更高的后验
  const fastCorrect = updateBKTWithEvidence(
    prior, true, params, makeEvidence(true, 0.4, 2)
  )
  const slowCorrect = updateBKTWithEvidence(
    prior, true, params, makeEvidence(true, 2.2, 2)
  )
  results.push({
    name: 'G1 快速答对的证据强于缓慢答对',
    passed: fastCorrect > slowCorrect + 0.001,
    detail: '快答 ' + fastCorrect.toFixed(4) + ' vs 慢答 ' + slowCorrect.toFixed(4)
  })

  // G2：答错但答得快，更像"会但失误"，掌握度应高于"犹豫很久才答错"
  const fastWrong = updateBKTWithEvidence(
    prior, false, params, makeEvidence(false, 0.4, 2)
  )
  const slowWrong = updateBKTWithEvidence(
    prior, false, params, makeEvidence(false, 2.2, 2)
  )
  results.push({
    name: 'G2 快速答错更像失误，扣得比慢速答错少',
    passed: fastWrong > slowWrong + 0.001,
    detail: '快错 ' + fastWrong.toFixed(4) + ' vs 慢错 ' + slowWrong.toFixed(4)
  })

  // G3：难题答对的证据强于简单题答对
  const hardCorrect = updateBKTWithEvidence(
    prior, true, params, makeEvidence(true, 1, 3)
  )
  const easyCorrect = updateBKTWithEvidence(
    prior, true, params, makeEvidence(true, 1, 1)
  )
  results.push({
    name: 'G3 答对难题比答对简单题更能提升掌握度',
    passed: hardCorrect > easyCorrect + 0.001,
    detail: '难题 ' + hardCorrect.toFixed(4) + ' vs 简单题 ' + easyCorrect.toFixed(4)
  })

  // G4：简单题答错比难题答错更能说明没掌握
  const easyWrong = updateBKTWithEvidence(
    prior, false, params, makeEvidence(false, 1, 1)
  )
  const hardWrong = updateBKTWithEvidence(
    prior, false, params, makeEvidence(false, 1, 3)
  )
  results.push({
    name: 'G4 答错简单题比答错难题扣得更多',
    passed: easyWrong < hardWrong - 0.001,
    detail: '简单题错 ' + easyWrong.toFixed(4) + ' vs 难题错 ' + hardWrong.toFixed(4)
  })

  // G5：无信号时严格退化为标准 BKT（这是"不劣化"的设计前提）
  const standard = updateBKT(prior, true, params)
  const neutral = updateBKTWithEvidence(
    prior, true, params, makeEvidence(true, 1, 2)
  )
  results.push({
    name: 'G5 时长=预期且难度=2 时与标准 BKT 完全一致',
    passed: Math.abs(neutral - standard) < 1e-12,
    detail: 'EF ' + neutral.toFixed(6) + ' vs BKT ' + standard.toFixed(6)
  })

  // G6：极端时长/难度下，证据修正量与掌握度都不越界
  let bounded = 0.5
  let allInRange = true
  let shiftInRange = true
  for (let i = 0; i < 200; i++) {
    const evidence = makeEvidence(i % 2 === 0, i % 3 === 0 ? 0.1 : 3.0, 1 + (i % 3))
    const shift = computeLogOddsShift(evidence)
    if (Math.abs(shift) > MAX_LOG_ODDS_SHIFT + 1e-9) {
      shiftInRange = false
    }
    bounded = updateBKTWithEvidence(bounded, evidence.isCorrect, params, evidence)
    if (bounded < MIN_MASTERY - 1e-9 || bounded > MAX_MASTERY + 1e-9) {
      allInRange = false
    }
  }
  results.push({
    name: 'G6 200 次极端证据下修正量与掌握度均不越界',
    passed: allInRange && shiftInRange,
    detail: '末值 ' + bounded.toFixed(4) + '，修正量上限 ±' + MAX_LOG_ODDS_SHIFT
  })

  // G7：跳过不产生证据，掌握度原样返回
  const skippedEvidence: AnswerEvidence = {
    isCorrect: false,
    durationMs: 3000,
    expectedSeconds: 20,
    difficulty: 1,
    skipped: true
  }
  const skipped = updateBKTWithEvidence(prior, false, params, skippedEvidence)
  results.push({
    name: 'G7 跳过作答不改变掌握度',
    passed: Math.abs(skipped - prior) < 1e-12,
    detail: '跳过 ' + prior.toFixed(4) + ' → ' + skipped.toFixed(4)
  })

  // G8：β = 0 时完全关闭时长证据（难度保持中性），应与标准 BKT 一致
  const noEvidence = updateBKTWithEvidence(
    prior, true, params, makeEvidence(true, 0.2, 2), 0
  )
  results.push({
    name: 'G8 β=0 且难度中性时退化为标准 BKT',
    passed: Math.abs(noEvidence - standard) < 1e-12 &&
      Math.abs(oddsMultiplier(0) - 1) < 1e-12,
    detail: 'EF ' + noEvidence.toFixed(6) + ' vs BKT ' + standard.toFixed(6)
  })
}

// H. 冷启动诊断测评
function makeInitialStates(): BKTState[] {
  const states: BKTState[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point = KNOWLEDGE_POINTS[i]
    states.push(makeState(point.id, point.parameters.initialMastery, 0))
  }
  return states
}

function testPlacement(results: SelfTestResult[]): void {
  const initial = makeInitialStates()

  // H1：先验下"动词基础"的 p(1-p) 最大（0.3×0.7=0.21），应先测它
  const first = selectPlacementExercise(initial, [], [], 20261206)
  results.push({
    name: 'H1 先验下优先测最不确定的知识点',
    passed: first !== undefined && first.knowledgePointId === GRAMMAR_VERB_BASE,
    detail: first === undefined ? '未选出题目' : '首题知识点 ' + first.knowledgePointId
  })

  // H2：同一个知识点测过一次后降权，第二题应换一个点
  const firstIds: string[] = first === undefined ? [] : [first.id]
  const firstKps: string[] = first === undefined ? [] : [first.knowledgePointId]
  const second = selectPlacementExercise(initial, firstIds, firstKps, 20261207)
  results.push({
    name: 'H2 已测过的知识点降权，第二题换点',
    passed: second !== undefined && second.knowledgePointId !== GRAMMAR_VERB_BASE,
    detail: second === undefined ? '未选出题目' : '第二题 ' + second.knowledgePointId
  })

  // H3：连续选 6 题，题目不重复，且至少覆盖 4 个知识点
  const askedIds: string[] = []
  const askedKps: string[] = []
  let unique = true
  for (let i = 0; i < PLACEMENT_ITEM_COUNT; i++) {
    const exercise = selectPlacementExercise(initial, askedIds, askedKps, 100 + i)
    if (exercise === undefined) {
      unique = false
      break
    }
    if (askedIds.indexOf(exercise.id) >= 0) {
      unique = false
    }
    askedIds.push(exercise.id)
    askedKps.push(exercise.knowledgePointId)
  }
  const covered = distinctPointCount(askedKps)
  results.push({
    name: 'H3 6 道诊断题不重复且覆盖至少 4 个知识点',
    passed: unique && askedIds.length === PLACEMENT_ITEM_COUNT &&
      covered >= PLACEMENT_MIN_DISTINCT_POINTS,
    detail: '题量 ' + askedIds.length + '，覆盖 ' + covered + ' 个知识点'
  })

  // H4：同样输入 + 同样种子 → 同一道题（可复现）
  const repeat = selectPlacementExercise(initial, firstIds, firstKps, 20261207)
  const same = repeat !== undefined && second !== undefined && repeat.id === second.id
  results.push({
    name: 'H4 同输入同种子选出同一道诊断题',
    passed: same,
    detail: same ? '两次一致' : '两次不一致'
  })

  // H5：题库被问完时返回 undefined，而不是死循环
  const allIds: string[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const pool = getExercisesForKnowledgePoint(KNOWLEDGE_POINTS[i].id)
    for (let p = 0; p < pool.length; p++) {
      allIds.push(pool[p].id)
    }
  }
  const exhausted = selectPlacementExercise(initial, allIds, [], 7)
  results.push({
    name: 'H5 题库耗尽时安全返回空',
    passed: exhausted === undefined,
    detail: exhausted === undefined ? '返回 undefined' : '仍选出 ' + exhausted.id
  })

  // H6：掌握度 0.7 的进阶点应匹配难度 3 的题（最近发展区）
  const tuned = makeBaseline([GRAMMAR_PRESENT_CONTINUOUS], [0.7])
  const difficult = selectPlacementExercise(tuned, [], [], 9)
  results.push({
    name: 'H6 掌握度 0.7 时优先选难度 3 的诊断题',
    passed: difficult !== undefined &&
      difficult.knowledgePointId === GRAMMAR_PRESENT_CONTINUOUS &&
      difficult.difficulty === 3,
    detail: difficult === undefined
      ? '未选出题目'
      : difficult.knowledgePointId + ' 难度 ' + difficult.difficulty
  })
}

// I. 期望收益调度（EGS）
function testExpectedGain(results: SelfTestResult[]): void {
  const now = 1765000000000
  const initial = makeInitialStates()
  const plan = planSession(initial, {}, {
    itemCount: 6, seed: 42, now: now, strategy: 'expected-gain'
  })

  results.push({
    name: 'I1 EGS 一次排出 6 道题',
    passed: plan.items.length === 6,
    detail: '实际 ' + plan.items.length + ' 道'
  })

  const ids: string[] = []
  let duplicated = false
  for (let i = 0; i < plan.items.length; i++) {
    const id = plan.items[i].exercise.id
    if (ids.indexOf(id) >= 0) {
      duplicated = true
    }
    ids.push(id)
  }
  results.push({
    name: 'I2 EGS 同一轮不重复出题',
    passed: !duplicated,
    detail: '唯一题目 ' + ids.length + ' / ' + plan.items.length
  })

  const counts: Record<string, number> = {}
  let overLimit = false
  for (let i = 0; i < plan.items.length; i++) {
    const kp = plan.items[i].exercise.knowledgePointId
    counts[kp] = counts[kp] === undefined ? 1 : counts[kp] + 1
    if (counts[kp] > MAX_ITEMS_PER_POINT) {
      overLimit = true
    }
  }
  results.push({
    name: 'I3 EGS 单知识点不超过 4 题',
    passed: !overLimit,
    detail: '最大单点题量 ' + maxCount(counts)
  })

  // 两个弱项 + 两个到期复习：复习题不应超过 2 道
  const reviewStates = makeBaseline(
    [GRAMMAR_THIRD_PERSON, GRAMMAR_PRESENT_CONTINUOUS],
    [0.2, 0.2]
  )
  for (let i = 0; i < reviewStates.length; i++) {
    if (reviewStates[i].knowledgePointId === GRAMMAR_PAST_SIMPLE ||
      reviewStates[i].knowledgePointId === GRAMMAR_PRESENT_PERFECT) {
      reviewStates[i].masteryProbability = 0.9
      reviewStates[i].updatedAt = now - 30 * 86400000
    }
  }
  const reviewPlan = planSession(reviewStates, {}, {
    itemCount: 6, seed: 7, now: now, strategy: 'expected-gain'
  })
  let reviewCount = 0
  for (let i = 0; i < reviewPlan.items.length; i++) {
    if (reviewPlan.items[i].role === 'review') {
      reviewCount++
    }
  }
  results.push({
    name: 'I4 EGS 复习题不超过 2 道（有主攻目标时）',
    passed: reviewCount <= REVIEW_SLOTS_MAX,
    detail: '复习题 ' + reviewCount + ' / 上限 ' + REVIEW_SLOTS_MAX
  })

  const again = planSession(initial, {}, {
    itemCount: 6, seed: 42, now: now, strategy: 'expected-gain'
  })
  let identical = again.items.length === plan.items.length
  if (identical) {
    for (let i = 0; i < plan.items.length; i++) {
      if (again.items[i].exercise.id !== plan.items[i].exercise.id) {
        identical = false
      }
    }
  }
  results.push({
    name: 'I5 EGS 同输入同种子 → 同一份题单',
    passed: identical,
    detail: identical ? '两次一致' : '两次不一致'
  })

  // 多级前置链：完成时被过去时卡住、过去时又被动词基础卡住 → 应补动词基础
  const chainStates = makeBaseline(
    [GRAMMAR_VERB_BASE, GRAMMAR_PAST_SIMPLE, GRAMMAR_PRESENT_PERFECT],
    [0.1, 0.1, 0.1]
  )
  const chainPlan = planSession(chainStates, {}, {
    itemCount: 6, seed: 11, now: now, strategy: 'expected-gain'
  })
  let hasVerb = false
  let hasBlocked = false
  for (let i = 0; i < chainPlan.items.length; i++) {
    const kp = chainPlan.items[i].exercise.knowledgePointId
    if (kp === GRAMMAR_VERB_BASE) {
      hasVerb = true
    }
    if (kp === GRAMMAR_PAST_SIMPLE || kp === GRAMMAR_PRESENT_PERFECT) {
      hasBlocked = true
    }
  }
  results.push({
    name: 'I6 EGS 沿前置链补到最底层，不直接考被卡住的点',
    passed: hasVerb && !hasBlocked,
    detail: '含动词基础=' + hasVerb + '，含被卡点=' + hasBlocked
  })

  results.push({
    name: 'I7 EGS 输出本轮期望增益且为正',
    passed: plan.expectedGain !== undefined && plan.expectedGain > 0,
    detail: plan.expectedGain === undefined
      ? '未输出 expectedGain'
      : '+' + (plan.expectedGain * 100).toFixed(1) + 'pt'
  })
}

function maxCount(counts: Record<string, number>): number {
  let max = 0
  const keys: string[] = Object.keys(counts)
  for (let i = 0; i < keys.length; i++) {
    if (counts[keys[i]] > max) {
      max = counts[keys[i]]
    }
  }
  return max
}

// J. 个性化遗忘（PF）
function testPersonalizedForgetting(results: SelfTestResult[]): void {
  const now = 1765000000000
  const sevenDaysAgo = now - 7 * 86400000
  const tenDaysAgo = now - 10 * 86400000
  const mastery = 0.9

  // J1：半衰期越短，同样放置 7 天后掉落越多
  const fast = decayMastery(GRAMMAR_THIRD_PERSON, mastery, sevenDaysAgo, now, 3)
  const normal = decayMastery(GRAMMAR_THIRD_PERSON, mastery, sevenDaysAgo, now, 7)
  const slow = decayMastery(GRAMMAR_THIRD_PERSON, mastery, sevenDaysAgo, now, 14)
  results.push({
    name: 'J1 半衰期 3/7/14 天的衰减依次变慢',
    passed: fast < normal && normal < slow,
    detail: fast.toFixed(3) + ' / ' + normal.toFixed(3) + ' / ' + slow.toFixed(3)
  })

  // J2：复习间隔按半衰期比例缩放（7 天 → 1/3/7/14 基线）
  results.push({
    name: 'J2 复习间隔随半衰期缩放',
    passed: reviewIntervalDays(0.8, 7) === 7 &&
      reviewIntervalDays(0.8, 14) === 14 &&
      reviewIntervalDays(0.8, 3) === 3,
    detail: 'h=7→' + reviewIntervalDays(0.8, 7) + '，h=14→' +
      reviewIntervalDays(0.8, 14) + '，h=3→' + reviewIntervalDays(0.8, 3)
  })

  // J3：掌握度 0.8、半衰期 14 的知识点，10 天不到期；半衰期 7 天则到期
  const slowState = makeState(GRAMMAR_THIRD_PERSON, 0.8, 5)
  slowState.halfLifeDays = 14
  slowState.updatedAt = tenDaysAgo
  const fastState = makeState(GRAMMAR_THIRD_PERSON, 0.8, 5)
  fastState.halfLifeDays = 7
  fastState.updatedAt = tenDaysAgo
  results.push({
    name: 'J3 个性化半衰期改变"是否到期"',
    passed: !isReviewDue(slowState, now) && isReviewDue(fastState, now),
    detail: 'h=14 到期=' + isReviewDue(slowState, now) +
      '，h=7 到期=' + isReviewDue(fastState, now)
  })

  // J4：旧数据缺失 / 异常半衰期时的兜底与上下界
  const legacy = makeState(GRAMMAR_THIRD_PERSON, 0.5, 1)
  legacy.halfLifeDays = 0
  const huge = makeState(GRAMMAR_THIRD_PERSON, 0.5, 1)
  huge.halfLifeDays = 100
  results.push({
    name: 'J4 半衰期缺失回退 7 天、越界夹到 [3,21]',
    passed: stateHalfLifeDays(legacy) === DECAY_HALF_LIFE_DAYS &&
      stateHalfLifeDays(huge) === MAX_HALF_LIFE_DAYS,
    detail: 'legacy=' + stateHalfLifeDays(legacy) +
      '，huge=' + stateHalfLifeDays(huge)
  })

  // J5：间隔随半衰期单调不减
  const intervals: number[] = []
  for (let h = MIN_HALF_LIFE_DAYS; h <= 30; h += 3) {
    intervals.push(reviewIntervalDays(0.8, h))
  }
  let monotonic = true
  for (let i = 1; i < intervals.length; i++) {
    if (intervals[i] < intervals[i - 1]) {
      monotonic = false
    }
  }
  results.push({
    name: 'J5 复习间隔随半衰期单调不减',
    passed: monotonic,
    detail: 'h=1..30 的间隔：' + intervals.join('/')
  })
}

// K. 复习中心（只排到期复习）
function testReviewQueue(results: SelfTestResult[]): void {
  const now = 1765000000000
  const states = makeBaseline([], [])
  for (let i = 0; i < states.length; i++) {
    if (states[i].knowledgePointId === GRAMMAR_PAST_SIMPLE) {
      states[i].masteryProbability = 0.8
      states[i].attempts = 6
      states[i].updatedAt = now - 30 * 86400000
    }
  }
  const plan = planSession(states, {}, {
    itemCount: 4, seed: 3, now: now, strategy: 'expected-gain', reviewOnly: true
  })
  let allReview = true
  let allPast = true
  for (let i = 0; i < plan.items.length; i++) {
    if (plan.items[i].role !== 'review') {
      allReview = false
    }
    if (plan.items[i].exercise.knowledgePointId !== GRAMMAR_PAST_SIMPLE) {
      allPast = false
    }
  }
  results.push({
    name: 'K1 复习中心只排到期知识点，且角色为 review',
    passed: allReview && allPast && plan.items.length > 0 &&
      plan.items.length <= 4,
    detail: '题量 ' + plan.items.length + '，全部 review=' + allReview +
      '，全部过去时=' + allPast
  })

  const noDue = makeBaseline([], [])
  const emptyPlan = planSession(noDue, {}, {
    itemCount: 4, seed: 3, now: now, strategy: 'expected-gain', reviewOnly: true
  })
  results.push({
    name: 'K2 没有到期知识点时返回空题单',
    passed: emptyPlan.items.length === 0 &&
      emptyPlan.headline.indexOf('暂无到期') >= 0,
    detail: '题量 ' + emptyPlan.items.length + '，标题 "' + emptyPlan.headline + '"'
  })
}

// L. 题目生成与三层校验
function normalizeStemForTest(stem: string): string {
  return stem.toLowerCase().replace(/\s+/g, '')
}

function testGeneration(results: SelfTestResult[]): void {
  const report = getGenerationReport()

  results.push({
    name: 'L1 生成 45 道、通过 30 道、拒绝 15 道',
    passed: report.generated === 45 && report.accepted === 30 &&
      report.rejected === 15,
    detail: '生成 ' + report.generated + ' / 通过 ' + report.accepted +
      ' / 拒绝 ' + report.rejected
  })

  results.push({
    name: 'L2 三类拒绝原因都出现（结构/语法/重复）',
    passed: report.byReason['structure'] === 5 &&
      report.byReason['grammar'] === 5 &&
      report.byReason['duplicate'] === 5,
    detail: '结构 ' + report.byReason['structure'] +
      '，语法 ' + report.byReason['grammar'] +
      '，重复 ' + report.byReason['duplicate']
  })

  let structureOk = true
  let generatedCount = 0
  const normalizedStems: string[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const items = getExercisesForKnowledgePoint(KNOWLEDGE_POINTS[i].id)
    for (let j = 0; j < items.length; j++) {
      const item = items[j]
      normalizedStems.push(normalizeStemForTest(item.stem))
      if (item.id.startsWith('gen-')) {
        generatedCount++
        if (item.options.length !== 4 || item.answerIndex < 0 ||
          item.answerIndex > 3 || item.stem.indexOf('___') < 0) {
          structureOk = false
        }
        const seen: string[] = []
        for (let k = 0; k < item.options.length; k++) {
          if (item.options[k] === '' || seen.indexOf(item.options[k]) >= 0) {
            structureOk = false
          }
          seen.push(item.options[k])
        }
      }
    }
  }
  results.push({
    name: 'L3 通过校验的生成题结构完整（4 选项/答案合法/无重复选项）',
    passed: structureOk && generatedCount === 30,
    detail: '生成题 ' + generatedCount + '，结构全部合法=' + structureOk
  })

  let duplicate = false
  for (let i = 0; i < normalizedStems.length; i++) {
    for (let j = i + 1; j < normalizedStems.length; j++) {
      if (normalizedStems[i] === normalizedStems[j]) {
        duplicate = true
      }
    }
  }
  results.push({
    name: 'L4 题库内没有重复题干（含生成题）',
    passed: !duplicate,
    detail: '检查 ' + normalizedStems.length + ' 道题'
  })

  const first = generateGrammarExercises([], [])
  const second = generateGrammarExercises([], [])
  let deterministic = first.items.length === second.items.length &&
    first.report.generated === second.report.generated &&
    first.report.rejected === second.report.rejected
  if (deterministic) {
    for (let i = 0; i < first.items.length; i++) {
      if (first.items[i].id !== second.items[i].id) {
        deterministic = false
      }
    }
  }
  results.push({
    name: 'L5 同样输入两次生成结果一致（可复现）',
    passed: deterministic,
    detail: '两次通过 ' + first.items.length + ' / ' + second.items.length
  })

  const genPoints: string[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const items = getExercisesForKnowledgePoint(KNOWLEDGE_POINTS[i].id)
    for (let j = 0; j < items.length; j++) {
      if (items[j].id.startsWith('gen-') && genPoints.indexOf(KNOWLEDGE_POINTS[i].id) < 0) {
        genPoints.push(KNOWLEDGE_POINTS[i].id)
      }
    }
  }
  results.push({
    name: 'L6 生成题覆盖全部 5 个语法知识点，题库扩到 100 道',
    passed: genPoints.length === 5 && getExerciseBankSize() >= 100,
    detail: '覆盖 ' + genPoints.length + ' 个语法点，题库 ' + getExerciseBankSize() + ' 道'
  })
}

// M. 错因归类
function wrongIndex(exercise: Exercise): number {
  return (exercise.answerIndex + 1) % exercise.options.length
}

function testErrorDiagnosis(results: SelfTestResult[]): void {
  const vocab = getExercisesForKnowledgePoint(VOCAB_ACADEMIC_CORE)[0]
  const vocabDiagnosis = classifyError(vocab, wrongIndex(vocab), 20000)
  results.push({
    name: 'M1 词汇题答错归为"词义混淆"',
    passed: vocabDiagnosis.cause === 'meaning' &&
      vocabDiagnosis.label === '词义混淆',
    detail: vocabDiagnosis.cause + ' / ' + vocabDiagnosis.label
  })

  const third = getExerciseById('tps-1')
  const thirdDiagnosis = third === undefined
    ? undefined
    : classifyError(third, 0, 20000)
  results.push({
    name: 'M2 三单题选原形归为"主谓一致"',
    passed: thirdDiagnosis !== undefined && thirdDiagnosis.cause === 'agreement',
    detail: thirdDiagnosis === undefined ? '题目不存在' : thirdDiagnosis.cause
  })

  const past = getExerciseById('ps-1')
  const pastDiagnosis = past === undefined ? undefined : classifyError(past, 0, 20000)
  results.push({
    name: 'M3 过去时选原形归为"时态混淆"',
    passed: pastDiagnosis !== undefined && pastDiagnosis.cause === 'tense',
    detail: pastDiagnosis === undefined ? '题目不存在' : pastDiagnosis.cause
  })

  const continuous = getExerciseById('pc-2')
  const continuousDiagnosis = continuous === undefined
    ? undefined
    : classifyError(continuous, 3, 20000)
  results.push({
    name: 'M4 进行时 be 动词用错归为"主谓一致"',
    passed: continuousDiagnosis !== undefined &&
      continuousDiagnosis.cause === 'agreement',
    detail: continuousDiagnosis === undefined
      ? '题目不存在'
      : continuousDiagnosis.cause
  })

  const perfect = getExerciseById('pp-1')
  const perfectDiagnosis = perfect === undefined
    ? undefined
    : classifyError(perfect, 0, 20000)
  results.push({
    name: 'M5 完成时选过去式归为"时态混淆"',
    passed: perfectDiagnosis !== undefined && perfectDiagnosis.cause === 'tense',
    detail: perfectDiagnosis === undefined ? '题目不存在' : perfectDiagnosis.cause
  })

  const fastDiagnosis = classifyError(vocab, wrongIndex(vocab), 1000)
  results.push({
    name: 'M6 秒答错时提示审题（不覆盖认知错因）',
    passed: fastDiagnosis.fast && fastDiagnosis.cause === 'meaning' &&
      fastDiagnosis.detail.indexOf('审题') >= 0,
    detail: 'fast=' + fastDiagnosis.fast + '，cause=' + fastDiagnosis.cause
  })
}

// N. 图谱自动布局
function testGraphLayout(results: SelfTestResult[]): void {
  const layout = layoutKnowledgeGraph(KNOWLEDGE_POINTS)

  results.push({
    name: 'N1 12 个知识点都有坐标，且节点不重叠',
    passed: layout.slots.length === KNOWLEDGE_POINTS.length &&
      !hasOverlap(layout.slots),
    detail: '节点 ' + layout.slots.length + ' / ' + KNOWLEDGE_POINTS.length
  })

  const depthMap: Record<string, number> = {}
  for (let i = 0; i < layout.slots.length; i++) {
    depthMap[layout.slots[i].id] = layout.slots[i].layer
  }
  let edgeOrderOk = true
  for (let i = 0; i < layout.edges.length; i++) {
    const from = depthMap[layout.edges[i].fromId]
    const to = depthMap[layout.edges[i].toId]
    if (from === undefined || to === undefined || from >= to) {
      edgeOrderOk = false
    }
  }
  results.push({
    name: 'N2 所有前置边都从浅层指向深层',
    passed: edgeOrderOk,
    detail: '边 ' + layout.edges.length + ' 条'
  })

  let allPrereqCovered = true
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point = KNOWLEDGE_POINTS[i]
    for (let p = 0; p < point.prerequisiteIds.length; p++) {
      let found = false
      for (let e = 0; e < layout.edges.length; e++) {
        if (layout.edges[e].fromId === point.prerequisiteIds[p] &&
          layout.edges[e].toId === point.id) {
          found = true
        }
      }
      if (!found) {
        allPrereqCovered = false
      }
    }
  }
  results.push({
    name: 'N3 每个前置关系都有一条边',
    passed: allPrereqCovered,
    detail: '检查 ' + KNOWLEDGE_POINTS.length + ' 个知识点'
  })

  const again = layoutKnowledgeGraph(KNOWLEDGE_POINTS)
  let deterministic = again.width === layout.width &&
    again.height === layout.height &&
    again.slots.length === layout.slots.length
  if (deterministic) {
    for (let i = 0; i < layout.slots.length; i++) {
      if (again.slots[i].id !== layout.slots[i].id ||
        again.slots[i].x !== layout.slots[i].x ||
        again.slots[i].y !== layout.slots[i].y) {
        deterministic = false
      }
    }
  }
  results.push({
    name: 'N4 同输入两次布局完全一致',
    passed: deterministic,
    detail: '画布 ' + layout.width + '×' + layout.height
  })

  let inBounds = true
  for (let i = 0; i < layout.slots.length; i++) {
    const slot = layout.slots[i]
    if (slot.x < 0 || slot.y < 0 ||
      slot.x + 76 > layout.width || slot.y + 50 > layout.height) {
      inBounds = false
    }
  }
  results.push({
    name: 'N5 自动分层：至少 4 层，节点都在画布内',
    passed: inBounds && layout.layers >= 4 && layout.maxLayerCount >= 4,
    detail: layout.layers + ' 层，最宽层 ' + layout.maxLayerCount +
      ' 个节点，画布 ' + layout.width + '×' + layout.height
  })
}

function hasOverlap(slots: GraphSlot[]): boolean {
  for (let i = 0; i < slots.length; i++) {
    for (let j = i + 1; j < slots.length; j++) {
      if (Math.abs(slots[i].x - slots[j].x) < 76 &&
        Math.abs(slots[i].y - slots[j].y) < 50) {
        return true
      }
    }
  }
  return false
}

// P. 词汇分层：词级 → 主题聚合
function testVocabularyHierarchy(results: SelfTestResult[]): void {
  const prior = 0.2
  const empty = aggregateVocabularyMastery([], prior)
  results.push({
    name: 'P1 没有已见单词时，主题掌握度退化为先验',
    passed: Math.abs(empty - prior) < 0.0001,
    detail: empty.toFixed(3)
  })

  const one = aggregateVocabularyMastery([0.8], prior)
  results.push({
    name: 'P2 只背会一个词，主题掌握度仍被未词先验压低',
    passed: one > prior && one < 0.8 && Math.abs(one - 0.22) < 0.0001,
    detail: one.toFixed(3)
  })

  const two = aggregateVocabularyMastery([0.8, 0.8], prior)
  results.push({
    name: 'P3 已见词越多，聚合掌握度单调上升',
    passed: two > one && two < 0.8,
    detail: one.toFixed(3) + ' → ' + two.toFixed(3)
  })

  const smallTopic = aggregateVocabularyMastery([0.8], prior, 2)
  results.push({
    name: 'P4 总词数参与聚合：2 个词的专题不被 30 词先验稀释',
    passed: Math.abs(smallTopic - 0.5) < 0.0001,
    detail: smallTopic.toFixed(3)
  })
}

// Q. 每周计划
function testWeeklyPlan(results: SelfTestResult[]): void {
  const now = 1765000000000
  const reports = diagnoseWeaknesses(makeInitialStates(), now)
  const plan = buildWeeklyPlan(reports, 2)

  results.push({
    name: 'Q1 每周计划固定 7 天，每天 2 个槽位',
    passed: plan.days.length === 7 && plan.totalSlots === 14 &&
      plan.days[0].knowledgePointIds.length === 2,
    detail: plan.days.length + ' 天 / ' + plan.totalSlots + ' 槽位'
  })

  let todayCount = 0
  for (let i = 0; i < plan.days.length; i++) {
    if (plan.days[i].isToday) {
      todayCount++
    }
  }
  results.push({
    name: 'Q2 只有一天被标记为今天',
    passed: todayCount === 1 && plan.days[2].isToday,
    detail: 'today 标记 ' + todayCount + ' 个'
  })

  const again = buildWeeklyPlan(reports, 2)
  let deterministic = again.days.length === plan.days.length
  if (deterministic) {
    for (let i = 0; i < plan.days.length; i++) {
      if (again.days[i].knowledgePointIds.join(',') !==
        plan.days[i].knowledgePointIds.join(',')) {
        deterministic = false
      }
    }
  }
  results.push({
    name: 'Q3 同输入两次生成同一份周计划',
    passed: deterministic,
    detail: '7 天逐日比对'
  })

  const covered: Record<string, boolean> = {}
  for (let i = 0; i < plan.days.length; i++) {
    for (let k = 0; k < plan.days[i].knowledgePointIds.length; k++) {
      covered[plan.days[i].knowledgePointIds[k]] = true
    }
  }
  const coveredCount = Object.keys(covered).length
  let noDuplicateInDay = true
  for (let d = 0; d < plan.days.length; d++) {
    if (plan.days[d].knowledgePointIds.length === 2 &&
      plan.days[d].knowledgePointIds[0] === plan.days[d].knowledgePointIds[1]) {
      noDuplicateInDay = false
    }
  }
  results.push({
    name: 'Q4 前置替换后覆盖可执行点，且每天不重复',
    passed: coveredCount >= 5 && noDuplicateInDay,
    detail: '覆盖 ' + coveredCount + ' 个可执行点'
  })

  const maintenance = buildWeeklyPlan(
    diagnoseWeaknesses(makeBaseline([], []), now), 0
  )
  results.push({
    name: 'Q5 全部达标时进入"保持"周计划',
    passed: maintenance.summary.indexOf('保持') >= 0,
    detail: maintenance.summary
  })
}

// R. 复习紧急度
function testReviewPriority(results: SelfTestResult[]): void {
  results.push({
    name: 'R1 逾期 3 天以上标紧急，1~2 天标尽快，当天标今天',
    passed: reviewUrgency(5) === 'critical' && reviewUrgency(1) === 'soon' &&
      reviewUrgency(0) === 'today',
    detail: reviewUrgency(5) + ' / ' + reviewUrgency(1) + ' / ' + reviewUrgency(0)
  })

  results.push({
    name: 'R2 紧急度标签与颜色映射完整',
    passed: reviewUrgencyLabel('critical') === '紧急' &&
      reviewUrgencyLabel('soon') === '尽快' &&
      reviewUrgencyLabel('today') === '今天',
    detail: reviewUrgencyLabel('critical') + ' / ' +
      reviewUrgencyLabel('soon') + ' / ' + reviewUrgencyLabel('today')
  })

  results.push({
    name: 'R3 按逾期排序：逾期更久的排在前面',
    passed: compareReviewPriority(5, 0.5, 1, 0.3, 'overdue') < 0 &&
      compareReviewPriority(1, 0.3, 5, 0.5, 'overdue') > 0,
    detail: 'overdue 降序'
  })

  results.push({
    name: 'R4 按掌握度排序：掌握度更低的排在前面',
    passed: compareReviewPriority(1, 0.2, 5, 0.6, 'mastery') < 0 &&
      compareReviewPriority(5, 0.6, 1, 0.2, 'mastery') > 0,
    detail: 'mastery 升序'
  })
}

// S. 长难句解析
function testLongSentence(results: SelfTestResult[]): void {
  const adverbial = parseLongSentence(
    'Although he was tired, he finished the report.'
  )
  results.push({
    name: 'S1 让步从句：拆出主句与让步状语从句',
    passed: adverbial.mainClause.indexOf('he finished the report') >= 0 &&
      adverbial.subject === 'he' &&
      adverbial.predicate === 'finished' &&
      adverbial.parts.length === 1 &&
      adverbial.parts[0].role === '让步状语从句',
    detail: adverbial.subject + ' + ' + adverbial.predicate + ' + ' +
      adverbial.object
  })

  const nonFinite = parseLongSentence(
    'To pass the exam, she studies every day.'
  )
  results.push({
    name: 'S2 不定式：识别目的状语，不把它当主句',
    passed: nonFinite.mainClause.indexOf('she studies') >= 0 &&
      nonFinite.parts.length === 1 &&
      nonFinite.parts[0].role === '不定式',
    detail: nonFinite.parts.length > 0 ? nonFinite.parts[0].role : '无'
  })

  const relative = parseLongSentence(
    'The book that I bought yesterday is interesting.'
  )
  results.push({
    name: 'S3 定语从句：主干 The book is interesting',
    passed: relative.subject === 'The book' &&
      relative.predicate === 'is' &&
      relative.parts.length === 1 &&
      relative.parts[0].role === '定语从句',
    detail: relative.subject + ' + ' + relative.predicate + ' + ' +
      relative.object
  })

  const nounClause = parseLongSentence(
    'What he said surprised everyone.'
  )
  results.push({
    name: 'S4 名词性从句：主语是 What he said',
    passed: nounClause.subject === 'What he said' &&
      nounClause.predicate === 'surprised' &&
      nounClause.parts.length === 1 &&
      nounClause.parts[0].role === '名词性从句',
    detail: nounClause.subject + ' + ' + nounClause.predicate
  })

  const empty = parseLongSentence('   ')
  results.push({
    name: 'S5 空输入不崩溃，返回提示',
    passed: empty.original === '' && empty.hints.length > 0,
    detail: empty.hints[0]
  })

  const prep = parseLongSentence(
    'Although he was tired, he finished the report before midnight.'
  )
  let prepPart = false
  for (let i = 0; i < prep.parts.length; i++) {
    if (prep.parts[i].role === '介词短语') {
      prepPart = true
    }
  }
  results.push({
    name: 'S6 宾语后的介词短语单独拆出',
    passed: prep.object === 'the report' && prepPart,
    detail: '宾语=' + prep.object + '，介词短语=' + prepPart
  })
}

// C. 弱项诊断
function testDiagnosis(results: SelfTestResult[]): void {
  // 三单很弱，但它的前置"动词基础"更弱
  const states = makeBaseline(
    [GRAMMAR_VERB_BASE, GRAMMAR_THIRD_PERSON],
    [0.10, 0.15]
  )
  const reports = diagnoseWeaknesses(states, Date.now())

  results.push({
    name: 'C1 最优先知识点是"动词基础"而不是"三单"',
    passed: reports[0].knowledgePointId === GRAMMAR_VERB_BASE,
    detail: '实际第一名：' + reports[0].name + '（' + reports[0].priority.toFixed(3) + '）'
  })

  let thirdReport: WeaknessReport | undefined = undefined
  for (let i = 0; i < reports.length; i++) {
    if (reports[i].knowledgePointId === GRAMMAR_THIRD_PERSON) {
      thirdReport = reports[i]
    }
  }
  const blocked = thirdReport !== undefined &&
    thirdReport.blockingPrerequisiteId === GRAMMAR_VERB_BASE &&
    thirdReport.readiness < 1
  results.push({
    name: 'C2 前置未达标的三单被标记为 blocked 并降低就绪度',
    passed: blocked,
    detail: thirdReport === undefined
      ? '未找到三单报告'
      : 'blocking=' + thirdReport.blockingPrerequisiteId +
        ' readiness=' + thirdReport.readiness.toFixed(2)
  })

  results.push({
    name: 'C3 诊断结果按优先级严格降序',
    passed: isDescending(reports),
    detail: '首项 ' + reports[0].priority.toFixed(3) +
      ' / 末项 ' + reports[reports.length - 1].priority.toFixed(3)
  })

  // 全部达标时，优先级应全部接近 0
  const allGood = makeBaseline([], [])
  const goodReports = diagnoseWeaknesses(allGood, Date.now())
  let allZeroGap = true
  for (let i = 0; i < goodReports.length; i++) {
    if (goodReports[i].gap > 0.001) {
      allZeroGap = false
    }
  }
  results.push({
    name: 'C4 全部掌握度达标时缺口全部为 0',
    passed: allZeroGap,
    detail: '检查 ' + goodReports.length + ' 个知识点'
  })
}

function isDescending(reports: WeaknessReport[]): boolean {
  for (let i = 1; i < reports.length; i++) {
    if (reports[i].priority > reports[i - 1].priority + 0.0001) {
      return false
    }
  }
  return true
}

// D. 题目调度
function testScheduling(results: SelfTestResult[]): void {
  const states = makeBaseline(
    [GRAMMAR_VERB_BASE, GRAMMAR_THIRD_PERSON],
    [0.49, 0.10]
  )
  const fixedNow = 1765000000000
  const plan: PracticePlan = planSession(states, {}, { itemCount: 6, seed: 42, now: fixedNow })

  results.push({
    name: 'D1 一次练习恰好 6 道题',
    passed: plan.items.length === 6,
    detail: '实际 ' + plan.items.length + ' 道'
  })

  const ids: string[] = []
  let duplicated = false
  for (let i = 0; i < plan.items.length; i++) {
    const id = plan.items[i].exercise.id
    if (ids.indexOf(id) >= 0) {
      duplicated = true
    }
    ids.push(id)
  }
  results.push({
    name: 'D2 同一轮不重复出题',
    passed: !duplicated,
    detail: '唯一题目 ' + ids.length + ' / ' + plan.items.length
  })

  // 三单被"动词基础"卡住：本轮不应直接考三单，而应先补前置
  let hasThirdPersonItem = false
  for (let i = 0; i < plan.items.length; i++) {
    if (plan.items[i].exercise.knowledgePointId === GRAMMAR_THIRD_PERSON) {
      hasThirdPersonItem = true
    }
  }
  const headlineSaysPrerequisite = plan.headline.indexOf('先补') >= 0
  results.push({
    name: 'D3 前置未就绪的知识点本轮不直接出题，改为补前置',
    passed: !hasThirdPersonItem && headlineSaysPrerequisite,
    detail: '三单题=' + hasThirdPersonItem + ' 标题="' + plan.headline + '"'
  })

  const planAgain: PracticePlan = planSession(states, {}, { itemCount: 6, seed: 42, now: fixedNow })
  let identical = planAgain.items.length === plan.items.length
  if (identical) {
    for (let i = 0; i < plan.items.length; i++) {
      if (planAgain.items[i].exercise.id !== plan.items[i].exercise.id) {
        identical = false
      }
    }
  }
  results.push({
    name: 'D4 相同输入 + 相同随机种子 → 完全相同的题单（可复现）',
    passed: identical,
    detail: identical ? '两次结果一致' : '两次结果不一致'
  })

  // 低掌握度匹配简单题
  const lowStates = makeBaseline([VOCAB_ACADEMIC_CORE], [0.12])
  const lowPlan = planSession(lowStates, {}, { itemCount: 4, seed: 7, now: fixedNow })
  let allEasy = true
  for (let i = 0; i < lowPlan.items.length; i++) {
    if (lowPlan.items[i].exercise.knowledgePointId === VOCAB_ACADEMIC_CORE &&
      lowPlan.items[i].exercise.difficulty > 2) {
      allEasy = false
    }
  }
  results.push({
    name: 'D5 词汇掌握度 12% 时只排难度 1~2 的题（最近发展区）',
    passed: allEasy && lowPlan.items.length > 0,
    detail: '题量 ' + lowPlan.items.length
  })

  results.push({
    name: 'D6 难度映射阈值正确（0.4 / 0.65）',
    passed: masteryToDifficulty(0.39) === 1 && masteryToDifficulty(0.4) === 2 &&
      masteryToDifficulty(0.64) === 2 && masteryToDifficulty(0.65) === 3,
    detail: '0.39→' + masteryToDifficulty(0.39) + ' 0.4→' + masteryToDifficulty(0.4) +
      ' 0.65→' + masteryToDifficulty(0.65)
  })

  // 所有知识点都达标 → 维护模式，仍有题可练
  const maintPlan = planSession(makeBaseline([], []), {}, { itemCount: 6, seed: 3, now: fixedNow })
  results.push({
    name: 'D7 全部达标时进入"间隔复习"维护模式且仍有题',
    passed: maintPlan.isMaintenance && maintPlan.items.length > 0,
    detail: '维护模式=' + maintPlan.isMaintenance + ' 题量=' + maintPlan.items.length
  })

  // 曝光去重：把某知识点前 3 题标记为做过，新一轮不应首先重复它们
  const firstKp = plan.items.length > 0 ? plan.items[0].exercise.knowledgePointId : ''
  results.push({
    name: 'D8 题单覆盖至少 2 个知识点（不是单点刷题）',
    passed: plan.focusKnowledgePointIds.length >= 2,
    detail: '覆盖 ' + plan.focusKnowledgePointIds.length + ' 个知识点，首个 ' + firstKp
  })

  results.push({
    name: 'D9 生成的题单每道题都有可读的解析',
    passed: allExplained(plan),
    detail: '解析完整率 ' + explainedRate(plan)
  })

  // 题库厚度：每个知识点至少 8 道题，否则调度几轮就会不断复用旧题
  const thinPoints: string[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const kpId = KNOWLEDGE_POINTS[i].id
    const count = getExercisesForKnowledgePoint(kpId).length
    if (count < 8) {
      thinPoints.push(kpId + '(' + count + ')')
    }
  }
  results.push({
    name: 'D10 每个知识点题库至少 8 道题',
    passed: thinPoints.length === 0,
    detail: thinPoints.length === 0
      ? '题库厚度达标'
      : '偏薄：' + thinPoints.join('、')
  })

  // 语法专项：领域过滤后不应混入词汇题。
  // 这里让"动词基础"就绪、另两个语法点薄弱，避免冷启动时所有高阶点都被前置卡住、
  // 题量被"单点上限 4 题"截断（那是前置策略的正确行为，不是过滤失效）。
  const grammarStates = makeBaseline(
    [GRAMMAR_THIRD_PERSON, GRAMMAR_PRESENT_CONTINUOUS],
    [0.2, 0.2]
  )
  const grammarPlan = planSession(grammarStates, {}, {
    itemCount: 5, seed: 5, now: fixedNow, domain: 'grammar'
  })
  let allGrammar = true
  for (let i = 0; i < grammarPlan.items.length; i++) {
    if (!grammarPlan.items[i].exercise.knowledgePointId.startsWith('grammar-')) {
      allGrammar = false
    }
  }
  results.push({
    name: 'D11 语法专项只排语法题，不混入词汇',
    passed: allGrammar && grammarPlan.items.length === 5,
    detail: '题量 ' + grammarPlan.items.length + '，全部语法=' + allGrammar
  })
}

// E. 遗忘衰减与间隔复习
function testMemoryModel(results: SelfTestResult[]): void {
  const now = 1765000000000
  const sevenDaysAgo = now - 7 * 86400000

  // E1：三单初始掌握度 0.2，练到 0.8 后放置 7 天，应回落到两者中点 0.5
  const decayed = decayMastery(GRAMMAR_THIRD_PERSON, 0.8, sevenDaysAgo, now)
  results.push({
    name: 'E1 隔 7 天掌握度向初始值回落一半（0.8 → 0.5）',
    passed: approx(decayed, 0.5, 0.01),
    detail: '实际 ' + decayed.toFixed(3)
  })

  // E2：刚作答完不衰减
  const fresh = decayMastery(GRAMMAR_THIRD_PERSON, 0.8, now, now)
  results.push({
    name: 'E2 刚作答完不衰减',
    passed: approx(fresh, 0.8, 0.0001),
    detail: '实际 ' + fresh.toFixed(3)
  })

  // E3：从未作答（updatedAt=0）既不衰减，也不判定为到期
  const never = decayMastery(GRAMMAR_THIRD_PERSON, 0.8, 0, now)
  const neverState = makeState(GRAMMAR_THIRD_PERSON, 0.8, 0)
  results.push({
    name: 'E3 从未作答的状态不衰减、也不判为到期',
    passed: approx(never, 0.8, 0.0001) && !isReviewDue(neverState, now),
    detail: 'decay=' + never.toFixed(3) + ' due=' + isReviewDue(neverState, now)
  })

  // E4：复习间隔随掌握度增长
  results.push({
    name: 'E4 复习间隔随掌握度增长（1/3/7/14 天）',
    passed: reviewIntervalDays(0.4) === 1 && reviewIntervalDays(0.6) === 3 &&
      reviewIntervalDays(0.8) === 7 && reviewIntervalDays(0.95) === 14,
    detail: reviewIntervalDays(0.4) + '/' + reviewIntervalDays(0.6) + '/' +
      reviewIntervalDays(0.8) + '/' + reviewIntervalDays(0.95)
  })

  // E5：掌握度 0.9 的知识点，隔 15 天到期、隔 3 天不到期
  const old = makeState(GRAMMAR_THIRD_PERSON, 0.9, 6)
  old.updatedAt = now - 15 * 86400000
  const young = makeState(GRAMMAR_THIRD_PERSON, 0.9, 6)
  young.updatedAt = now - 3 * 86400000
  results.push({
    name: 'E5 掌握度 0.9 时 15 天到期、3 天不到期',
    passed: isReviewDue(old, now) && !isReviewDue(young, now),
    detail: '15天=' + isReviewDue(old, now) + '，3天=' + isReviewDue(young, now)
  })

  // E6：到期知识点应以「间隔复习」身份进入题单，且不与主攻目标混同
  const states = makeBaseline([GRAMMAR_THIRD_PERSON], [0.35])
  for (let i = 0; i < states.length; i++) {
    if (states[i].knowledgePointId === GRAMMAR_PRESENT_CONTINUOUS) {
      states[i].masteryProbability = 0.9
      states[i].updatedAt = now - 20 * 86400000
    }
  }
  const plan = planSession(states, {}, { itemCount: 6, seed: 11, now: now })
  let reviewItems = 0
  let reviewKp = ''
  for (let i = 0; i < plan.items.length; i++) {
    if (plan.items[i].role === 'review') {
      reviewItems++
      reviewKp = plan.items[i].exercise.knowledgePointId
    }
  }
  results.push({
    name: 'E6 到期知识点以「间隔复习」身份进入题单',
    passed: reviewItems >= 1 && reviewKp === GRAMMAR_PRESENT_CONTINUOUS,
    detail: '复习题 ' + reviewItems + ' 道，来源 ' + reviewKp
  })

  // E7 回归：三个目标 + 前置替换时，主攻知识点的配额不能被吞掉。
  // 修复前 counts 数组缺项会让配额变成 NaN，选题直接返回 0 道、整轮退化成补充题。
  const mergeStates = makeBaseline(
    [GRAMMAR_VERB_BASE, VOCAB_ACADEMIC_CORE, GRAMMAR_PAST_SIMPLE],
    [0.42, 0.53, 0.15]
  )
  const mergePlan = planSession(mergeStates, {}, { itemCount: 6, seed: 21, now: now })
  let verbTargetCount = 0
  for (let i = 0; i < mergePlan.items.length; i++) {
    if (mergePlan.items[i].exercise.knowledgePointId === GRAMMAR_VERB_BASE &&
      mergePlan.items[i].role === 'target') {
      verbTargetCount++
    }
  }
  results.push({
    name: 'E7 前置替换不会吞掉目标知识点的配额',
    passed: verbTargetCount >= 1 && mergePlan.items.length === 6,
    detail: '动词基础目标题 ' + verbTargetCount + ' 道，总题量 ' + mergePlan.items.length
  })
}

// F. 错题本排序
function testWrongBook(results: SelfTestResult[]): void {
  const now = 1765000000000
  const records: WrongRecord[] = [
    {
      exerciseId: 'a', knowledgePointId: 'grammar-third-person-singular',
      wrongCount: 1, lastWrongAt: now - 1000, lastSelectedIndex: 1
    },
    {
      exerciseId: 'b', knowledgePointId: 'grammar-third-person-singular',
      wrongCount: 3, lastWrongAt: now - 5000, lastSelectedIndex: 2
    },
    {
      exerciseId: 'c', knowledgePointId: 'grammar-past-simple',
      wrongCount: 3, lastWrongAt: now - 1000, lastSelectedIndex: 0
    },
    {
      exerciseId: 'd', knowledgePointId: 'grammar-past-simple',
      wrongCount: 2, lastWrongAt: now, lastSelectedIndex: 3
    }
  ]

  const ranked = rankWrongCandidates(records, 3)
  // 期望顺序：c（错 3 次且最近）→ b（错 3 次但更早）→ d（错 2 次）
  const orderOk = ranked.length === 3 && ranked[0].exerciseId === 'c' &&
    ranked[1].exerciseId === 'b' && ranked[2].exerciseId === 'd'
  results.push({
    name: 'F1 错题按「错误次数 → 最近出错时间」排序',
    passed: orderOk,
    detail: '顺序 ' + ranked.map((r) => r.exerciseId).join(' → ')
  })

  const limited = rankWrongCandidates(records, 2)
  results.push({
    name: 'F2 错题重做有题量上限',
    passed: limited.length === 2 && limited[0].exerciseId === 'c',
    detail: '取 2 道：' + limited.map((r) => r.exerciseId).join(' → ')
  })

  const empty = rankWrongCandidates([], 5)
  results.push({
    name: 'F3 空错题本返回空列表且不报错',
    passed: empty.length === 0,
    detail: '长度 ' + empty.length
  })
}

function allExplained(plan: PracticePlan): boolean {  for (let i = 0; i < plan.items.length; i++) {
    if (plan.items[i].exercise.explanation.length < 8) {
      return false
    }
  }
  return true
}

function explainedRate(plan: PracticePlan): string {
  let ok = 0
  for (let i = 0; i < plan.items.length; i++) {
    if (plan.items[i].exercise.explanation.length >= 8) {
      ok++
    }
  }
  return plan.items.length === 0 ? '0%' : (ok / plan.items.length * 100).toFixed(0) + '%'
}

/**
 * 执行全部自检，返回结构化结果并打印到控制台。
 */
export function runSelfTests(): SelfTestReport {
  const results: SelfTestResult[] = []

  testBKTMath(results)
  testBKTBehavior(results)
  testEvidenceFusion(results)
  testDiagnosis(results)
  testPlacement(results)
  testScheduling(results)
  testExpectedGain(results)
  testPersonalizedForgetting(results)
  testReviewQueue(results)
  testGeneration(results)
  testErrorDiagnosis(results)
  testGraphLayout(results)
  testVocabularyHierarchy(results)
  testWeeklyPlan(results)
  testReviewPriority(results)
  testLongSentence(results)
  testMemoryModel(results)
  testWrongBook(results)

  let passed = 0
  for (let i = 0; i < results.length; i++) {
    if (results[i].passed) {
      passed++
    }
  }

  console.info('================ 知跃 AI 算法自检 ================')
  for (let i = 0; i < results.length; i++) {
    const item = results[i]
    console.info((item.passed ? '[PASS] ' : '[FAIL] ') + item.name + '  → ' + item.detail)
  }
  console.info('-----------------------------------------------')
  console.info('合计 ' + results.length + ' 项，通过 ' + passed +
    ' 项，失败 ' + (results.length - passed) + ' 项')
  console.info('===============================================')

  return {
    total: results.length,
    passed: passed,
    failed: results.length - passed,
    results: results
  }
}

// 供页面展示的一句话结论
export function summaryLine(report: SelfTestReport): string {
  return '算法自检：' + report.passed + ' / ' + report.total + ' 通过'
}
