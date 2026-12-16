/**
 * 知跃 AI - 真人实验数据分析（P0-03）
 *
 * 这个脚本只处理"已经脱敏的真人作答数据"，不会生成任何假数据。
 * 没有数据文件时，它打印数据字典和采集说明并正常退出（退出码 0），
 * 方便直接接进构建自检；有数据时输出分组指标与校准曲线。
 *
 * 用法（工程根目录）：
 *   node tools/experiment/analyze.mjs
 *   node tools/experiment/analyze.mjs --input tools/experiment/data/answers.csv
 *   node tools/experiment/analyze.mjs --demo     # 用合成数据跑通格式（输出会标注"合成演示"）
 *
 * 计算的口径：
 *   · Brier Score = mean((p - y)^2)，越小越好；p 是作答前模型预测的"答对概率"
 *   · Log Loss    = -mean(y·ln p + (1-y)·ln(1-p))
 *   · 校准分桶     = 每 10% 预测概率一桶，比较"平均预测"与"实际正确率"
 *   · 置信区间     = bootstrap 1000 次重采样（对学习者重采样，避免同人重复计数）
 */

import { readFileSync, existsSync } from 'node:fs'
import { join } from 'node:path'

const PROJECT_ROOT = process.cwd()
const DEFAULT_INPUT = join(PROJECT_ROOT, 'tools', 'experiment', 'data', 'answers.csv')

const REQUIRED_COLUMNS = [
  'user_id', 'group', 'knowledge_point_id', 'exercise_id',
  'difficulty', 'predicted_p', 'is_correct', 'duration_ms',
  'retest_days', 'retest_correct', 'timestamp'
]

function parseArgs(argv) {
  const args = { input: DEFAULT_INPUT, demo: false }
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--input' && argv[i + 1] !== undefined) {
      args.input = argv[i + 1]
      i++
    } else if (argv[i] === '--demo') {
      args.demo = true
    }
  }
  return args
}

function parseCsv(text) {
  const lines = text.split(/\r?\n/).filter((line) => line.trim().length > 0)
  if (lines.length === 0) {
    return { header: [], rows: [] }
  }
  const header = lines[0].split(',').map((cell) => cell.trim())
  const rows = []
  for (let i = 1; i < lines.length; i++) {
    const cells = lines[i].split(',')
    const row = {}
    for (let c = 0; c < header.length; c++) {
      row[header[c]] = (cells[c] === undefined ? '' : cells[c]).trim()
    }
    rows.push(row)
  }
  return { header, rows }
}

function checkColumns(header) {
  const missing = REQUIRED_COLUMNS.filter((name) => header.indexOf(name) < 0)
  return missing
}

function toNumber(value, fallback) {
  const n = Number(value)
  return Number.isFinite(n) ? n : fallback
}

function brier(records) {
  if (records.length === 0) return 0
  let sum = 0
  for (const r of records) {
    const diff = r.p - r.y
    sum += diff * diff
  }
  return sum / records.length
}

function logLoss(records) {
  if (records.length === 0) return 0
  const eps = 1e-6
  let sum = 0
  for (const r of records) {
    const p = Math.min(1 - eps, Math.max(eps, r.p))
    sum += -(r.y * Math.log(p) + (1 - r.y) * Math.log(1 - p))
  }
  return sum / records.length
}

function accuracy(records) {
  if (records.length === 0) return 0
  let correct = 0
  for (const r of records) {
    if (r.y === 1) correct++
  }
  return correct / records.length
}

function accuracyStd(records) {
  const p = accuracy(records)
  return Math.sqrt(p * (1 - p) / Math.max(1, records.length))
}

function groupBy(records, keyFn) {
  const map = new Map()
  for (const r of records) {
    const key = keyFn(r)
    if (!map.has(key)) map.set(key, [])
    map.get(key).push(r)
  }
  return map
}

function bootstrapCI(recordsA, recordsB, rounds) {
  const diffs = []
  const byUserA = groupBy(recordsA, (r) => r.user)
  const byUserB = groupBy(recordsB, (r) => r.user)
  const usersA = Array.from(byUserA.keys())
  const usersB = Array.from(byUserB.keys())
  for (let i = 0; i < rounds; i++) {
    const sampleA = []
    const sampleB = []
    for (let k = 0; k < usersA.length; k++) {
      const picked = usersA[Math.floor(Math.random() * usersA.length)]
      sampleA.push(...byUserA.get(picked))
    }
    for (let k = 0; k < usersB.length; k++) {
      const picked = usersB[Math.floor(Math.random() * usersB.length)]
      sampleB.push(...byUserB.get(picked))
    }
    diffs.push(brier(sampleA) - brier(sampleB))
  }
  diffs.sort((a, b) => a - b)
  return [diffs[Math.floor(rounds * 0.025)], diffs[Math.floor(rounds * 0.975)]]
}

function calibrationBins(records) {
  const bins = []
  for (let b = 0; b < 10; b++) {
    bins.push({ low: b / 10, high: (b + 1) / 10, n: 0, sumP: 0, sumY: 0 })
  }
  for (const r of records) {
    let index = Math.floor(r.p * 10)
    if (index < 0) index = 0
    if (index > 9) index = 9
    bins[index].n++
    bins[index].sumP += r.p
    bins[index].sumY += r.y
  }
  return bins
}

function printTemplateGuide() {
  console.log('')
  console.log('================ 真人实验数据分析（P0-03）================')
  console.log('未找到数据文件：' + DEFAULT_INPUT)
  console.log('')
  console.log('本脚本只分析真实、已脱敏的数据，不会用仿真数据代替真人结论。')
  console.log('采集到数据后，把 CSV 放到 tools/experiment/data/answers.csv 再运行。')
  console.log('')
  console.log('数据字典（列名必须完全一致）：')
  console.log('  user_id            匿名学习者编号（如 U001），不可包含姓名/学号')
  console.log('  group              实验组：A（固定题单）/ B（标准 BKT）/ C（EF-BKT + EGS）')
  console.log('  knowledge_point_id 知识点 ID，例如 grammar-past-simple')
  console.log('  exercise_id        题目 ID')
  console.log('  difficulty         题目难度 1~3')
  console.log('  predicted_p        作答前模型预测的答对概率（0~1）')
  console.log('  is_correct         本次是否答对（1/0）')
  console.log('  duration_ms        作答耗时（毫秒）')
  console.log('  retest_days        复测间隔（天，1/3/7），没有复测填 0')
  console.log('  retest_correct     复测是否答对（1/0），没有复测留空')
  console.log('  timestamp          作答时间（ISO8601）')
  console.log('')
  console.log('模板：tools/experiment/data/answers.template.csv')
  console.log('方案：docs/算法验证证据分层.md')
  console.log('运行完成后请把结果写入 docs/真人实验报告.md，并明确标注样本量。')
}

function demoRows() {
  // 合成数据只用于验证脚本能跑通，输出会明确标注"合成演示"
  const rows = []
  const groups = ['A', 'B', 'C']
  for (let u = 1; u <= 24; u++) {
    const group = groups[u % 3]
    const skill = 0.35 + (u % 5) * 0.1
    for (let q = 0; q < 20; q++) {
      const p = Math.min(0.95, Math.max(0.05, skill + (group === 'C' ? 0.04 : 0)))
      const y = Math.random() < p ? 1 : 0
      rows.push({
        user: 'U' + String(u).padStart(3, '0'),
        group: group,
        p: p,
        y: y,
        retestDays: q % 3 === 0 ? 7 : 0,
        retestCorrect: q % 3 === 0 ? (Math.random() < 0.75 ? 1 : 0) : ''
      })
    }
  }
  return rows
}

const args = parseArgs(process.argv.slice(2))
let records = []
let isDemo = false

if (args.demo) {
  isDemo = true
  records = demoRows()
} else if (existsSync(args.input)) {
  const { header, rows } = parseCsv(readFileSync(args.input, 'utf8'))
  const missing = checkColumns(header)
  if (missing.length > 0) {
    console.error('数据缺少列：' + missing.join(', '))
    process.exit(1)
  }
  for (const row of rows) {
    const p = toNumber(row.predicted_p, NaN)
    if (!Number.isFinite(p)) continue
    records.push({
      user: row.user_id,
      group: row.group,
      kp: row.knowledge_point_id,
      p: p,
      y: toNumber(row.is_correct, 0) === 1 ? 1 : 0,
      durationMs: toNumber(row.duration_ms, 0),
      retestDays: toNumber(row.retest_days, 0),
      retestCorrect: row.retest_correct === '' ? null : toNumber(row.retest_correct, 0)
    })
  }
} else {
  printTemplateGuide()
  process.exit(0)
}

console.log('')
console.log('================ 真人实验数据分析（P0-03）================')
if (isDemo) {
  console.log('注意：当前是 --demo 合成演示数据，结果不能写进实验报告。')
}

const users = new Set(records.map((r) => r.user))
console.log(`样本：${records.length} 条作答 / ${users.size} 名学习者`)

const byGroup = groupBy(records, (r) => r.group)
const orderedGroups = Array.from(byGroup.keys()).sort()
for (const group of orderedGroups) {
  const list = byGroup.get(group)
  const groupUsers = new Set(list.map((r) => r.user)).size
  console.log('')
  console.log(`[${group} 组] ${list.length} 条 / ${groupUsers} 人`)
  console.log(`  正确率        ${(accuracy(list) * 100).toFixed(1)}% ± ${(accuracyStd(list) * 100).toFixed(1)}pt`)
  console.log(`  Brier Score   ${brier(list).toFixed(4)}`)
  console.log(`  Log Loss      ${logLoss(list).toFixed(4)}`)

  const retest = list.filter((r) => r.retestDays > 0 && r.retestCorrect !== null)
  if (retest.length > 0) {
    const passed = retest.filter((r) => r.retestCorrect === 1).length
    console.log(`  复测正确率    ${(passed / retest.length * 100).toFixed(1)}%（${retest.length} 条复测）`)
  }

  const bins = calibrationBins(list)
  console.log('  校准分桶（预测区间 → 样本数 / 实际正确率）：')
  for (const bin of bins) {
    if (bin.n === 0) continue
    const predicted = bin.sumP / bin.n
    const actual = bin.sumY / bin.n
    console.log(`    ${(bin.low * 100).toFixed(0)}-${(bin.high * 100).toFixed(0)}%  ` +
      `n=${String(bin.n).padStart(3)}  预测 ${(predicted * 100).toFixed(0)}%  实际 ${(actual * 100).toFixed(0)}%`)
  }
}

// 组间对比：bootstrap 置信区间（对学习者重采样）
console.log('')
console.log('组间对比（Brier 差值，负值表示前一组更好）：')
for (let i = 0; i < orderedGroups.length; i++) {
  for (let j = i + 1; j < orderedGroups.length; j++) {
    const a = orderedGroups[i]
    const b = orderedGroups[j]
    const diff = brier(byGroup.get(a)) - brier(byGroup.get(b))
    const ci = bootstrapCI(byGroup.get(a), byGroup.get(b), 1000)
    const significant = ci[0] > 0 || ci[1] < 0
    console.log(`  ${a} − ${b} = ${diff.toFixed(4)}  [${ci[0].toFixed(4)}, ${ci[1].toFixed(4)}]` +
      `  ${significant ? '区间不含 0（可报告差异）' : '区间含 0（不能断言差异）'}`)
  }
}

console.log('')
console.log('提醒：')
console.log('  1. 小样本（<30 人/组）只能写"探索性结果"，不得写成"已验证有效"；')
console.log('  2. 组间差异必须同时报告置信区间与样本量；')
console.log('  3. 仿真结果（tools/sim）与真人结果分开报告，不得混写。')
console.log('==========================================================')
