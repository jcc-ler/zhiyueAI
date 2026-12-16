/**
 * 知跃 AI - 自定义题库校验自检
 *
 * 用 samplePack() 走一遍 validatePack：
 *   · 3 道示例题应全部通过；
 *   · 同一包内重复题干应被拒绝；
 *   · 知识点不存在应被拒绝。
 *
 * 用法（工程根目录）：node tools/sim/run-import-check.mjs
 */

import { loadProjectModules } from './load-arkts.mjs'

const { content, bank } = await loadProjectModules()

console.log('')
console.log('================ 自定义题库校验 ================')

const sample = content.samplePack()
const ok = content.validatePack(sample)
console.log(`示例包：通过 ${ok.accepted} / 拒绝 ${ok.rejected} / ${ok.message}`)

const duplicate = content.validatePack(JSON.stringify({
  name: '重复题干测试',
  questions: [
    {
      knowledgePointId: 'grammar-past-simple',
      difficulty: 2,
      stem: 'He ___ to Beijing last year.',
      options: ['goes', 'went', 'gone', 'going'],
      answerIndex: 1,
      explanation: 'last year 提示一般过去时。'
    },
    {
      knowledgePointId: 'grammar-past-simple',
      difficulty: 2,
      stem: 'He ___ to Beijing last year.',
      options: ['goes', 'went', 'gone', 'going'],
      answerIndex: 1,
      explanation: '重复题干。'
    }
  ]
}))
console.log(`重复题干：通过 ${duplicate.accepted} / 拒绝 ${duplicate.rejected} / ${duplicate.message}`)

const badKp = content.validatePack(JSON.stringify({
  name: '错误知识点测试',
  questions: [{
    knowledgePointId: 'grammar-not-exist',
    difficulty: 2,
    stem: 'This is a test stem.',
    options: ['a', 'b', 'c', 'd'],
    answerIndex: 1,
    explanation: 'test'
  }]
}))
console.log(`错误知识点：通过 ${badKp.accepted} / 拒绝 ${badKp.rejected} / ${badKp.errors[0]}`)

const bankSize = bank.getExerciseBankSize()
console.log(`内置题库总量：${bankSize} 题（导入题注册后才会增加）`)
