/**
 * 知跃 AI - ArkTS 源码加载器
 *
 * 把 entry/src/main/ets 下的真实算法文件转成 Node 可执行的 TypeScript 副本：
 *   · 把 '@kit.*' 等鸿蒙系统模块替换成空实现
 *   · 把无扩展名的相对导入补成 .ts
 *   · 给 interface / type 的导入加上 `type` 修饰（Node 类型擦除后它们不是值）
 *
 * 供 run-sim.mjs（自检 + 演示）和 run-experiment.mjs（对照实验）共用，
 * 保证两个脚本跑的是同一份真实源码。
 */

import { readFileSync, writeFileSync, mkdirSync, rmSync } from 'node:fs'
import { join, basename } from 'node:path'
import { pathToFileURL } from 'node:url'

const SOURCES = [
  'models/LearningModels.ets',
  'models/VocabularyData.ets',
  'models/KnowledgeCatalog.ets',
  'models/ExerciseBank.ets',
  'models/ModuleCatalog.ets',
  'models/GeneratedBank.ets',
  'algorithms/BKTService.ets',
  'algorithms/EvidenceModel.ets',
  'algorithms/QuestionGenerator.ets',
  'algorithms/ErrorDiagnosis.ets',
  'algorithms/GraphLayout.ets',
  'algorithms/WeeklyPlanner.ets',
  'algorithms/ReviewPriority.ets',
  'algorithms/LongSentenceParser.ets',
  'algorithms/PlacementSelector.ets',
  'algorithms/AdaptiveExerciseScheduler.ets',
  'algorithms/AlgorithmSelfTest.ets',
  'algorithms/HashUtil.ets',
  'config/TrustedPublishers.ets',
  'services/ContentPackService.ets'
]

const KIT_STUB = `
// 鸿蒙系统模块的空实现，仅供 Node 仿真使用
export const preferences = {
  getPreferences: async () => ({
    get: async (_key, def) => def,
    put: async () => {},
    flush: async () => {}
  })
}
export const common = {}
export const BusinessError = class BusinessError extends Error {}
`

function collectTypeNames(srcRoot) {
  const names = new Set()
  for (const relative of SOURCES) {
    const source = readFileSync(join(srcRoot, relative), 'utf8')
    const regex = /export\s+(?:interface|type)\s+([A-Za-z0-9_]+)/g
    let match = regex.exec(source)
    while (match !== null) {
      names.add(match[1])
      match = regex.exec(source)
    }
  }
  return names
}

function rewrite(code, typeNames) {
  return code.replace(
    /import\s*\{([\s\S]*?)\}\s*from\s*'([^']+)'/g,
    (match, names, spec) => {
      const mapped = spec.startsWith('@kit') || spec.startsWith('@hms') || spec.startsWith('@ohos')
        ? './kit-stub.ts'
        : `./${basename(spec)}.ts`
      const list = names
        .split(',')
        .map((raw) => raw.trim())
        .filter((raw) => raw.length > 0)
        .map((raw) => (typeNames.has(raw) ? `type ${raw}` : raw))
        .join(', ')
      return `import { ${list} } from '${mapped}'`
    }
  )
}

/**
 * 生成 .sim-cache 并返回各模块的命名空间。
 * @param {string} projectRoot 工程根目录，默认当前工作目录
 */
export async function loadProjectModules(projectRoot = process.cwd()) {
  const srcRoot = join(projectRoot, 'entry', 'src', 'main', 'ets')
  const outDir = join(projectRoot, '.sim-cache')

  const typeNames = collectTypeNames(srcRoot)
  rmSync(outDir, { recursive: true, force: true })
  mkdirSync(outDir, { recursive: true })
  writeFileSync(join(outDir, 'kit-stub.ts'), KIT_STUB, 'utf8')

  for (const relative of SOURCES) {
    const source = readFileSync(join(srcRoot, relative), 'utf8')
    const target = join(outDir, basename(relative).replace(/\.ets$/, '.ts'))
    writeFileSync(target, rewrite(source, typeNames), 'utf8')
  }

  const load = (name) => import(pathToFileURL(join(outDir, `${name}.ts`)).href)

  const [bkt, evidence, placement, scheduler, catalog, bank, modules, models, selfTest, content, vocab] =
    await Promise.all([
      load('BKTService'),
      load('EvidenceModel'),
      load('PlacementSelector'),
      load('AdaptiveExerciseScheduler'),
      load('KnowledgeCatalog'),
      load('ExerciseBank'),
      load('ModuleCatalog'),
      load('LearningModels'),
      load('AlgorithmSelfTest'),
      load('ContentPackService'),
      load('VocabularyData')
    ])

  return { bkt, evidence, placement, scheduler, catalog, bank, modules, models, selfTest, content, vocab }
}
