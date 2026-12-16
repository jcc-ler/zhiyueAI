/**
 * 知跃 AI - 知识检索评测（P1-04）
 *
 * 用 tools/experiment/retrieval-eval.json 的 70 条提问，
 * 统计 AI 导师检索的 Top-3 召回率，并列出未命中的问题。
 *
 * 指标口径：
 *   · 命中 = Top-3 候选中出现期望的题目 ID 或知识点 ID
 *   · 召回率 = 命中条数 / 总条数（分类别统计）
 *
 * 用法（工程根目录）：node tools/sim/run-retrieval-eval.mjs
 * 生成评测集：node tools/sim/gen-retrieval-eval.mjs
 */

import { readFileSync } from 'node:fs'
import { loadStatefulProject } from './stateful-harness.mjs'

const { modules } = await loadStatefulProject([
  'services/TutorService.ets',
  'services/LlmConfigService.ets',
  'config/ModelConfig.ets'
])
const Tutor = modules.TutorService
const payload = JSON.parse(readFileSync('tools/experiment/retrieval-eval.json', 'utf8'))
const entries = payload.entries

const byType = {}
let hitCount = 0
const misses = []

for (const entry of entries) {
  const candidates = Tutor.retrieveCandidates(entry.query, 3)
  const ids = candidates.map((item) => item.id)
  let hit = false
  for (const expected of entry.expected) {
    if (ids.indexOf(expected) >= 0) {
      hit = true
    }
  }
  if (!byType[entry.type]) {
    byType[entry.type] = { total: 0, hit: 0 }
  }
  byType[entry.type].total++
  if (hit) {
    byType[entry.type].hit++
    hitCount++
  } else {
    misses.push({ id: entry.id, type: entry.type, query: entry.query, expected: entry.expected, got: ids })
  }
}

const total = entries.length
const recall = total === 0 ? 0 : hitCount / total

console.log('')
console.log('================ 知识检索评测（P1-04）================')
console.log(`评测集：${payload.version}（${payload.generatedAt}）`)
console.log(`样本数：${total} 条`)
console.log('')
console.log('分类召回（Top-3）：')
for (const type of Object.keys(byType)) {
  const item = byType[type]
  const value = item.total === 0 ? 0 : item.hit / item.total
  console.log(`  ${type.padEnd(12)} ${item.hit}/${item.total}  ${(value * 100).toFixed(1)}%`)
}
console.log('')
console.log(`总体 Top-3 召回率：${(recall * 100).toFixed(1)}%（${hitCount}/${total}）`)

if (misses.length > 0) {
  console.log('')
  console.log('未命中（最多展示 10 条）：')
  for (let i = 0; i < misses.length && i < 10; i++) {
    const miss = misses[i]
    console.log(`  [${miss.type}] ${miss.query}`)
    console.log(`    期望：${miss.expected.join(', ')}`)
    console.log(`    实际：${miss.got.length === 0 ? '（无召回）' : miss.got.join(', ')}`)
  }
}

console.log('')
console.log('说明：这是关键词 + 图谱关联的离线检索基线；语义向量检索列为后续增强项。')
console.log('======================================================')

// 阈值：低于 85% 视为检索质量回退
if (recall < 0.85) {
  console.log(`[FAIL] Top-3 召回率低于阈值 85%（实际 ${(recall * 100).toFixed(1)}%）`)
  process.exit(1)
}
console.log('[PASS] Top-3 召回率达到阈值 85%')
