/**
 * 知跃 AI - 算法离线仿真器
 *
 * 目的：不改动工程源码，直接把 entry/src/main/ets 下的真实算法文件
 * 转成 Node 可执行的 TypeScript 副本，然后跑：
 *   1. AlgorithmSelfTest 的全部断言
 *   2. 一轮完整的"诊断 → 排题 → 作答 → 掌握度变化"仿真
 *
 * 用法（工程根目录）：
 *   node tools/sim/run-sim.mjs
 *
 * 之所以要转一遍，是因为 ArkTS 源码里 import 的是 '@kit.ArkData' 这类
 * 鸿蒙系统模块，Node 里没有；仿真器用一个空实现的 stub 替换它们。
 */

import { loadProjectModules } from './load-arkts.mjs'

const { bkt, scheduler, placement, catalog, bank, selfTest } = await loadProjectModules()

function line(text = '') {
  console.log(text)
}

async function main() {
  line('')
  line('')
  const report = selfTest.runSelfTests()
  line('')

  // ---- 演示：从零开始的一轮自适应练习 ----
  line('================ 演示：一轮自适应练习 ================')
  line('题库总量：' + bank.getExerciseBankSize() + ' 道（语法静态题 + 词汇动态题）')

  const ids = catalog.getAllKnowledgePointIds()
  const states = ids.map((id) => bkt.createInitialBKTState(id))

  const plan = scheduler.planSession(states, {}, { itemCount: 6, seed: 20261206, now: 1765000000000 })
  line('')
  line('处方标题：' + plan.headline)
  line('预计时长：' + plan.estimatedMinutes + ' 分钟，共 ' + plan.items.length + ' 题')
  line('')
  line('排题依据：')
  for (const reason of plan.rationale) {
    line('  · ' + reason)
  }
  line('')
  line('题单：')
  plan.items.forEach((item, index) => {
    const kp = catalog.getKnowledgePointName(item.exercise.knowledgePointId)
    line(`  ${index + 1}. [${item.role}] ${kp} | 难度${item.exercise.difficulty} | ${item.exercise.stem}`)
    line('     答案：' + item.exercise.options[item.exercise.answerIndex])
  })

  // ---- 演示：按 4 对 2 错作答后的掌握度变化 ----
  line('')
  line('---- 模拟作答（前 5 题按"掌握"作答，最后 1 题故意答错）----')
  const working = ids.map((id) => bkt.createInitialBKTState(id))
  const before = new Map(working.map((s) => [s.knowledgePointId, s.masteryProbability]))

  plan.items.forEach((item, index) => {
    const correct = index < 5
    const state = working.find((s) => s.knowledgePointId === item.exercise.knowledgePointId)
    const params = bkt.getBKTParameters(item.exercise.knowledgePointId)
    state.masteryProbability = bkt.updateBKT(state.masteryProbability, correct, params)
    state.attempts += 1
    if (correct) state.correctCount += 1
    state.updatedAt = 1765000000000
  })

  const touched = [...new Set(plan.items.map((i) => i.exercise.knowledgePointId))]
  for (const id of touched) {
    const state = working.find((s) => s.knowledgePointId === id)
    const start = before.get(id)
    const delta = (state.masteryProbability - start) * 100
    const arrow = delta >= 0 ? '↑' : '↓'
    line(
      `  ${catalog.getKnowledgePointName(id)}：` +
      `${(start * 100).toFixed(0)}% → ${(state.masteryProbability * 100).toFixed(0)}% ` +
      `${arrow}${Math.abs(delta).toFixed(1)}pt（已练 ${state.attempts} 题）`
    )
  }

  // ---- 演示：第二轮会怎么变 ----
  line('')
  line('---- 第二轮排题（掌握度已更新，且已有曝光记录）----')
  const exposures = {}
  plan.items.forEach((item) => {
    exposures[item.exercise.id] = {
      exerciseId: item.exercise.id,
      knowledgePointId: item.exercise.knowledgePointId,
      timesSeen: 1,
      lastSeenAt: 1765000000000,
      lastCorrect: true
    }
  })
  const plan2 = scheduler.planSession(working, exposures, {
    itemCount: 6, seed: 20261207, now: 1765000000000 + 86400000
  })
  line('第二轮标题：' + plan2.headline)
  line('第二轮题单（应尽量避开第一轮做过的题）：')
  plan2.items.forEach((item, index) => {
    const repeated = plan.items.some((p) => p.exercise.id === item.exercise.id)
    line(`  ${index + 1}. ${catalog.getKnowledgePointName(item.exercise.knowledgePointId)}` +
      ` | ${item.exercise.stem}${repeated ? '（与第一轮重复）' : ''}`)
  })

  line('')
  line('---- 冷启动诊断测评（6 道自适应题）----')
  line('  规则：每次选当前最不确定（p 接近 0.5）的知识点；已测过的点降权，保证覆盖面')
  const placementStates = ids.map((id) => bkt.createInitialBKTState(id))
  const askedIds = []
  const askedKps = []
  for (let i = 0; i < placement.PLACEMENT_ITEM_COUNT; i++) {
    const exercise = placement.selectPlacementExercise(
      placementStates, askedIds, askedKps, 20261206 + i
    )
    if (exercise === undefined) break
    const kpName = catalog.getKnowledgePointName(exercise.knowledgePointId)
    const state = placementStates.find(
      (s) => s.knowledgePointId === exercise.knowledgePointId
    )
    line(`  ${i + 1}. [${kpName}] 难度${exercise.difficulty}｜${exercise.stem}`)
    const correct = i % 3 !== 0
    const evidence = {
      isCorrect: correct,
      durationMs: (correct ? 0.8 : 1.3) * exercise.estimatedSeconds * 1000,
      expectedSeconds: exercise.estimatedSeconds,
      difficulty: exercise.difficulty,
      skipped: false
    }
    state.masteryProbability = bkt.updateBKTWithEvidence(
      state.masteryProbability, correct,
      bkt.getBKTParameters(exercise.knowledgePointId), evidence
    )
    state.attempts += 1
    if (correct) state.correctCount += 1
    state.updatedAt = 1765000000000
    askedIds.push(exercise.id)
    askedKps.push(exercise.knowledgePointId)
  }
  line(`  覆盖 ${placement.distinctPointCount(askedKps)} 个知识点；诊断后的掌握度：`)
  for (const id of new Set(askedKps)) {
    const state = placementStates.find((s) => s.knowledgePointId === id)
    line(`    ${catalog.getKnowledgePointName(id)}：${(state.masteryProbability * 100).toFixed(0)}%`)
  }

  line('')
  line('---- 模拟 7 天后重新打开（遗忘衰减 + 复习到期判定）----')
  const sevenDaysLater = 1765000000000 + 7 * 86400000
  const fifteenDaysLater = 1765000000000 + 15 * 86400000
  for (const id of touched) {
    const state = working.find((s) => s.knowledgePointId === id)
    const decayed7 = bkt.decayMastery(id, state.masteryProbability, state.updatedAt, sevenDaysLater)
    const interval = scheduler.reviewIntervalDays(state.masteryProbability)
    const due7 = scheduler.isReviewDue(state, sevenDaysLater)
    const due15 = scheduler.isReviewDue(state, fifteenDaysLater)
    line(
      `  ${catalog.getKnowledgePointName(id)}：${(state.masteryProbability * 100).toFixed(0)}% → ` +
      `${(decayed7 * 100).toFixed(0)}%（放置 7 天）｜复习间隔 ${interval} 天｜` +
      `7 天到期=${due7 ? '是' : '否'}，15 天到期=${due15 ? '是' : '否'}`
    )
  }

  line('')
  line('---- 7 天后的处方（到期复习会先进题单）----')
  line('  演示假设：「现在完成时」已掌握到 90%，但已经 20 天没练，应被安排复习')
  const decayedStates = working.map((s) => {
    if (s.knowledgePointId === 'grammar-present-perfect') {
      return {
        ...s,
        masteryProbability: 0.9,
        attempts: Math.max(3, s.attempts),
        correctCount: Math.max(3, s.correctCount),
        updatedAt: sevenDaysLater - 20 * 86400000
      }
    }
    return {
      ...s,
      masteryProbability: bkt.decayMastery(
        s.knowledgePointId, s.masteryProbability, s.updatedAt, sevenDaysLater
      )
    }
  })
  const plan3 = scheduler.planSession(decayedStates, exposures, {
    itemCount: 6, seed: 20261214, now: sevenDaysLater
  })
  line('标题：' + plan3.headline)
  line('焦点顺序：' + plan3.focusKnowledgePointIds
    .map((id) => catalog.getKnowledgePointName(id)).join(' → '))
  plan3.rationale.forEach((r) => line('  · ' + r))
  plan3.items.forEach((item, index) => {
    const kp = catalog.getKnowledgePointName(item.exercise.knowledgePointId)
    line(`  ${index + 1}. [${item.role}] ${kp} | ${item.exercise.stem}`)
  })

  line('')
  line('================ 仿真结束 ================')
  line(`自检结论：${report.passed}/${report.total} 通过，失败 ${report.failed} 项`)
  if (report.failed > 0) {
    process.exitCode = 1
  }
}

main().catch((error) => {
  console.error(error)
  process.exitCode = 1
})
