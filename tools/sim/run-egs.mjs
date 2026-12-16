/**
 * 知跃 AI - EGS vs 配额启发式对照实验
 *
 * 问题：把"按 50%/30% 分题量"换成"按期望掌握度增益逐题选"，
 * 在同样的题量、同一套 BKT 估计器、同一批模拟学习者上，是否真的更好？
 *
 * 两种策略：
 *   C 配额启发式（现有）：诊断前 3 个知识点 → 50%/30%/均分 → 前置替换 → 难度匹配
 *   D EGS（本实验）：对每道候选题算 E[Δ掌握度] → 逐题选最大 → 单点≤4 / 复习≤2 / 不重复 / 前置门控
 *
 * 指标：最终平均真实掌握度、薄弱点数量、目标达成率、题目重复率、知识点覆盖率。
 * 统计：同一学习者配对；3 个随机种子 × 60 人；bootstrap 1000 次给 95% CI。
 *
 * 用法：node tools/sim/run-egs.mjs
 */

import { loadProjectModules } from './load-arkts.mjs'

const { bkt, scheduler, catalog, bank } = await loadProjectModules()

const LEARNERS = 60
const SEEDS = [20261206, 20261207, 20261208]
const ROUNDS = 6
const ITEMS_PER_ROUND = 6
const TARGET = 0.85
const WEAK_LINE = 0.5
const MODEL_THRESHOLD = 0.5
const BASE_TIME = 1765000000000
const DAY = 86400000
const BOOTSTRAP_ROUNDS = 1000
const SEED_FOR_CI = 999331

const KPS = catalog.getAllKnowledgePointIds()
const ALL_EXERCISES = []
for (const kpId of KPS) {
  for (const exercise of bank.getExercisesForKnowledgePoint(kpId)) {
    ALL_EXERCISES.push(exercise)
  }
}

function makeRng(seed) {
  let state = seed >>> 0
  return () => {
    state = (state * 1664525 + 1013904223) >>> 0
    return state / 4294967296
  }
}

function clamp(value, low, high) {
  return Math.max(low, Math.min(high, value))
}

function stateOf(learner, kpId) {
  return learner.states.find((s) => s.knowledgePointId === kpId)
}

function makeLearner(rng, profile) {
  const truth = {}
  for (const id of KPS) {
    truth[id] = 0.12 + rng() * 0.33
  }
  // "有基础"画像：动词基础已经会，其余仍待补。
  // 用来观察 EGS 在"高阶知识点已解锁"时是否还能合理分配题量。
  if (profile === 'ready') {
    truth['grammar-verb-base'] = 0.55 + rng() * 0.20
  }
  return {
    truth,
    gating: true,
    states: KPS.map((id) => bkt.createInitialBKTState(id)),
    exposures: {},
    seen: [],
    seenKps: []
  }
}

// 前置未达标时学习效率打折（只在"更接近真实"的场景二启用）
function learningFactor(learner, kpId) {
  if (!learner.gating) {
    return 1
  }
  const point = catalog.getKnowledgePointById(kpId)
  if (point === undefined || point.prerequisiteIds.length === 0) {
    return 1
  }
  let readiness = 1
  for (const preId of point.prerequisiteIds) {
    readiness = Math.min(readiness, clamp(learner.truth[preId] / MODEL_THRESHOLD, 0, 1))
  }
  return 0.35 + 0.65 * readiness
}

function choosePlan(learner, strategy, round, seed) {
  const now = BASE_TIME + round * DAY
  return scheduler.planSession(learner.states, learner.exposures, {
    itemCount: ITEMS_PER_ROUND,
    seed: seed + round * 1000,
    now: now,
    strategy: strategy
  })
}

function runStrategy(strategy, profile, seed) {
  const rng = makeRng(seed)
  const learners = []
  for (let i = 0; i < LEARNERS; i++) {
    learners.push(makeLearner(rng, profile))
  }

  for (let round = 0; round < ROUNDS; round++) {
    for (let i = 0; i < learners.length; i++) {
      const learner = learners[i]
      const plan = choosePlan(learner, strategy, round, seed + i * 7919)
      for (const item of plan.items) {
        const kp = item.exercise.knowledgePointId
        const p = clamp(learner.truth[kp], 0.05, 0.95)
        const correct = rng() < p

        learner.truth[kp] = clamp(
          learner.truth[kp] +
            (1 - learner.truth[kp]) * (correct ? 0.20 : 0.05) * learningFactor(learner, kp),
          0, 1
        )

        const state = stateOf(learner, kp)
        state.masteryProbability = bkt.updateBKT(
          state.masteryProbability, correct, bkt.getBKTParameters(kp)
        )
        state.attempts += 1
        if (correct) state.correctCount += 1
        state.updatedAt = BASE_TIME + round * DAY

        learner.exposures[item.exercise.id] = {
          exerciseId: item.exercise.id,
          knowledgePointId: kp,
          timesSeen: learner.exposures[item.exercise.id] === undefined
            ? 1
            : learner.exposures[item.exercise.id].timesSeen + 1,
          lastSeenAt: BASE_TIME + round * DAY,
          lastCorrect: correct
        }
        learner.seen.push(item.exercise.id)
        learner.seenKps.push(kp)
      }
    }
  }

  return learners.map((learner) => {
    let sum = 0
    let weak = 0
    let mastered = 0
    for (const id of KPS) {
      const value = learner.truth[id]
      sum += value
      if (value < WEAK_LINE) weak++
      if (value >= TARGET) mastered++
    }
    const unique = new Set(learner.seen)
    const uniqueKps = new Set(learner.seenKps)
    return {
      mastery: sum / KPS.length,
      weak: weak,
      attainment: mastered / KPS.length,
      repetition: learner.seen.length === 0
        ? 0
        : 1 - unique.size / learner.seen.length,
      coverage: uniqueKps.size / KPS.length
    }
  })
}

function mean(values) {
  let sum = 0
  for (let i = 0; i < values.length; i++) sum += values[i]
  return sum / values.length
}

function pairedBootstrap(diffs, rng) {
  const samples = []
  for (let b = 0; b < BOOTSTRAP_ROUNDS; b++) {
    let sum = 0
    for (let i = 0; i < diffs.length; i++) {
      sum += diffs[Math.floor(rng() * diffs.length)]
    }
    samples.push(sum / diffs.length)
  }
  samples.sort((a, b) => a - b)
  return {
    low: samples[Math.floor(0.025 * samples.length)],
    high: samples[Math.floor(0.975 * samples.length)]
  }
}

function pct(value) {
  return (value * 100).toFixed(1) + '%'
}

function pt(value) {
  return (value * 100).toFixed(1) + 'pt'
}

function signedPt(value) {
  return (value <= 0 ? '−' : '+') + Math.abs(value * 100).toFixed(1) + 'pt'
}

function collect(strategy, profile) {
  const rows = []
  for (const seed of SEEDS) {
    rows.push(...runStrategy(strategy, profile, seed))
  }
  return rows
}

function summarize(rows, key) {
  return mean(rows.map((row) => row[key]))
}

const PROFILES = [
  { key: 'cold', title: '画像一：冷启动（6 个知识点都弱）' },
  { key: 'ready', title: '画像二：有基础（动词基础已会，其余待补）' }
]

console.log('')
console.log('================ 知跃 AI · EGS vs 配额启发式 ================')
console.log(`设置：${LEARNERS} 人 × ${SEEDS.length} 个种子 × ${ROUNDS} 轮 × ${ITEMS_PER_ROUND} 题`)
console.log(`策略：C 配额启发式（50%/30%/均分） vs D EGS（期望掌握度增益最大）`)
console.log(`指标：最终真实掌握度 / 薄弱点数 / 目标达成率 / 重复率 / 覆盖率`)
console.log('')

const summary = {}

for (const profile of PROFILES) {
  const quota = collect('quota', profile.key)
  const egs = collect('expected-gain', profile.key)

  const diffsMastery = egs.map((row, i) => row.mastery - quota[i].mastery)
  const diffsWeak = egs.map((row, i) => row.weak - quota[i].weak)
  const ciSeed = SEED_FOR_CI + (profile.key === 'ready' ? 1 : 0)
  const ciMastery = pairedBootstrap(diffsMastery, makeRng(ciSeed))
  const ciWeak = pairedBootstrap(diffsWeak, makeRng(ciSeed + 100))

  console.log('---------------------------------------------------------------')
  console.log(profile.title)
  console.log('')
  console.log('  策略              平均掌握度   薄弱点/6   目标达成率   重复率   覆盖率')
  console.log(
    `  C 配额启发式      ${pct(summarize(quota, 'mastery')).padEnd(11)}` +
    `${summarize(quota, 'weak').toFixed(2).padEnd(11)}` +
    `${pct(summarize(quota, 'attainment')).padEnd(12)}` +
    `${pct(summarize(quota, 'repetition')).padEnd(9)}` +
    `${pct(summarize(quota, 'coverage'))}`
  )
  console.log(
    `  D EGS            ${pct(summarize(egs, 'mastery')).padEnd(11)}` +
    `${summarize(egs, 'weak').toFixed(2).padEnd(11)}` +
    `${pct(summarize(egs, 'attainment')).padEnd(12)}` +
    `${pct(summarize(egs, 'repetition')).padEnd(9)}` +
    `${pct(summarize(egs, 'coverage'))}`
  )
  console.log('')
  console.log(
    `  D − C 平均掌握度：${signedPt(mean(diffsMastery))} ` +
    `[${signedPt(ciMastery.low)}, ${signedPt(ciMastery.high)}]`
  )
  console.log(
    `  D − C 薄弱点数：  ${(mean(diffsWeak) <= 0 ? '−' : '+') + Math.abs(mean(diffsWeak)).toFixed(2)} ` +
    `[${(ciWeak.low <= 0 ? '−' : '+') + Math.abs(ciWeak.low).toFixed(2)}, ` +
    `${(ciWeak.high <= 0 ? '−' : '+') + Math.abs(ciWeak.high).toFixed(2)}]`
  )
  console.log('')

  summary[profile.key] = {
    quota: {
      mastery: summarize(quota, 'mastery'),
      weak: summarize(quota, 'weak'),
      attainment: summarize(quota, 'attainment')
    },
    egs: {
      mastery: summarize(egs, 'mastery'),
      weak: summarize(egs, 'weak'),
      attainment: summarize(egs, 'attainment')
    }
  }
}

console.log('---------------------------------------------------------------')
console.log('结论（自动生成）：')
for (const profile of PROFILES) {
  const q = summary[profile.key].quota
  const e = summary[profile.key].egs
  console.log(
    `${profile.title.slice(0, 3)}：掌握度 ${pct(q.mastery)} → ${pct(e.mastery)}` +
    `（${signedPt(e.mastery - q.mastery)}），薄弱点 ${q.weak.toFixed(2)} → ${e.weak.toFixed(2)}` +
    `（${(e.weak - q.weak <= 0 ? '−' : '+') + Math.abs(e.weak - q.weak).toFixed(2)}）。`
  )
}
console.log('')
console.log('解读边界：两种策略共用同一套 BKT、同一个学习模型、同一批初始画像，')
console.log('差异只来自"选哪几道题"。真实收益仍受题库规模、题目难度标注准确性的限制。')
console.log('=============================================================')
console.log('')
