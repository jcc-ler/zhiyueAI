/**
 * 知跃 AI - 存储容量与读写开销基线（P1-03）
 *
 * 目的：给"继续用 Preferences 还是迁 RDB"提供数据，而不是凭感觉决定。
 *
 * 测什么：
 *   · 依次提交 1000 / 5000 / 10000 条作答事件（走真实提交链）
 *   · 每次测量：总耗时、单条提交耗时、全量读取事件耗时
 *   · 统计各数据键的 JSON 体积（这是 Preferences 单值大小的直接信号）
 *
 * 局限（必须写进报告）：
 *   · 这里用内存版 preferences，测的是"序列化 + 逻辑 + 整块读写"的开销，
 *     不含真实闪存 IO 与系统调度；真机数字需要另测。
 *
 * 用法（工程根目录）：node tools/sim/run-storage-bench.mjs
 */

import { loadStatefulProject } from './stateful-harness.mjs'

const { modules, stub } = await loadStatefulProject([
  'services/AnswerSubmissionService.ets'
])
const { AnswerSubmissionService } = modules
const context = { fake: true }

function nowMs() {
  return Number(process.hrtime.bigint()) / 1e6
}

function makeEvent(index, timestamp) {
  return AnswerSubmissionService.buildAnswerEvent({
    sessionId: 'bench',
    eventType: 'exercise',
    exerciseId: 'bench-ex-' + index,
    knowledgePointId: index % 2 === 0 ? 'grammar-past-simple' : 'grammar-present-perfect',
    selectedIndex: 1,
    isCorrect: index % 3 !== 0,
    durationMs: 4000,
    expectedSeconds: 8,
    difficulty: 2,
    role: 'target',
    isReview: false,
    vocabWord: '',
    errorCause: '',
    timestamp: timestamp,
    sessionDate: '2026-12-12'
  })
}

async function keySizes() {
  const store = await stub.preferences.getPreferences(context, 'learning_prefs')
  const all = await store.getAll()
  const sizes = []
  for (const key of Object.keys(all)) {
    if (key.indexOf('data_backup_') === 0) {
      continue
    }
    sizes.push({ key: key, bytes: Buffer.byteLength(String(all[key]), 'utf8') })
  }
  sizes.sort((a, b) => b.bytes - a.bytes)
  return sizes
}

console.log('')
console.log('================ 存储容量与读写开销基线（P1-03）================')
console.log('说明：内存版 preferences，测的是序列化 + 整块读写 + 业务逻辑开销；')
console.log('      真实闪存 IO 需要在真机/模拟器上另测（本表不替代真机数据）。')
console.log('')

const checkpoints = [1000, 5000, 10000]
let lastCount = 0
const baseTs = 1765000000000

for (const target of checkpoints) {
  const submitStart = nowMs()
  for (let i = lastCount; i < target; i++) {
    await AnswerSubmissionService.submitAnswer(context, makeEvent(i, baseTs + i * 1000))
  }
  const submitMs = nowMs() - submitStart
  const added = target - lastCount
  lastCount = target

  const readStart = nowMs()
  const events = await modules.LearningDataService.getLearningEvents(context)
  const readMs = nowMs() - readStart

  const bktStart = nowMs()
  await modules.BKTService.getAllBKTStates(context)
  const bktMs = nowMs() - bktStart

  const sizes = await keySizes()
  let totalBytes = 0
  for (const item of sizes) {
    totalBytes += item.bytes
  }
  const largest = sizes[0]

  console.log(`[${target} 条事件]`)
  console.log(`  新增提交：${added} 条 / ${submitMs.toFixed(0)} ms  ` +
    `（${(submitMs / added).toFixed(2)} ms/条）`)
  console.log(`  全量读取事件：${readMs.toFixed(1)} ms（${events.length} 条）`)
  console.log(`  读取 BKT 状态：${bktMs.toFixed(1)} ms`)
  console.log(`  存储总量：${(totalBytes / 1024).toFixed(1)} KB  ` +
    `（最大键 ${largest === undefined ? '-' : largest.key + ' ' + (largest.bytes / 1024).toFixed(1) + ' KB'}）`)
  console.log('')
}

const finalSizes = await keySizes()
console.log('各数据键体积（前 10）：')
for (let i = 0; i < finalSizes.length && i < 10; i++) {
  console.log(`  ${finalSizes[i].key.padEnd(28)} ${(finalSizes[i].bytes / 1024).toFixed(1)} KB`)
}

console.log('')
console.log('结论参考：')
console.log('  · 单键超过 ~1 MB 时，整块读写与并发覆盖风险明显上升，应开始考虑 RDB；')
console.log('  · 若 1 万条事件下单键仍小于 ~1 MB、读取在可接受范围，可继续 Preferences，')
console.log('    但必须保留写锁、分键存储与归档策略（见 docs/数据存储与RDB演进方案.md）。')
console.log('================================================================')
