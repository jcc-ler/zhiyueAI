#!/usr/bin/env node
/**
 * 知跃 AI - 大模型题库离线生成流水线
 *
 * 流程：按知识点调用大模型生成题目 -> 结构校验 -> 去重 -> 产出内置题库文件与质检报告。
 * 校验不通过的题不会进入产物，保证 BKT 证据链干净。
 *
 * 用法：
 *   node tools/llm/gen-questions.mjs --dry-run            # 离线样例，验证流水线
 *   node tools/llm/gen-questions.mjs --count=3            # 真实调用（需要环境变量）
 *   node tools/llm/gen-questions.mjs --kp=grammar-past-simple --count=5
 *
 * 环境变量（OpenAI 兼容接口）：
 *   LLM_API_BASE   默认 https://api.openai.com/v1
 *   LLM_API_KEY    真实生成必填
 *   LLM_MODEL      默认 gpt-4o-mini
 *
 * 也可以在 tools/llm/config.json 中配置（已被 .gitignore 忽略）：
 *   { "apiBase": "https://api.openai.com/v1", "apiKey": "sk-...", "model": "gpt-4o-mini" }
 * 环境变量优先级高于本地配置文件。
 *
 * 产物（默认 tools/llm/out）：
 *   generated-questions.json   校验通过的题目
 *   generated-bank.ets         可直接放进 entry/src/main/ets/models/ 的题库文件
 *   generation-report.json     生成 / 通过 / 拒绝与拒绝原因
 *
 * 可选参数：
 *   --out=<dir>   指定产物目录
 *   --install     把 generated-bank.ets 直接写到 entry/src/main/ets/models/GeneratedBank.ets
 */

import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { loadProjectModules } from '../sim/load-arkts.mjs'

const PROJECT_ROOT = resolve(process.cwd())
const CONFIG_PATH = join(PROJECT_ROOT, 'tools', 'llm', 'config.json')

function loadLocalConfig() {
  if (!existsSync(CONFIG_PATH)) {
    return {}
  }
  try {
    const parsed = JSON.parse(readFileSync(CONFIG_PATH, 'utf8'))
    return parsed !== null && typeof parsed === 'object' ? parsed : {}
  } catch (error) {
    console.warn('读取 tools/llm/config.json 失败，将忽略：', error.message)
    return {}
  }
}

const LOCAL_CONFIG = loadLocalConfig()
const API_BASE = (process.env.LLM_API_BASE || LOCAL_CONFIG.apiBase ||
  'https://api.openai.com/v1').replace(/\/$/, '')
const API_KEY = process.env.LLM_API_KEY || LOCAL_CONFIG.apiKey || ''
const MODEL = process.env.LLM_MODEL || LOCAL_CONFIG.model || 'gpt-4o-mini'

function parseArgs(argv) {
  const options = {
    count: 3,
    kp: 'all',
    dryRun: false,
    install: false,
    out: join(PROJECT_ROOT, 'tools', 'llm', 'out')
  }
  for (const raw of argv) {
    if (raw === '--dry-run') {
      options.dryRun = true
    } else if (raw === '--install') {
      options.install = true
    } else if (raw.startsWith('--count=')) {
      const value = Number.parseInt(raw.slice('--count='.length), 10)
      if (Number.isFinite(value) && value > 0) {
        options.count = value
      }
    } else if (raw.startsWith('--kp=')) {
      options.kp = raw.slice('--kp='.length)
    } else if (raw.startsWith('--out=')) {
      options.out = resolve(PROJECT_ROOT, raw.slice('--out='.length))
    } else if (raw === '--help' || raw === '-h') {
      printHelp()
      process.exit(0)
    }
  }
  return options
}

function printHelp() {
  console.log('用法：node tools/llm/gen-questions.mjs [--dry-run] [--count=3] [--kp=all|id1,id2] [--out=dir] [--install]')
  console.log('环境变量：LLM_API_BASE / LLM_API_KEY / LLM_MODEL')
}

function normalizeStem(stem) {
  return String(stem)
    .toLowerCase()
    .replace(/[\s，。？！、；：,.?!;:'"“”‘’()（）]/g, '')
}

function extractJsonArray(text) {
  const start = text.indexOf('[')
  const end = text.lastIndexOf(']')
  if (start < 0 || end <= start) {
    return null
  }
  try {
    return JSON.parse(text.slice(start, end + 1))
  } catch (error) {
    return null
  }
}

function buildPrompt(point, count, difficultyHint) {
  return [
    `请为英语语法知识点「${point.name}」（${point.shortName}）生成 ${count} 道单选题。`,
    `知识点说明：${point.description}`,
    `要求：`,
    `1. 每题 4 个选项，只有一个正确答案；`,
    `2. 难度 1-3，整体以 ${difficultyHint} 为主；`,
    `3. 解析要说明为什么选这个答案，80 字以内；`,
    `4. 题干使用中文指令 + 英文例句，不要出现重复题目；`,
    `5. estimatedSeconds 为预估作答秒数（20-90）。`,
    `只输出 JSON，格式：`,
    `{"questions":[{"stem":"...","options":["A","B","C","D"],"answerIndex":0,"explanation":"...","difficulty":2,"estimatedSeconds":40}]}`
  ].join('\n')
}

async function requestQuestions(point, count) {
  const base = API_BASE
  const key = API_KEY
  const model = MODEL
  if (!key) {
    throw new Error('缺少 LLM_API_KEY，无法调用大模型；可先用 --dry-run 验证流水线')
  }

  const payload = {
    model,
    temperature: 0.7,
    messages: [
      {
        role: 'system',
        content: '你是一名严谨的英语语法教研老师，只输出可被 JSON.parse 解析的内容。'
      },
      { role: 'user', content: buildPrompt(point, count, '中等难度') }
    ]
  }

  const response = await fetch(`${base}/chat/completions`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${key}`
    },
    body: JSON.stringify(payload)
  })

  if (!response.ok) {
    throw new Error(`模型调用失败：HTTP ${response.status} ${await response.text()}`)
  }

  const body = await response.json()
  const content = body?.choices?.[0]?.message?.content
  if (typeof content !== 'string') {
    throw new Error('模型返回内容为空')
  }

  const parsed = extractJsonArray(content)
  if (!Array.isArray(parsed)) {
    throw new Error('模型返回不是合法 JSON 数组')
  }
  return { questions: parsed }
}

function dryRunQuestions(point, count) {
  const questions = []
  for (let i = 0; i < count; i++) {
    questions.push({
      stem: `【离线样例 ${i + 1}】关于「${point.name}」，下列哪一项描述是正确的？`,
      options: [
        `${point.shortName}：${point.description.slice(0, 24)}…`,
        '该知识点与英语语法无关',
        '该知识点只考查单词拼写',
        '以上说法都不正确'
      ],
      answerIndex: 0,
      explanation: `正确选项对应知识点说明：${point.description} 本題为离线样例，仅用于验证生成、校验与入库流水线。`,
      difficulty: (i % 3) + 1,
      estimatedSeconds: 40
    })
  }
  return { questions }
}

function validateQuestion(raw, pointId, existingStems) {
  if (raw === null || typeof raw !== 'object') {
    return { ok: false, reason: 'not_object', detail: '题目不是对象' }
  }

  const stem = typeof raw.stem === 'string' ? raw.stem.trim() : ''
  if (stem.length < 8) {
    return { ok: false, reason: 'short_stem', detail: '题干过短', stem }
  }

  if (!Array.isArray(raw.options)) {
    return { ok: false, reason: 'missing_options', detail: '缺少选项数组', stem }
  }
  const options = raw.options.map((item) => String(item).trim())
  if (options.length < 3 || options.length > 6) {
    return { ok: false, reason: 'options_count', detail: `选项数量异常：${options.length}`, stem }
  }
  if (options.some((item) => item.length === 0)) {
    return { ok: false, reason: 'empty_option', detail: '存在空选项', stem }
  }
  if (new Set(options).size !== options.length) {
    return { ok: false, reason: 'duplicate_option', detail: '选项重复', stem }
  }

  const answerIndex = Number(raw.answerIndex)
  if (!Number.isInteger(answerIndex) || answerIndex < 0 || answerIndex >= options.length) {
    return { ok: false, reason: 'answer_index', detail: '答案下标越界', stem }
  }

  const explanation = typeof raw.explanation === 'string' ? raw.explanation.trim() : ''
  if (explanation.length < 10) {
    return { ok: false, reason: 'short_explanation', detail: '解析过短', stem }
  }

  const difficulty = Number(raw.difficulty)
  if (!Number.isInteger(difficulty) || difficulty < 1 || difficulty > 3) {
    return { ok: false, reason: 'difficulty_range', detail: '难度不在 1-3', stem }
  }

  const normalized = normalizeStem(stem)
  if (existingStems.has(normalized)) {
    return { ok: false, reason: 'duplicate_stem', detail: '题干与已有题目重复', stem }
  }

  const estimatedSeconds = Number(raw.estimatedSeconds)
  return {
    ok: true,
    exercise: {
      knowledgePointId: pointId,
      difficulty,
      stem,
      options,
      answerIndex,
      explanation,
      estimatedSeconds: Number.isFinite(estimatedSeconds)
        ? Math.max(15, Math.min(120, Math.round(estimatedSeconds)))
        : 40
    }
  }
}

function buildEtsFile(exercises) {
  const body = JSON.stringify(exercises, null, 2)
  return [
    '/**',
    ' * 大模型离线生成的题库（由 tools/llm/gen-questions.mjs 自动生成，请勿手改）',
    ' *',
    ' * 这些题目已经通过结构校验与去重，可直接导入 ExerciseBank。',
    ' */',
    "import { Exercise } from './ExerciseBank'",
    '',
    `export const LLM_GENERATED_EXERCISES: Exercise[] = ${body}`,
    ''
  ].join('\n')
}

async function main() {
  const options = parseArgs(process.argv.slice(2))
  const modules = await loadProjectModules(PROJECT_ROOT)
  const points = modules.catalog.KNOWLEDGE_POINTS

  let selected = points
  if (options.kp !== 'all') {
    const wanted = new Set(options.kp.split(',').map((item) => item.trim()))
    selected = points.filter((point) => wanted.has(point.id))
    if (selected.length === 0) {
      throw new Error(`没有匹配的知识点：${options.kp}`)
    }
  }

  const existingStems = new Set()
  for (const point of points) {
    const pool = modules.bank.getExercisesForKnowledgePoint(point.id)
    for (const exercise of pool) {
      existingStems.add(normalizeStem(exercise.stem))
    }
  }

  const accepted = []
  const outputPath = join(options.out, 'generated-questions.json')
  if (existsSync(outputPath)) {
    try {
      const previous = JSON.parse(readFileSync(outputPath, 'utf8'))
      if (Array.isArray(previous)) {
        for (const item of previous) {
          accepted.push(item)
          existingStems.add(normalizeStem(item.stem))
        }
        console.log(`已加载历史产物 ${previous.length} 题，本次将在其基础上追加。`)
      }
    } catch (error) {
      console.warn('读取历史产物失败，将忽略：', error.message)
    }
  }

  const useDryRun = options.dryRun || !API_KEY
  if (!options.dryRun && !API_KEY) {
    console.log('未检测到 LLM_API_KEY 或 tools/llm/config.json，自动切换为 --dry-run 模式。')
  }

  const report = {
    generated: 0,
    accepted: 0,
    rejected: 0,
    byReason: {},
    samples: []
  }

  for (const point of selected) {
    console.log(`\n[${point.id}] ${point.name} · 目标 ${options.count} 题`)
    let result
    try {
      result = useDryRun
        ? dryRunQuestions(point, options.count)
        : await requestQuestions(point, options.count)
    } catch (error) {
      console.error(`  调用失败：${error.message}`)
      report.rejected += 1
      report.byReason.request_failed = (report.byReason.request_failed || 0) + 1
      if (report.samples.length < 5) {
        report.samples.push({
          id: point.id,
          reason: 'request_failed',
          stem: '',
          detail: error.message
        })
      }
      continue
    }

    const questions = Array.isArray(result.questions) ? result.questions : []
    report.generated += questions.length
    let nextIndex = accepted.filter((item) => item.knowledgePointId === point.id).length

    for (const raw of questions) {
      const checked = validateQuestion(raw, point.id, existingStems)
      if (!checked.ok) {
        report.rejected += 1
        report.byReason[checked.reason] = (report.byReason[checked.reason] || 0) + 1
        if (report.samples.length < 5) {
          report.samples.push({
            id: point.id,
            reason: checked.reason,
            stem: checked.stem || '',
            detail: checked.detail
          })
        }
        continue
      }

      nextIndex += 1
      const exercise = checked.exercise
      exercise.id = `llm-${point.id}-${nextIndex}`
      accepted.push(exercise)
      existingStems.add(normalizeStem(exercise.stem))
      report.accepted += 1
    }
    console.log(`  生成 ${questions.length} 题，累计通过 ${report.accepted} 题`)
  }

  mkdirSync(options.out, { recursive: true })
  writeFileSync(outputPath, JSON.stringify(accepted, null, 2), 'utf8')
  writeFileSync(
    join(options.out, 'generation-report.json'),
    JSON.stringify(report, null, 2),
    'utf8'
  )
  writeFileSync(join(options.out, 'generated-bank.ets'), buildEtsFile(accepted), 'utf8')

  if (options.install) {
    const installPath = join(
      PROJECT_ROOT,
      'entry', 'src', 'main', 'ets', 'models', 'GeneratedBank.ets'
    )
    writeFileSync(installPath, buildEtsFile(accepted), 'utf8')
    console.log(`\n已写入 ${installPath}`)
  }

  console.log('\n===== 生成报告 =====')
  console.log(`模式：${useDryRun ? 'dry-run（离线样例）' : '真实模型调用'}`)
  console.log(`生成 ${report.generated} 题 · 通过 ${report.accepted} 题 · 拒绝 ${report.rejected} 题`)
  const reasons = Object.keys(report.byReason)
  if (reasons.length > 0) {
    console.log('拒绝原因：')
    for (const reason of reasons) {
      console.log(`  - ${reason}: ${report.byReason[reason]}`)
    }
  }
  console.log(`产物目录：${options.out}`)
  if (!options.install) {
    console.log('如需直接接入 App：把 out/generated-bank.ets 复制到 entry/src/main/ets/models/GeneratedBank.ets，')
    console.log('或在命令后加 --install 自动写入。')
  }
}

main().catch((error) => {
  console.error(error)
  process.exit(1)
})
