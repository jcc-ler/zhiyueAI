/**
 * 生成"AI 导师检索评测集"（P1-04）
 *
 * 评测集覆盖四类真实问法：
 *   1. 原题提问：直接贴题干
 *   2. 知识点提问：「现在完成时怎么判断」
 *   3. 解析片段提问：用解析里的一句话问「为什么」
 *   4. 模糊/同义问法：不出现知识点全名，但意图明确
 *
 * 输出：tools/experiment/retrieval-eval.json
 * 用法（工程根目录）：node tools/sim/gen-retrieval-eval.mjs
 */

import { readFileSync, writeFileSync } from 'node:fs'
import { loadStatefulProject } from './stateful-harness.mjs'

const { modules } = await loadStatefulProject([])
const { KnowledgeCatalog } = modules
const ExerciseBank = modules.ExerciseBank

const points = KnowledgeCatalog.KNOWLEDGE_POINTS
const entries = []

// 1) 原题提问：每个知识点取 2~3 道题
for (const point of points) {
  const pool = ExerciseBank.getExercisesForKnowledgePoint(point.id)
  const take = Math.min(3, pool.length)
  for (let i = 0; i < take; i++) {
    const exercise = pool[i]
    entries.push({
      id: 'q-stem-' + exercise.id,
      type: 'stem',
      query: exercise.stem,
      expected: [exercise.id],
      knowledgePointId: point.id
    })
  }
}

// 2) 知识点提问
for (const point of points) {
  entries.push({
    id: 'q-kp-' + point.id,
    type: 'knowledge',
    query: point.name + '怎么判断？',
    expected: [point.id],
    knowledgePointId: point.id
  })
}

// 3) 解析片段提问：从题目解析里取前半句，问"为什么"
const seenPoints = new Set()
for (const point of points) {
  if (seenPoints.has(point.id)) {
    continue
  }
  seenPoints.add(point.id)
  const pool = ExerciseBank.getExercisesForKnowledgePoint(point.id)
  if (pool.length === 0) {
    continue
  }
  const explanation = pool[0].explanation
  const fragment = explanation.substring(0, Math.min(18, explanation.length))
  entries.push({
    id: 'q-exp-' + point.id,
    type: 'explanation',
    query: fragment + '，为什么？',
    expected: [pool[0].id, point.id],
    knowledgePointId: point.id
  })
}

// 4) 模糊/同义问法：不出现知识点全名，但意图明确
const fuzzy = [
  { query: '表示过去发生、现在已经结束的动作该用什么时态', expected: ['grammar-past-simple'] },
  { query: 'have done 和 did 有什么区别', expected: ['grammar-present-perfect', 'grammar-past-simple'] },
  { query: '从句里用 which 还是 that', expected: ['grammar-relative-clause'] },
  { query: '句子主干怎么找，长难句读不懂', expected: ['grammar-sentence-structure'] },
  { query: '虚拟语气的 if 条件句怎么写', expected: ['grammar-subjunctive'] },
  { query: '主谓一致 the number of 后面用单数还是复数', expected: ['grammar-sentence-structure'] },
  { query: '看到 since 2020 应该选什么时态', expected: ['grammar-present-perfect'] },
  { query: '非谓语 to do 和 doing 怎么选', expected: ['grammar-non-finite'] },
  { query: 'although 引导的是什么从句', expected: ['grammar-adverbial-clause'] },
  { query: '作文里想用高级词汇替换 important', expected: ['vocab-academic-core'] }
]
for (let i = 0; i < fuzzy.length; i++) {
  entries.push({
    id: 'q-fuzzy-' + i,
    type: 'fuzzy',
    query: fuzzy[i].query,
    expected: fuzzy[i].expected,
    knowledgePointId: ''
  })
}

// 去重（同一题干可能出现多次）
const unique = []
const seen = new Set()
for (const entry of entries) {
  if (seen.has(entry.query)) {
    continue
  }
  seen.add(entry.query)
  unique.push(entry)
}

const payload = {
  version: '1.0.0',
  generatedAt: '2026-12-12',
  note: 'Top-3 召回评测集：原题 / 知识点 / 解析片段 / 模糊问法四类',
  entries: unique
}
writeFileSync('tools/experiment/retrieval-eval.json', JSON.stringify(payload, null, 2), 'utf8')
console.log('评测集条数：' + unique.length)
const counts = {}
for (const entry of unique) {
  counts[entry.type] = (counts[entry.type] || 0) + 1
}
console.log('类型分布：' + JSON.stringify(counts))
