/**
 * 知跃 AI - 模块题库自检
 *
 * 打印 10 个练习模块的题量、知识点/词书构成与总计，
 * 用于确认"自由练习"每个模块都有题可练、且不重复计数。
 *
 * 用法（工程根目录）：node tools/sim/run-modules.mjs
 */

import { loadProjectModules } from './load-arkts.mjs'

const { bank, modules } = await loadProjectModules()

let sum = 0
console.log('')
console.log('================ 自由练习模块清单 ================')
for (const module of modules.LEARNING_MODULES) {
  const count = modules.getModuleExerciseCount(module.id)
  sum += count
  const parts = module.domain === 'vocabulary'
    ? `词书 ${module.topicIds.join('/')}`
    : `${module.knowledgePointIds.length} 个知识点`
  console.log(`${module.name.padEnd(8)} ${String(count).padStart(4)} 题  ${parts}`)
}
console.log('--------------------------------------------------')
console.log(`模块合计 ${sum} 题；题库总量 ${bank.getExerciseBankSize()} 题`)
let grammar = 0
let vocab = 0
let custom = 0
for (const m of modules.LEARNING_MODULES) {
  if (m.external === true) {
    custom++
  } else if (m.domain === 'grammar') {
    grammar++
  } else {
    vocab++
  }
}
console.log(`模块数 ${modules.LEARNING_MODULES.length}；语法 ${grammar}；词汇 ${vocab}；我的题库 ${custom}`)
