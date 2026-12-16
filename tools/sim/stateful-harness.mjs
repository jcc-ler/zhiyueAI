/**
 * 知跃 AI - 有状态仿真加载器
 *
 * 与 load-arkts.mjs 的区别：它把鸿蒙 preferences 换成一个"内存版、可注入故障"的实现，
 * 因此可以测试依赖存储的服务（提交链、数据迁移、内容包）。
 *
 * 用法：
 *   import { loadStatefulProject } from './stateful-harness.mjs'
 *   const { modules, stub } = await loadStatefulProject(['services/AnswerSubmissionService.ets'])
 *
 * 注意：生成目录是 .sim-cache-stateful，与 load-arkts 的 .sim-cache 互不干扰。
 */

import { readFileSync, writeFileSync, mkdirSync, rmSync } from 'node:fs'
import { join, basename } from 'node:path'
import { pathToFileURL } from 'node:url'

const BASE_SOURCES = [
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
  'services/LearningDataService.ets',
  'services/PracticeService.ets',
  'services/GoalService.ets',
  'services/DataWriteLock.ets',
  'services/LlmGuard.ets',
  'config/TrustedPublishers.ets',
  'algorithms/HashUtil.ets',
  'services/ContentPackService.ets'
]

const KIT_STUB = `
const stores = new Map()

// 故障注入：只让指定 key 的 put 失败若干次，用来模拟"写到一半断电"
export const storeControl = {
  failOnKey: '',
  failCount: 0
}

export function resetStores() {
  stores.clear()
}

// 直接铺一份"旧版本数据"，用于迁移测试
export function seedStore(name, entries) {
  const map = new Map()
  for (const key of Object.keys(entries)) {
    map.set(key, entries[key])
  }
  stores.set(name, map)
}

export const preferences = {
  getPreferences: async (_context, name) => {
    if (!stores.has(name)) {
      stores.set(name, new Map())
    }
    const map = stores.get(name)
    return {
      get: async (key, def) => (map.has(key) ? map.get(key) : def),
      getAll: async () => {
        const out = {}
        for (const [key, value] of map) {
          out[key] = value
        }
        return out
      },
      put: async (key, value) => {
        if (storeControl.failOnKey === key && storeControl.failCount > 0) {
          storeControl.failCount -= 1
          throw new Error('mock write failure on ' + key)
        }
        map.set(key, value)
      },
      delete: async (key) => { map.delete(key) },
      flush: async () => {}
    }
  }
}
export const common = {}
export const BusinessError = class BusinessError extends Error {}
export const promptAction = { showToast: () => {} }
export const router = { pushUrl: async () => {}, back: () => {} }
// 导师服务会 import 网络模块；自检只跑本地检索，不需要真实请求
// 测试控制：队列里放了响应就走队列，否则保持原行为（HTTP 500）
export const httpControl = {
  requests: [],
  responses: []
}

export const http = {
  RequestMethod: { POST: 'POST' },
  HttpDataType: { STRING: 0 },
  createHttp: () => ({
    request: async (url, options) => {
      httpControl.requests.push({ url, options })
      if (httpControl.responses.length > 0) {
        return httpControl.responses.shift()
      }
      return { responseCode: 500, result: '{}' }
    },
    destroy: () => {}
  })
}

// AssetStoreKit 内存替身：支持 Key 的写入、查询、删除，便于测试“已配置云端”的分支。
const assetRows = []
function assetText(value) {
  return new globalThis.TextDecoder().decode(value)
}
const asset = {
  Tag: { ALIAS: 1, SECRET: 2, ACCESSIBILITY: 3, RETURN_TYPE: 4 },
  Accessibility: { DEVICE_FIRST_UNLOCKED: 1 },
  ReturnType: { ALL: 0 },
  add: async (attributes) => {
    const alias = assetText(attributes.get(1))
    const existing = assetRows.findIndex((row) => assetText(row.get(1)) === alias)
    if (existing >= 0) {
      assetRows[existing] = attributes
    } else {
      assetRows.push(attributes)
    }
  },
  query: async (query) => {
    const alias = assetText(query.get(1))
    return assetRows.filter((row) => assetText(row.get(1)) === alias)
  },
  remove: async (query) => {
    const alias = assetText(query.get(1))
    const before = assetRows.length
    for (let i = assetRows.length - 1; i >= 0; i--) {
      if (assetText(assetRows[i].get(1)) === alias) {
        assetRows.splice(i, 1)
      }
    }
    if (before === assetRows.length) {
      throw new Error('asset-not-found')
    }
  }
}
export { asset }

export const util = {
  TextEncoder: {
    create: () => ({ encodeInto: (value) => new globalThis.TextEncoder().encode(value) })
  },
  TextDecoder: {
    create: () => ({ decodeToString: (value) => new globalThis.TextDecoder().decode(value) })
  }
}
`

function collectTypeNames(srcRoot, sources) {
  const names = new Set()
  for (const relative of sources) {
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
 * 加载工程源码（真实 .ets）到 Node。
 * @param {string[]} extraSources 额外要加载的文件（相对 entry/src/main/ets）
 * @param {string} projectRoot
 */
export async function loadStatefulProject(extraSources = [], projectRoot = process.cwd()) {
  const srcRoot = join(projectRoot, 'entry', 'src', 'main', 'ets')
  const outDir = join(projectRoot, '.sim-cache-stateful')
  const sources = BASE_SOURCES.concat(extraSources)

  const typeNames = collectTypeNames(srcRoot, sources)
  rmSync(outDir, { recursive: true, force: true })
  mkdirSync(outDir, { recursive: true })
  writeFileSync(join(outDir, 'kit-stub.ts'), KIT_STUB, 'utf8')

  for (const relative of sources) {
    const source = readFileSync(join(srcRoot, relative), 'utf8')
    const target = join(outDir, basename(relative).replace(/\.ets$/, '.ts'))
    writeFileSync(target, rewrite(source, typeNames), 'utf8')
  }

  const load = (name) => import(pathToFileURL(join(outDir, `${name}.ts`)).href)
  const names = [
    'BKTService', 'PracticeService', 'LearningDataService', 'ContentPackService',
    'ExerciseBank', 'KnowledgeCatalog', 'LearningModels', 'AdaptiveExerciseScheduler',
    'GoalService'
  ]
  const loaded = await Promise.all(names.map((name) => load(name)))

  const modules = {}
  for (let i = 0; i < names.length; i++) {
    modules[names[i]] = loaded[i]
  }
  for (const relative of extraSources) {
    const name = basename(relative).replace(/\.ets$/, '')
    modules[name] = await load(name)
  }
  const stub = await load('kit-stub')
  return { modules, stub }
}
