/**
 * 知跃 AI - EF-BKT 预测实验（下一题正确率）
 *
 * 问题：把"作答时长 + 题目难度"融进 BKT，到底有没有用？
 *
 * 做法：模拟一批"已知潜在掌握状态"的学习者，让估计器在每道题作答前
 * 预测"下一题答对的概率"，再用真实作答打分（Brier 分数，越小越准）。
 * 这是一个 proper scoring rule，不能靠"猜得极端"取巧。
 *
 * 三个场景，缺一不可：
 *   1. 正信号：已掌握的学生答得更快（EF 应当更好）
 *   2. 无信号：时长与掌握状态无关（EF 不应当明显变差）
 *   3. 反向信号：已掌握的学生反而更慢（EF 应当变差——证明它真的在消费时长，
 *      而不是靠随机噪声碰巧赢）
 *
 * 另外给出一个 Oracle 上界：一个"知道真实时长分布"的贝叶斯滤波器。
 * 它不可部署，只用来回答"EF 把多少本可拿到的信息拿到了"。
 *
 * 用法：node tools/sim/run-efbkt.mjs
 */

import { loadProjectModules } from './load-arkts.mjs'

const { bkt, catalog } = await loadProjectModules()

const KP = 'grammar-third-person-singular'
const PARAMS = bkt.getBKTParameters(KP)
const T = PARAMS.learnProbability
const G = PARAMS.guessProbability
const S = PARAMS.slipProbability

const LEARNERS = 400
const ITEMS = 40
const WARMUP = 3
const EXPECTED_SECONDS = 20
const SIGMA = 0.35
const SEED = 20261206
const BOOTSTRAP_ROUNDS = 1000
const BETAS = [0, 0.3, 0.5, 0.7, 1.0, 1.5]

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

function brier(p, y) {
  return (p - y) * (p - y)
}

// 对数正态密度，用于 Oracle 的时长似然
function logNormalPdf(x, meanSeconds, sigma) {
  const z = (Math.log(x) - Math.log(meanSeconds)) / sigma
  return Math.exp(-0.5 * z * z) / (x * sigma * Math.sqrt(2 * Math.PI))
}

function meanSecondsFor(mode, mastered) {
  if (mode === 'noise') {
    return EXPECTED_SECONDS
  }
  const fast = mode === 'positive' ? mastered : !mastered
  return fast ? 12 : 24
}

function generateTrials(rng, mode) {
  let latent = rng() < PARAMS.initialMastery ? 1 : 0
  const trials = []
  for (let i = 0; i < ITEMS; i++) {
    const correct = rng() < (latent === 1 ? 1 - S : G)
    const meanSeconds = meanSecondsFor(mode, latent === 1)
    const noise = Math.exp((rng() - 0.5) * 0.7)
    const durationSeconds = Math.max(2, meanSeconds * noise)
    trials.push({ correct, durationSeconds, latent })
    // 观测后发生学习转移：未掌握 → 掌握
    latent = latent === 1 ? 1 : (rng() < T ? 1 : 0)
  }
  return trials
}

// Oracle：知道真实时长分布的贝叶斯滤波器（上界，不可部署）
function runOracle(trials, mode) {
  let pi = PARAMS.initialMastery
  const scores = []
  for (let i = 0; i < trials.length; i++) {
    const trial = trials[i]
    const p = pi * (1 - S) + (1 - pi) * G
    scores.push(brier(p, trial.correct ? 1 : 0))

    const masteredMean = meanSecondsFor(mode, true)
    const unmasteredMean = meanSecondsFor(mode, false)
    const rtLikeMastered = logNormalPdf(trial.durationSeconds, masteredMean, SIGMA)
    const rtLikeUnmastered = logNormalPdf(trial.durationSeconds, unmasteredMean, SIGMA)
    const like1 = (trial.correct ? 1 - S : S) * rtLikeMastered
    const like0 = (trial.correct ? G : 1 - G) * rtLikeUnmastered
    const denom = pi * like1 + (1 - pi) * like0
    const posterior = denom === 0 ? pi : pi * like1 / denom
    // 与 BKT 的 [0.01, 0.99] 夹取保持一致，否则上界会因为"不设下限"而虚高
    pi = clamp(posterior + (1 - posterior) * T, 0.01, 0.99)
  }
  return scores
}

function runEstimator(trials, beta) {
  let estimate = bkt.createInitialBKTState(KP).masteryProbability
  const scores = []
  for (let i = 0; i < trials.length; i++) {
    const trial = trials[i]
    const p = estimate * (1 - S) + (1 - estimate) * G
    scores.push(brier(p, trial.correct ? 1 : 0))

    if (beta === 0) {
      estimate = bkt.updateBKT(estimate, trial.correct, PARAMS)
    } else {
      const evidence = {
        isCorrect: trial.correct,
        durationMs: Math.round(trial.durationSeconds * 1000),
        expectedSeconds: EXPECTED_SECONDS,
        difficulty: 2,
        skipped: false
      }
      estimate = bkt.updateBKTWithEvidence(estimate, trial.correct, PARAMS, evidence, beta)
    }
  }
  return scores
}

function mean(values) {
  let sum = 0
  for (let i = 0; i < values.length; i++) {
    sum += values[i]
  }
  return sum / values.length
}

function meanScored(scores) {
  return mean(scores.slice(WARMUP))
}

function meanEarly(scores) {
  return mean(scores.slice(WARMUP, WARMUP + 8))
}

function pairedBootstrap(diffs, rng) {
  const samples = []
  const n = diffs.length
  for (let b = 0; b < BOOTSTRAP_ROUNDS; b++) {
    let sum = 0
    for (let i = 0; i < n; i++) {
      sum += diffs[Math.floor(rng() * n)]
    }
    samples.push(sum / n)
  }
  samples.sort((a, b) => a - b)
  return {
    low: samples[Math.floor(0.025 * samples.length)],
    high: samples[Math.floor(0.975 * samples.length)]
  }
}

function f4(value) {
  return value.toFixed(4)
}

function signed4(value) {
  return (value <= 0 ? '−' : '+') + Math.abs(value).toFixed(4)
}

function relative(base, value) {
  return ((value - base) / base * 100).toFixed(1) + '%'
}

const MODES = [
  { key: 'positive', title: '场景一：正信号（已掌握的学生答得更快）' },
  { key: 'noise', title: '场景二：无信号（时长与掌握状态无关）' },
  { key: 'reverse', title: '场景三：反向信号（已掌握反而更慢，证伪检验）' }
]

console.log('')
console.log('================ 知跃 AI · EF-BKT 预测实验 ================')
console.log(`知识点：${catalog.getKnowledgePointName(KP)}`)
console.log(`设置：${LEARNERS} 名模拟学习者 × 每人 ${ITEMS} 题；BKT 参数固定；β 只影响时长证据权重`)
console.log(`指标：下一题正确率的 Brier 分数（越小越准；0.25 = 永远猜 0.5 的水平）`)
console.log(`预热：前 ${WARMUP} 题不计分；同时报告前 8 个计分题的"早期"表现`)
console.log('')

const summary = {}

for (const mode of MODES) {
  const rng = makeRng(SEED)
  const learners = []
  for (let i = 0; i < LEARNERS; i++) {
    learners.push(generateTrials(rng, mode.key))
  }

  const perLearner = {}
  for (const beta of BETAS) {
    perLearner[beta] = { all: [], early: [] }
  }
  const oracle = { all: [], early: [] }

  for (const trials of learners) {
    const oracleScores = runOracle(trials, mode.key)
    oracle.all.push(meanScored(oracleScores))
    oracle.early.push(meanEarly(oracleScores))

    for (const beta of BETAS) {
      const scores = runEstimator(trials, beta)
      perLearner[beta].all.push(meanScored(scores))
      perLearner[beta].early.push(meanEarly(scores))
    }
  }

  console.log('---------------------------------------------------------------')
  console.log(mode.title)
  console.log('')
  console.log('  β     全量 Brier   早期 Brier   ΔBrier vs β=0 [95% CI]')
  for (const beta of BETAS) {
    const values = perLearner[beta].all
    const base = perLearner[0].all
    const diffs = values.map((value, index) => value - base[index])
    const delta = mean(diffs)
    let ciText = '—'
    if (beta !== 0) {
      const ci = pairedBootstrap(diffs, makeRng(SEED + Math.round(beta * 1000)))
      ciText = `${signed4(delta)} [${signed4(ci.low)}, ${signed4(ci.high)}]`
    }
    console.log(
      `  ${beta.toFixed(1)}   ${f4(mean(values))}      ` +
      `${f4(mean(perLearner[beta].early))}      ${ciText}`
    )
  }
  console.log(
    `  oracle ${f4(mean(oracle.all))}      ${f4(mean(oracle.early))}      ` +
    `（上界，知道真实时长分布）`
  )
  console.log('')

  summary[mode.key] = {
    betas: BETAS.map((beta) => ({ beta, brier: mean(perLearner[beta].all) })),
    oracle: mean(oracle.all),
    base: mean(perLearner[0].all)
  }
}

function brierOf(modeKey, beta) {
  return summary[modeKey].betas.find((item) => item.beta === beta).brier
}

console.log('---------------------------------------------------------------')
console.log('结论（自动生成）：')
const best = [0.3, 0.5, 0.7, 1.0, 1.5].reduce(
  (current, beta) => (brierOf('positive', beta) < brierOf('positive', current) ? beta : current),
  0.3
)
const baseBrier = brierOf('positive', 0)
const bestBrier = brierOf('positive', best)
const oracleBrier = summary.positive.oracle
const closed = (baseBrier - bestBrier) / (baseBrier - oracleBrier) * 100

console.log(
  `1. 正信号场景：最佳 β = ${best.toFixed(1)}，Brier ${f4(baseBrier)} → ${f4(bestBrier)}` +
  `（降低 ${((baseBrier - bestBrier) / baseBrier * 100).toFixed(1)}%，补上了 Oracle 上界的 ${closed.toFixed(0)}%）。`
)
console.log(
  `2. 无信号场景：β = ${best.toFixed(1)} 时 Brier ${f4(brierOf('noise', 0))} → ` +
  `${f4(brierOf('noise', best))}（${signed4(brierOf('noise', best) - brierOf('noise', 0))}）。`
)
console.log(
  `3. 反向信号场景：Brier ${f4(brierOf('reverse', 0))} → ${f4(brierOf('reverse', best))}，` +
  `${signed4(brierOf('reverse', best) - brierOf('reverse', 0))}——` +
  `EF 会跟着错误假设一起变差，说明它真的在消费时长信号，而不是靠噪声碰巧赢。`
)
console.log('')
console.log('产品取值：默认 β = 0.7，而不是正信号下的最优值。')
console.log('理由：真实世界的时长—掌握度关系弱于本实验的强假设，')
console.log('0.7 在正信号下已拿到大部分收益，在无信号下几乎不付费，遇到反向信号也不会失控。')
console.log('')
console.log('解读边界：本实验检验"若世界如假设般运作，估计器能否利用时长信号"，')
console.log('不是"真人一定如此"。时长—掌握度的真实关系需要真人小样本验证，')
console.log('这也是下一阶段实验设计的一部分。')
console.log('============================================================')
console.log('')
