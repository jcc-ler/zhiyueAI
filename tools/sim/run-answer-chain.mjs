/**
 * 知跃 AI - 答题提交链自检（P0-01 验收用）
 *
 * 这个脚本用 Node 直接加载真实的 ArkTS 服务源码（不是复制一份逻辑），
 * 只把鸿蒙的 preferences 换成一个"能注入故障"的内存存储，
 * 因此它验证的是真正上线的提交链行为：
 *
 *   A 正常 100 题：原始事件数 / BKT attempts / 曝光 / 错题 / 统计事件按业务规则对齐
 *   B 同一 eventId 重放 3 次：BKT、错题、曝光、统计都只计一次
 *   C 写入 BKT 前注入失败：返回 failed、事件留在待提交队列、重启恢复后只补记一次
 *   C2 BKT 已成功、写错题本失败：恢复时 BKT 不重复计分，只补错题本
 *   D 5 条作答并发提交：不丢事件、不重复计数（单写入队列生效）
 *   E 恢复后再次提交同一事件：返回 duplicate，不重复计分
 *
 * 用法（工程根目录）：node tools/sim/run-answer-chain.mjs
 */

import { readFileSync, writeFileSync, mkdirSync, rmSync } from 'node:fs'
import { join, basename } from 'node:path'
import { pathToFileURL } from 'node:url'

const PROJECT_ROOT = process.cwd()
const SRC_ROOT = join(PROJECT_ROOT, 'entry', 'src', 'main', 'ets')
const OUT_DIR = join(PROJECT_ROOT, '.sim-cache-answer')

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
  'services/LearningDataService.ets',
  'services/PracticeService.ets',
  'services/GoalService.ets',
  'services/DataWriteLock.ets',
  'services/AnswerSubmissionService.ets',
  'services/ContentPackService.ets'
]

// 有状态 + 可注入故障的 Preferences 替身。
// 故障注入只影响指定 key 的 put，用来模拟"写到一半断电"。
const KIT_STUB = `
const stores = new Map()

export const storeControl = {
  // 要让哪个 key 写失败；空字符串表示不注入
  failOnKey: '',
  // 还要失败几次（每次 put 消耗一次）
  failCount: 0,
  // 先放过多少次 put 再开始注入（用来精确打中某个阶段的检查点）
  skipPuts: 0
}

export const preferences = {
  getPreferences: async (_context, name) => {
    if (!stores.has(name)) {
      stores.set(name, new Map())
    }
    const map = stores.get(name)
    return {
      get: async (key, def) => (map.has(key) ? map.get(key) : def),
      put: async (key, value) => {
        if (storeControl.skipPuts > 0) {
          storeControl.skipPuts -= 1
        } else if (storeControl.failOnKey === key && storeControl.failCount > 0) {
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
`

function collectTypeNames() {
  const names = new Set()
  for (const relative of SOURCES) {
    const source = readFileSync(join(SRC_ROOT, relative), 'utf8')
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

async function loadModules() {
  const typeNames = collectTypeNames()
  rmSync(OUT_DIR, { recursive: true, force: true })
  mkdirSync(OUT_DIR, { recursive: true })
  writeFileSync(join(OUT_DIR, 'kit-stub.ts'), KIT_STUB, 'utf8')

  for (const relative of SOURCES) {
    const source = readFileSync(join(SRC_ROOT, relative), 'utf8')
    const target = join(OUT_DIR, basename(relative).replace(/\.ets$/, '.ts'))
    writeFileSync(target, rewrite(source, typeNames), 'utf8')
  }

  const load = (name) => import(pathToFileURL(join(OUT_DIR, `${name}.ts`)).href)
  const [bkt, practice, learningData, submission, stub, catalog] = await Promise.all([
    load('BKTService'),
    load('PracticeService'),
    load('LearningDataService'),
    load('AnswerSubmissionService'),
    load('kit-stub'),
    load('KnowledgeCatalog')
  ])
  return { bkt, practice, learningData, submission, stub, catalog }
}

const { bkt, practice, learningData, submission, stub, catalog } = await loadModules()

// 提交服务只把 context 透传给 preferences.getPreferences，用空对象即可
const context = { fake: true }
const CONTROL = stub.storeControl

let passed = 0
let failed = 0
function check(name, condition, detail) {
  if (condition) {
    passed++
    console.log(`[PASS] ${name}${detail === undefined ? '' : '  → ' + detail}`)
  } else {
    failed++
    console.log(`[FAIL] ${name}${detail === undefined ? '' : '  → ' + detail}`)
  }
}

function makeEvent(index, isCorrect, kpId, sessionId, timestamp) {
  return submission.buildAnswerEvent({
    sessionId: sessionId,
    eventType: 'exercise',
    exerciseId: 'ex-' + index,
    knowledgePointId: kpId,
    selectedIndex: isCorrect ? 1 : 0,
    isCorrect: isCorrect,
    durationMs: 3000 + index,
    expectedSeconds: 6,
    difficulty: 2,
    role: 'target',
    isReview: false,
    vocabWord: '',
    errorCause: isCorrect ? '' : 'tense',
    timestamp: timestamp,
    sessionDate: '2026-12-11'
  })
}

console.log('')
console.log('================ 答题提交链自检（P0-01）================')

// 故障注入期间服务会走 console.error 分支，这是预期行为，
// 暂时静音以免污染自检输出（失败仍由断言体现）。
const realConsoleError = console.error
function muteExpectedErrors() {
  console.error = () => {}
}
function restoreConsoleError() {
  console.error = realConsoleError
}

const grammarIds = catalog.getAllKnowledgePointIds()
const kpA = grammarIds[0]
const kpB = grammarIds[1]
const SESSION = 'sess-p0-01'
const BASE_TS = 1765000000000

// ---------- A 正常 100 题 ----------
let appliedCount = 0
let wrongExpected = 0
const events = []
for (let i = 0; i < 100; i++) {
  const isCorrect = i % 4 !== 0
  if (!isCorrect) {
    wrongExpected++
  }
  const event = makeEvent(i, isCorrect, i % 2 === 0 ? kpA : kpB, SESSION, BASE_TS + i * 1000)
  events.push(event)
  const result = await submission.submitAnswer(context, event)
  if (result.status === 'applied') {
    appliedCount++
  }
}

const statesAfter100 = await bkt.getAllBKTStates(context)
const attemptsA = statesAfter100[kpA] === undefined ? 0 : statesAfter100[kpA].attempts
const attemptsB = statesAfter100[kpB] === undefined ? 0 : statesAfter100[kpB].attempts
const exposures = await practice.loadExposures(context)
let exposureSum = 0
for (const key of Object.keys(exposures)) {
  exposureSum += exposures[key].timesSeen
}
const wrongBook = await practice.loadWrongBook(context)
let wrongCountSum = 0
for (const record of wrongBook) {
  wrongCountSum += record.wrongCount
}
const learningEvents = await learningData.getLearningEvents(context)
const rawEvents = await submission.loadRawAnswerEvents(context)
const pendingAfter100 = await submission.pendingAnswerCount(context)

console.log('[A] 正常答题 100 题')
check('A1 100 条作答全部 applied', appliedCount === 100, `${appliedCount} 条`)
check('A2 原始事件数 = 100', rawEvents.length === 100, `${rawEvents.length} 条`)
check('A3 待提交队列清空', pendingAfter100 === 0, `${pendingAfter100} 条待恢复`)
check('A4 BKT attempts 合计 = 100', attemptsA + attemptsB === 100, `${attemptsA} + ${attemptsB}`)
check('A5 曝光 timesSeen 合计 = 100', exposureSum === 100, `${exposureSum} 次`)
check('A6 错题次数 = 答错次数', wrongCountSum === wrongExpected, `${wrongCountSum} = ${wrongExpected}`)
check('A7 统计事件 = 100', learningEvents.length === 100, `${learningEvents.length} 条`)

// ---------- B 同一 eventId 重放 3 次 ----------
const replayTarget = events[1]
const eventsBeforeReplay = learningEvents.length
const rawBeforeReplay = rawEvents.length
const replayStatuses = []
for (let i = 0; i < 3; i++) {
  const result = await submission.submitAnswer(context, replayTarget)
  replayStatuses.push(result.status)
}
const afterReplayStates = await bkt.getAllBKTStates(context)
const afterReplayEvents = await learningData.getLearningEvents(context)
const afterReplayRaw = await submission.loadRawAnswerEvents(context)
const exposuresAfter = await practice.loadExposures(context)
let exposureSumAfter = 0
for (const key of Object.keys(exposuresAfter)) {
  exposureSumAfter += exposuresAfter[key].timesSeen
}

console.log('[B] 同一 eventId 重放 3 次')
check('B1 三次重放都返回 duplicate', replayStatuses.join(',') === 'duplicate,duplicate,duplicate',
  replayStatuses.join(','))
check('B2 BKT attempts 未变化',
  afterReplayStates[kpA].attempts + afterReplayStates[kpB].attempts === 100,
  `${afterReplayStates[kpA].attempts} + ${afterReplayStates[kpB].attempts}`)
check('B3 曝光次数未变化', exposureSumAfter === exposureSum, `${exposureSumAfter}`)
check('B4 统计事件未变化', afterReplayEvents.length === eventsBeforeReplay,
  `${afterReplayEvents.length} 条`)
check('B5 原始日志未重复追加', afterReplayRaw.length === rawBeforeReplay,
  `${afterReplayRaw.length} 条`)

// ---------- C 写入 BKT 前注入失败 → 重启恢复 ----------
const failEvent = makeEvent(100, false, kpA, SESSION, BASE_TS + 100 * 1000)
muteExpectedErrors()
CONTROL.failOnKey = 'bkt_knowledge_states'
CONTROL.failCount = 1
const failedResult = await submission.submitAnswer(context, failEvent)
CONTROL.failOnKey = ''
CONTROL.failCount = 0
restoreConsoleError()

const pendingAfterFail = await submission.pendingAnswerCount(context)
const attemptsAfterFail = (await bkt.getBKTState(context, kpA)).attempts

console.log('[C] 写入 BKT 前注入失败')
check('C1 失败被显式返回（不静默成功）', failedResult.status === 'failed',
  `${failedResult.status} / ${failedResult.failure === undefined ? 'no-failure' : failedResult.failure.code}`)
check('C2 事件进入待提交队列', pendingAfterFail === 1, `${pendingAfterFail} 条`)
check('C3 失败时 BKT 未被计分', attemptsAfterFail === 50, `${attemptsAfterFail}`)

const recovered = await submission.recoverPendingAnswers(context)
const pendingAfterRecover = await submission.pendingAnswerCount(context)
const attemptsAfterRecover = (await bkt.getBKTState(context, kpA)).attempts
const wrongAfterRecover = await practice.loadWrongBook(context)
let wrongSumAfterRecover = 0
for (const record of wrongAfterRecover) {
  wrongSumAfterRecover += record.wrongCount
}

console.log('[C] 冷启动恢复')
check('C4 恢复成功 1 条', recovered === 1, `${recovered} 条`)
check('C5 队列已清空', pendingAfterRecover === 0, `${pendingAfterRecover} 条`)
check('C6 恢复后 BKT 只补记一次', attemptsAfterRecover === attemptsAfterFail + 1,
  `${attemptsAfterFail} → ${attemptsAfterRecover}`)
check('C7 恢复后错题只补记一次', wrongSumAfterRecover === wrongExpected + 1,
  `${wrongSumAfterRecover} = ${wrongExpected} + 1`)

// ---------- C2 在 BKT 已成功、写错题本时失败 ----------
// 对应验收条目"写入事件后失败"：BKT 已经计过分，恢复时不能重复计分，
// 只能把还没完成的错题本补上。
const attemptsBeforeWrongFail = attemptsAfterRecover
const wrongBeforeWrongFail = wrongSumAfterRecover
const wrongFailEvent = makeEvent(101, false, kpA, SESSION, BASE_TS + 101 * 1000)
muteExpectedErrors()
CONTROL.failOnKey = 'wrong_book'
CONTROL.failCount = 1
const wrongFailResult = await submission.submitAnswer(context, wrongFailEvent)
CONTROL.failOnKey = ''
CONTROL.failCount = 0
restoreConsoleError()
const pendingAfterWrongFail = await submission.pendingAnswerCount(context)
const attemptsAfterWrongFail = (await bkt.getBKTState(context, kpA)).attempts

console.log('[C2] BKT 已成功后写错题本失败')
check('C2-1 返回 failed', wrongFailResult.status === 'failed', wrongFailResult.status)
check('C2-2 事件进入待恢复队列', pendingAfterWrongFail === 1, `${pendingAfterWrongFail} 条`)
check('C2-3 失败前 BKT 已计分 +1', attemptsAfterWrongFail === attemptsBeforeWrongFail + 1,
  `${attemptsBeforeWrongFail} → ${attemptsAfterWrongFail}`)

const recoveredWrong = await submission.recoverPendingAnswers(context)
const attemptsAfterWrongRecover = (await bkt.getBKTState(context, kpA)).attempts
const wrongAfterWrongRecover = await practice.loadWrongBook(context)
let wrongSumAfterWrongRecover = 0
for (const record of wrongAfterWrongRecover) {
  wrongSumAfterWrongRecover += record.wrongCount
}
check('C2-4 恢复成功 1 条', recoveredWrong === 1, `${recoveredWrong} 条`)
check('C2-5 恢复时 BKT 不重复计分', attemptsAfterWrongRecover === attemptsAfterWrongFail,
  `${attemptsAfterWrongFail} → ${attemptsAfterWrongRecover}`)
check('C2-6 恢复后错题补记一次', wrongSumAfterWrongRecover === wrongBeforeWrongFail + 1,
  `${wrongBeforeWrongFail} → ${wrongSumAfterWrongRecover}`)

// ---------- D 5 条作答并发提交 ----------
const eventsBeforeConcurrent = (await learningData.getLearningEvents(context)).length
const concurrent = []
for (let i = 0; i < 5; i++) {
  concurrent.push(makeEvent(200 + i, true, kpB, 'sess-concurrent', BASE_TS + 200000 + i * 1000))
}
const concurrentResults = await Promise.all(
  concurrent.map((event) => submission.submitAnswer(context, event))
)
const concurrentApplied = concurrentResults.filter((item) => item.status === 'applied').length
const attemptsBAfterConcurrent = (await bkt.getBKTState(context, kpB)).attempts
const eventCountAfterConcurrent = (await learningData.getLearningEvents(context)).length

console.log('[D] 5 条作答并发提交')
check('D1 5 条全部 applied', concurrentApplied === 5, `${concurrentApplied} / 5`)
check('D2 BKT attempts 增加 5', attemptsBAfterConcurrent === attemptsB + 5,
  `${attemptsB} → ${attemptsBAfterConcurrent}`)
check('D3 统计事件增加 5', eventCountAfterConcurrent === eventsBeforeConcurrent + 5,
  `${eventsBeforeConcurrent} → ${eventCountAfterConcurrent}`)

// ---------- E 恢复后的同一事件再次提交 ----------
const duplicateAfterRecover = await submission.submitAnswer(context, failEvent)
const attemptsAfterDuplicate = (await bkt.getBKTState(context, kpA)).attempts
console.log('[E] 恢复后再提交同一事件')
check('E1 返回 duplicate', duplicateAfterRecover.status === 'duplicate', duplicateAfterRecover.status)
check('E2 BKT attempts 不再增加', attemptsAfterDuplicate === attemptsAfterWrongRecover,
  `${attemptsAfterDuplicate}`)

// ---------------------------------------------------------------------------
// 第二版任务书 P0-01：阶段检查点、乱序保护、1000 条混合故障重放一致性
// ---------------------------------------------------------------------------

function injectOnce(key, skipPuts = 0) {
  CONTROL.failOnKey = key
  CONTROL.failCount = 1
  CONTROL.skipPuts = skipPuts
}

function clearInject() {
  CONTROL.failOnKey = ''
  CONTROL.failCount = 0
  CONTROL.skipPuts = 0
}

async function exerciseStats(exerciseId) {
  const exposures = await practice.loadExposures(context)
  const records = await practice.loadWrongBook(context)
  let wrong = 0
  for (const record of records) {
    if (record.exerciseId === exerciseId) {
      wrong = record.wrongCount
    }
  }
  return {
    seen: exposures[exerciseId] === undefined ? 0 : exposures[exerciseId].timesSeen,
    wrong: wrong
  }
}

// 清空队列（前面用例可能留下记录），保证 F 段从干净状态开始
await submission.recoverPendingAnswers(context)

// ---------- F 各阶段"成功但检查点没写"的强杀恢复 ----------
// puts 顺序（普通语法题）：
//   1 原始日志 2 队列 3 检查点raw 4 BKT状态 5 检查点bkt
//   6 曝光 7 检查点exposure 8 错题 9 检查点wrong 10 统计 11 检查点stats
const stageCases = [
  { name: 'BKT 后', key: 'answer_event_progress', skip: 4 },
  { name: '曝光后', key: 'answer_event_progress', skip: 6 },
  { name: '错题后', key: 'answer_event_progress', skip: 8 },
  { name: '统计后', key: 'answer_event_progress', skip: 10 }
]

console.log('[F] 阶段检查点写入失败后的恢复')
for (let i = 0; i < stageCases.length; i++) {
  const item = stageCases[i]
  const kpId = i % 2 === 0 ? kpA : kpB
  const exerciseId = 'ex-stage-' + i
  const event = makeEvent(300 + i, i !== 2, kpId, 'sess-stage', BASE_TS + 300000 + i * 1000)
  event.exerciseId = exerciseId

  const beforeAttempts = (await bkt.getBKTState(context, kpId)).attempts
  const beforeStats = await exerciseStats(exerciseId)

  injectOnce(item.key, item.skip)
  const failed = await submission.submitAnswer(context, event)
  clearInject()
  const pending = await submission.pendingAnswerCount(context)
  const recovered = pending > 0 ? await submission.recoverPendingAnswers(context) : 0
  const afterAttempts = (await bkt.getBKTState(context, kpId)).attempts
  const afterStats = await exerciseStats(exerciseId)

  check(`F${i + 1} ${item.name}中断能恢复`, failed.status === 'failed' && recovered >= 1,
    `${failed.status} / recovered=${recovered}`)
  check(`F${i + 1}b ${item.name}中断不重复计分`,
    afterAttempts === beforeAttempts + 1,
    `attempts ${beforeAttempts} → ${afterAttempts}`)
  check(`F${i + 1}c ${item.name}中断曝光只计一次`,
    afterStats.seen === Math.max(1, beforeStats.seen) &&
    afterStats.seen - beforeStats.seen === 1,
    `seen ${beforeStats.seen} → ${afterStats.seen}`)
}

// ---------- G 同知识点连续事件：保序 + 旧事件不覆盖新状态 ----------
console.log('[G] 连续事件保序')
const orderKp = kpA
const orderExercise = 'ex-order-1'
const orderBase = BASE_TS + 400000
const eventWrong = makeEvent(400, false, orderKp, 'sess-order', orderBase)
eventWrong.exerciseId = orderExercise
const eventCorrect = makeEvent(401, true, orderKp, 'sess-order', orderBase + 1000)
eventCorrect.exerciseId = orderExercise

const beforeOrderAttempts = (await bkt.getBKTState(context, orderKp)).attempts
injectOnce('bkt_knowledge_states')
const orderFirst = await submission.submitAnswer(context, eventWrong)
clearInject()
const orderSecond = await submission.submitAnswer(context, eventCorrect)
check('G1 前一条失败后，后一条不会跳过它先应用',
  orderFirst.status === 'failed' &&
  (orderSecond.status === 'queued' || orderSecond.status === 'applied'),
  `${orderFirst.status} / ${orderSecond.status}`)

const orderRecovered = await submission.recoverPendingAnswers(context)
const orderAttempts = (await bkt.getBKTState(context, orderKp)).attempts
const orderStats = await exerciseStats(orderExercise)
const orderPending = await submission.pendingAnswerCount(context)
check('G2 队列最终清空（内联排空或恢复排空）', orderPending === 0,
  `recovered=${orderRecovered} / pending=${orderPending}`)
check('G3 BKT 按顺序计两次', orderAttempts === beforeOrderAttempts + 2,
  `${beforeOrderAttempts} → ${orderAttempts}`)
check('G4 错题先入后清，最终不残留', orderStats.wrong === 0, `wrong=${orderStats.wrong}`)

// 重放最早那条事件：已完成账本 + 记录级幂等应保证状态不变
const replayOld = await submission.submitAnswer(context, eventWrong)
const orderAttemptsAfterReplay = (await bkt.getBKTState(context, orderKp)).attempts
const orderStatsAfterReplay = await exerciseStats(orderExercise)
check('G5 重放最早事件不改变已完成状态',
  replayOld.status === 'duplicate' &&
  orderAttemptsAfterReplay === orderAttempts &&
  orderStatsAfterReplay.wrong === 0,
  `${replayOld.status} / attempts=${orderAttemptsAfterReplay}`)

// ---------- H 1000 条随机事件 + 混合故障：与顺序重放结果一致 ----------
console.log('[H] 1000 条随机事件混合故障')
const H_COUNT = 1000
const HKP1 = kpA
const HKP2 = kpB
const hBase = BASE_TS + 500000

const hEvents = []
for (let i = 0; i < H_COUNT; i++) {
  const isCorrect = Math.random() < 0.7
  const kpId = i % 3 === 0 ? HKP2 : HKP1
  const event = makeEvent(1000 + i, isCorrect, kpId, 'sess-h', hBase + i * 500)
  event.exerciseId = 'ex-h-' + i
  hEvents.push(event)
}

const beforeH = {
  attemptsA: (await bkt.getBKTState(context, HKP1)).attempts,
  attemptsB: (await bkt.getBKTState(context, HKP2)).attempts,
  events: (await learningData.getLearningEvents(context)).length,
  applied: (await submission.loadRawAnswerEvents(context)).length
}

const faultKeys = [
  'bkt_knowledge_states', 'exercise_exposure', 'wrong_book',
  'learning_events', 'answer_event_progress'
]
// 这一段会故意制造大量写入失败，预期日志不需要刷屏
muteExpectedErrors()
for (let i = 0; i < hEvents.length; i++) {
  if (i % 37 === 0) {
    const key = faultKeys[(i / 37) % faultKeys.length]
    injectOnce(key)
  }
  await submission.submitAnswer(context, hEvents[i])
  clearInject()
}

let drainRounds = 0
let pendingLeft = await submission.pendingAnswerCount(context)
while (pendingLeft > 0 && drainRounds < 30) {
  await submission.recoverPendingAnswers(context)
  pendingLeft = await submission.pendingAnswerCount(context)
  drainRounds++
}
restoreConsoleError()

const afterH = {
  attemptsA: (await bkt.getBKTState(context, HKP1)).attempts,
  attemptsB: (await bkt.getBKTState(context, HKP2)).attempts,
  events: (await learningData.getLearningEvents(context)).length,
  raw: (await submission.loadRawAnswerEvents(context)).length,
  pending: await submission.pendingAnswerCount(context)
}

// 参考实现：按事件顺序重放，只数计数类派生（与 BKT 概率无关）
let refA = 0
let refB = 0
let refWrong = 0
let refCorrect = 0
for (const event of hEvents) {
  if (event.knowledgePointId === HKP1) {
    refA++
  } else {
    refB++
  }
  if (event.isCorrect) {
    refCorrect++
  } else {
    refWrong++
  }
}
const exposuresAfterH = await practice.loadExposures(context)
let seenH = 0
for (const event of hEvents) {
  const item = exposuresAfterH[event.exerciseId]
  if (item !== undefined) {
    seenH += item.timesSeen
  }
}
const wrongAfterH = await practice.loadWrongBook(context)
let wrongCountH = 0
for (const record of wrongAfterH) {
  if (record.exerciseId.indexOf('ex-h-') === 0) {
    wrongCountH += record.wrongCount
  }
}

check('H1 1000 条事件全部处理完，队列清空', afterH.pending === 0, `pending=${afterH.pending}`)
check('H2 BKT 尝试次数与顺序重放一致',
  afterH.attemptsA - beforeH.attemptsA === refA &&
  afterH.attemptsB - beforeH.attemptsB === refB,
  `A +${afterH.attemptsA - beforeH.attemptsA}=${refA} / B +${afterH.attemptsB - beforeH.attemptsB}=${refB}`)
check('H3 曝光次数与事件数一致', seenH === H_COUNT, `${seenH} / ${H_COUNT}`)
check('H4 错题次数与答错事件一致', wrongCountH === refWrong, `${wrongCountH} / ${refWrong}`)
check('H5 统计事件与事件数一致',
  afterH.events - beforeH.events === H_COUNT,
  `+${afterH.events - beforeH.events} / ${H_COUNT}`)

const recoveredAgain = await submission.recoverPendingAnswers(context)
check('H6 重复恢复不产生新处理', recoveredAgain === 0, `${recoveredAgain} 条`)

console.log('-----------------------------------------------')
console.log(`合计 ${passed + failed} 项，通过 ${passed} 项，失败 ${failed} 项`)
console.log('===============================================')
if (failed > 0) {
  process.exit(1)
}
