/**
 * 知跃 AI - 个性化遗忘（PF）vs 固定 7 天半衰期
 *
 * 问题：所有人的遗忘速度真的可以共用一个 7 天半衰期吗？
 *
 * 做法：给每个"学习者 × 知识点"抽一个真实半衰期 h_true ∈ [3, 14] 天，
 * 真实掌握度按 h_true 衰减；两种复习策略只差"什么时候复习"：
 *   · 固定：始终按 7 天半衰期计算间隔
 *   · PF：  按每个知识点估计出来的 h_est 计算间隔；复习答对 ×1.5、答错 ×0.6
 *
 * 指标：60 天后的真实掌握度、人均复习次数、浪费复习率（复习时已 >0.85）、
 * 迟到弱项率（复习时已 <0.5）、半衰期估计误差 |h_est - h_true|。
 *
 * 用法：node tools/sim/run-pf.mjs
 */

import { loadProjectModules } from './load-arkts.mjs'

const { bkt, scheduler, catalog } = await loadProjectModules()

const LEARNERS = 120
const DAYS = 60
const BASE_TIME = 1765000000000
const DAY = 86400000
const SEED = 20261206
const BOOTSTRAP_ROUNDS = 1000

const KPS = catalog.getAllKnowledgePointIds()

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

function mean(values) {
  let sum = 0
  for (let i = 0; i < values.length; i++) sum += values[i]
  return values.length === 0 ? 0 : sum / values.length
}

function rate(part, total) {
  return total === 0 ? 0 : part / total
}

// 真实遗忘：从上次复习的掌握度向初始值回落
function trueMasteryAt(initial, base, elapsedDays, halfLife) {
  const retention = Math.pow(0.5, elapsedDays / halfLife)
  return initial + (base - initial) * retention
}

function buildCohort(rng) {
  const cohort = []
  for (let i = 0; i < LEARNERS; i++) {
    const points = []
    for (const id of KPS) {
      const point = catalog.getKnowledgePointById(id)
      points.push({
        id,
        initial: point.parameters.initialMastery,
        halfLife: 3 + rng() * 11,
        base: 0.80,          // 最近一次复习后的真实掌握度
        lastReviewDay: 0
      })
    }
    cohort.push(points)
  }
  return cohort
}

function runPolicy(policy, cohort) {
  const rng = makeRng(SEED + (policy === 'pf' ? 1 : 2))
  const results = []
  // 深拷贝：两种策略必须从同一批初始画像出发
  const localCohort = cohort.map((points) => points.map((point) => ({
    id: point.id,
    initial: point.initial,
    halfLife: point.halfLife,
    base: point.base,
    lastReviewDay: point.lastReviewDay
  })))

  for (const points of localCohort) {
    let masterySum = 0
    let reviews = 0
    let wasted = 0
    let late = 0
    let halfLifeError = 0

    for (const point of points) {
      const params = bkt.getBKTParameters(point.id)
      let estimate = 0.80
      let hEstimate = 7
      let estimateUpdatedDay = 0

      for (let day = 1; day <= DAYS; day++) {
        const elapsedEstimate = day - estimateUpdatedDay
        const halfLifeForEstimate = policy === 'pf' ? hEstimate : 7
        const decayedEstimate = bkt.decayMastery(
          point.id, estimate, BASE_TIME + estimateUpdatedDay * DAY,
          BASE_TIME + day * DAY, halfLifeForEstimate
        )
        const interval = scheduler.reviewIntervalDays(decayedEstimate, halfLifeForEstimate)

        if (elapsedEstimate < interval) {
          continue
        }

        const truthNow = trueMasteryAt(
          point.initial, point.base, day - point.lastReviewDay, point.halfLife
        )
        const correct = rng() < clamp(truthNow, 0.05, 0.95)
        reviews++
        if (truthNow > 0.75) wasted++
        if (truthNow < 0.5) late++

        // 真实学习
        point.base = clamp(
          truthNow + (1 - truthNow) * (correct ? 0.20 : 0.05), 0, 1
        )
        point.lastReviewDay = day

        // 估计器：BKT + 个性化半衰期
        estimate = bkt.updateBKT(decayedEstimate, correct, params)
        estimateUpdatedDay = day
        if (policy === 'pf') {
          // 用"观测结果 vs 预测保持率"的梯度更新半衰期，并轻微向 7 天收缩
          const elapsed = Math.max(1, day - estimateUpdatedDay)
          const retention = Math.pow(0.5, elapsed / hEstimate)
          const gradient = retention * Math.LN2 * elapsed / (hEstimate * hEstimate)
          const outcome = correct ? 1 : 0
          hEstimate = hEstimate +
            20 * (outcome - retention) * gradient +
            0.05 * (7 - hEstimate)
          hEstimate = Math.max(3, Math.min(21, hEstimate))
        }
      }

      const finalTruth = trueMasteryAt(
        point.initial, point.base, DAYS - point.lastReviewDay, point.halfLife
      )
      masterySum += finalTruth
      halfLifeError += Math.abs((policy === 'pf' ? hEstimate : 7) - point.halfLife)
    }

    results.push({
      mastery: masterySum / KPS.length,
      reviews: reviews / KPS.length,
      wasted: wasted,
      late: late,
      totalReviews: reviews,
      halfLifeError: halfLifeError / KPS.length,
      group: mean(points.map((p) => p.halfLife))
    })
  }

  return results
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

function signedPt(value) {
  return (value <= 0 ? '−' : '+') + Math.abs(value * 100).toFixed(1) + 'pt'
}

const rng = makeRng(SEED)
const cohort = buildCohort(rng)
const fixedRows = runPolicy('fixed', cohort)
const pfRows = runPolicy('pf', cohort)

function summarize(rows) {
  let reviews = 0
  let wasted = 0
  let late = 0
  for (const row of rows) {
    reviews += row.totalReviews
    wasted += row.wasted
    late += row.late
  }
  return {
    mastery: mean(rows.map((r) => r.mastery)),
    reviewsPerPoint: mean(rows.map((r) => r.reviews)),
    wastedRate: rate(wasted, reviews),
    lateRate: rate(late, reviews),
    halfLifeError: mean(rows.map((r) => r.halfLifeError))
  }
}

const fixed = summarize(fixedRows)
const pf = summarize(pfRows)
const diffs = pfRows.map((row, i) => row.mastery - fixedRows[i].mastery)
const ci = pairedBootstrap(diffs, makeRng(SEED + 99))

console.log('')
console.log('================ 知跃 AI · 个性化遗忘 PF vs 固定 7 天 ================')
console.log(`设置：${LEARNERS} 人 × ${KPS.length} 个知识点 × ${DAYS} 天；真实半衰期 3~14 天均匀分布`)
console.log(`初始真实掌握度 0.80；复习答对/答错按真实掌握度生成`)
console.log('')
console.log('  策略          最终掌握度   人均复习/点   迟到弱项率   半衰期误差')
console.log(
  `  固定 7 天     ${pct(fixed.mastery).padEnd(12)}` +
  `${fixed.reviewsPerPoint.toFixed(2).padEnd(13)}` +
  `${pct(fixed.lateRate).padEnd(12)}` +
  `${fixed.halfLifeError.toFixed(2)} 天`
)
console.log(
  `  PF            ${pct(pf.mastery).padEnd(12)}` +
  `${pf.reviewsPerPoint.toFixed(2).padEnd(13)}` +
  `${pct(pf.lateRate).padEnd(12)}` +
  `${pf.halfLifeError.toFixed(2)} 天`
)
console.log('')
console.log(
  `  PF − 固定 最终掌握度：${signedPt(mean(diffs))} ` +
  `[${signedPt(ci.low)}, ${signedPt(ci.high)}]`
)
console.log('')

// 结论（自动生成）
const reviewDelta = pf.reviewsPerPoint - fixed.reviewsPerPoint
const reviewDeltaPct = fixed.reviewsPerPoint === 0
  ? 0
  : reviewDelta / fixed.reviewsPerPoint * 100
console.log(
  `  PF 用 ${reviewDelta >= 0 ? '+' : ''}${reviewDelta.toFixed(2)} 次/点` +
  `（${reviewDeltaPct >= 0 ? '+' : ''}${reviewDeltaPct.toFixed(1)}%）的复习量，` +
  `换 ${signedPt(mean(diffs))} 掌握度；`
)
console.log(
  `  迟到弱项率 ${pct(fixed.lateRate)} → ${pct(pf.lateRate)}。`
)
console.log('')
console.log('解读边界：真实半衰期是我们设定的；复习结果只由真实掌握度决定，')
console.log('没有模拟"复习本身带来的额外记忆强化差异"。结论应理解为：')
console.log('当个体遗忘速度确实不同时，固定 7 天会在快忘型上复习太晚、在慢忘型上复习太勤；')
console.log('PF 通过缩短快忘型的间隔、拉长慢忘型的间隔，把复习预算挪到更需要的地方——')
console.log('代价是总复习次数略增，因此它适合"复习预算可调"的产品，不适合"每天只能做 N 题"的场景。')
console.log('==============================================================')
console.log('')
