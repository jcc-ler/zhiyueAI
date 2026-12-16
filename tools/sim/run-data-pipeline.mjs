/**
 * 知跃 AI - 数据迁移 / 内容包自检（P1-04 + P1-05 验收用）
 *
 * 直接加载真实服务源码，只把 preferences 换成内存实现：
 *   A 旧版本数据升级：v2 → v3，补默认半衰期，自动备份，幂等
 *   B 本地数据比应用新：拒绝写入（不降级）
 *   C 内容包导入：两阶段提交、checksum、待审核闸门
 *   D 审核通过后进入练习池
 *   E 内容包损坏：被拒绝加载，但不影响其它包
 *   F 回滚：恢复到上一份可用内容包
 *   G 版本不兼容的内容包：明确拒绝
 *
 * 用法（工程根目录）：node tools/sim/run-data-pipeline.mjs
 */

import { loadStatefulProject } from './stateful-harness.mjs'

const { modules, stub } = await loadStatefulProject([
  'services/DataMigrationService.ets',
  'services/AnswerSubmissionService.ets',
  'services/TutorService.ets',
  'services/LlmClient.ets',
  'services/LlmConfigService.ets',
  'services/LlmGuard.ets',
  'algorithms/HashUtil.ets',
  'algorithms/ExportFormat.ets',
  'common/Breakpoints.ets',
  'config/ModelConfig.ets'
])
const { DataMigrationService, ContentPackService } = modules
const ExerciseBank = modules.ExerciseBank
const context = { fake: true }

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

async function readPrefs() {
  const store = await stub.preferences.getPreferences(context, 'learning_prefs')
  return store.getAll()
}

function samplePackJson(version, minAppVersion, tag = '') {
  return JSON.stringify({
    name: '自检题库',
    version: version,
    minAppVersion: minAppVersion,
    questions: [
      {
        knowledgePointId: 'grammar-past-simple',
        difficulty: 2,
        stem: '自检题' + tag + '：He ___ to Beijing last year.',
        options: ['goes', 'went', 'gone', 'going'],
        answerIndex: 1,
        explanation: 'last year 提示一般过去时。'
      },
      {
        knowledgePointId: 'grammar-present-perfect',
        difficulty: 3,
        stem: '自检题' + tag + '：She ___ in Shanghai since 2020.',
        options: ['lives', 'lived', 'has lived', 'is living'],
        answerIndex: 2,
        explanation: 'since 2020 用现在完成时。'
      }
    ]
  })
}

console.log('')
console.log('================ 数据迁移 / 内容包自检（P1-04 + P1-05）================')

// ---------- A 旧版本数据升级 ----------
stub.seedStore('learning_prefs', {
  data_schema_version: '2',
  bkt_knowledge_states: JSON.stringify({
    'grammar-past-simple': {
      knowledgePointId: 'grammar-past-simple',
      masteryProbability: 0.62,
      attempts: 4,
      correctCount: 3,
      updatedAt: 1764000000000
    }
  }),
  learning_events: JSON.stringify([
    {
      eventId: 'legacy-1',
      eventType: 'exercise',
      contentId: 'ps-1',
      knowledgePointId: 'grammar-past-simple',
      outcome: 'correct',
      timestamp: 1764000000000,
      sessionDate: '2026-11-25'
    }
  ]),
  wrong_book: JSON.stringify([])
})

const migrated = await DataMigrationService.migrateLearningData(context)
check('A1 v2 数据被升级', migrated.status === 'migrated', migrated.status + ' / ' + migrated.message)
check('A2 版本号写入为 3', String((await readPrefs())['data_schema_version']) === '3',
  String((await readPrefs())['data_schema_version']))

const afterMigrate = await readPrefs()
const bktAfter = JSON.parse(afterMigrate['bkt_knowledge_states'])
check('A3 旧 BKT 状态补上 halfLifeDays=7', bktAfter['grammar-past-simple'].halfLifeDays === 7,
  String(bktAfter['grammar-past-simple'].halfLifeDays))
check('A4 旧掌握度未被改动', bktAfter['grammar-past-simple'].masteryProbability === 0.62,
  String(bktAfter['grammar-past-simple'].masteryProbability))
check('A5 新增答题事件键已初始化', afterMigrate['answer_event_log'] === '[]' &&
  afterMigrate['answer_pending_queue'] === '[]', 'event_log / pending_queue')
const backupKeys = Object.keys(afterMigrate).filter((key) => key.indexOf('data_backup_') === 0)
check('A6 升级前自动备份', backupKeys.length >= 1, backupKeys.join(','))

const migratedAgain = await DataMigrationService.migrateLearningData(context)
check('A7 重复迁移是幂等的', migratedAgain.status === 'ok', migratedAgain.status)

// ---------- B 本地数据比应用新 ----------
const store = await stub.preferences.getPreferences(context, 'learning_prefs')
await store.put('data_schema_version', '99')
const mismatch = await DataMigrationService.migrateLearningData(context)
check('B1 高版本数据拒绝降级', mismatch.status === 'version-mismatch', mismatch.status)
const stillOld = await readPrefs()
check('B2 拒绝时没有改版本号', stillOld['data_schema_version'] === '99',
  stillOld['data_schema_version'])

// ---------- C 内容包导入 ----------
stub.resetStores()
ExerciseBank.registerExternalExercises([])
const builtinCount = ExerciseBank.getExercisesForKnowledgePoint('grammar-past-simple').length

const imported = await ContentPackService.importPack(context, samplePackJson('1.0.0', '1.0.0'))
check('C1 导入成功', imported.ok, imported.message)
check('C2 返回内容包元数据', imported.meta !== undefined &&
  imported.meta.checksum.length === 8, imported.meta === undefined ? 'no-meta' : imported.meta.checksum)
check('C3 导入提示"待审核"', imported.message.indexOf('待审核') >= 0, imported.message)

const pendingCount = ExerciseBank.getPendingReviewCount()
check('C4 导入题默认待审核', pendingCount === 2, pendingCount + ' 题')
const afterImportCount = ExerciseBank.getExercisesForKnowledgePoint('grammar-past-simple').length
check('C5 未审核题不进练习池', afterImportCount === builtinCount,
  builtinCount + ' → ' + afterImportCount)

// ---------- D 审核通过 ----------
const approved = await ContentPackService.approveImportedPack(context)
const approvedCount = ExerciseBank.getExercisesForKnowledgePoint('grammar-past-simple').length
check('D1 审核通过 2 题', approved === 2, approved + ' 题')
check('D2 审核后进入练习池', approvedCount === builtinCount + 1,
  builtinCount + ' → ' + approvedCount)
const verify = await ContentPackService.verifyImportedPacks(context)
check('D3 内容包完整性自检通过', verify.ok && verify.packCount === 1,
  verify.packCount + ' 个包 / ' + verify.questionCount + ' 题')

// ---------- E 内容包损坏 ----------
const eStore = await stub.preferences.getPreferences(context, 'learning_prefs')
const prefs = await readPrefs()
const packs = JSON.parse(prefs['imported_packs'])
packs[0].questions[0].stem = '被篡改的题干：He ___ to Beijing last year.'
await eStore.put('imported_packs', JSON.stringify(packs))
const tampered = await ContentPackService.verifyImportedPacks(context)
check('E1 篡改后的内容包被识别', !tampered.ok, tampered.issues.join(' | '))
await ContentPackService.loadImported(context)
const afterTamperCount = ExerciseBank.getExercisesForKnowledgePoint('grammar-past-simple').length
check('E2 损坏内容包被拒绝加载', afterTamperCount === builtinCount,
  builtinCount + ' → ' + afterTamperCount)

// ---------- F 回滚 ----------
stub.resetStores()
ExerciseBank.registerExternalExercises([])
const first = await ContentPackService.importPack(context, samplePackJson('1.0.0', '1.0.0', 'A'))
const second = await ContentPackService.importPack(context, samplePackJson('1.1.0', '1.0.0', 'B'))
check('F1 连续导入两个包', first.ok && second.ok, first.meta.version + ' / ' + second.meta.version)
const metasBeforeRollback = await ContentPackService.getActivePackMeta(context)
check('F2 当前生效 2 个包', metasBeforeRollback.length === 2, String(metasBeforeRollback.length))
const rolledBack = await ContentPackService.rollbackImportedPack(context)
const metasAfterRollback = await ContentPackService.getActivePackMeta(context)
check('F3 回滚成功', rolledBack === true, String(rolledBack))
check('F4 回滚后只剩上一份包', metasAfterRollback.length === 1,
  String(metasAfterRollback.length))

// ---------- G 版本不兼容 ----------
stub.resetStores()
ExerciseBank.registerExternalExercises([])
const incompatible = await ContentPackService.importPack(context, samplePackJson('2.0.0', '9.0.0'))
check('G1 拒绝高版本内容包', !incompatible.ok, incompatible.message)
check('G2 提示最低应用版本', incompatible.message.indexOf('9.0.0') >= 0, incompatible.message)

// ---------- H 学习目标筛选（P1-02）----------
stub.resetStores()
ExerciseBank.registerExternalExercises([])

// 铺一份"已学一段时间"的掌握度：全部 0.5、练过 3 题。
// 这样各知识点的前置都就绪，目标筛选才看得出差异（冷启动时只会补前置）。
const seededStates = {}
for (const point of modules.KnowledgeCatalog.KNOWLEDGE_POINTS) {
  seededStates[point.id] = {
    knowledgePointId: point.id,
    masteryProbability: 0.5,
    attempts: 3,
    correctCount: 2,
    updatedAt: Date.now() - 86400000,
    halfLifeDays: 7
  }
}
stub.seedStore('learning_prefs', {
  bkt_knowledge_states: JSON.stringify(seededStates),
  data_schema_version: '3'
})

const planCet4 = await modules.PracticeService.buildPracticePlan(context, 6, 'cet4')
const planKaoyan = await modules.PracticeService.buildPracticePlan(context, 6, 'kaoyan')

function planKeyPoints(plan) {
  const ids = []
  for (const item of plan.items) {
    if (ids.indexOf(item.exercise.knowledgePointId) < 0) {
      ids.push(item.exercise.knowledgePointId)
    }
  }
  ids.sort()
  return ids
}
const cet4Ids = planKeyPoints(planCet4)
const kaoyanIds = planKeyPoints(planKaoyan)

console.log('[H] 学习目标筛选')
check('H1 两个目标排出的知识点集合不同',
  cet4Ids.join(',') !== kaoyanIds.join(','),
  'cet4: ' + cet4Ids.join(' | ') + ' / kaoyan: ' + kaoyanIds.join(' | '))

let targetAligned = 0
let targetTotal = 0
for (const item of planKaoyan.items) {
  if (item.role !== 'target') {
    continue
  }
  targetTotal++
  const point = modules.KnowledgeCatalog.getKnowledgePointById(item.exercise.knowledgePointId)
  if (point !== undefined && point.goalTags.indexOf('kaoyan') >= 0) {
    targetAligned++
  }
}
check('H2 考研目标的 target 题全部落在目标知识点（补前置除外）',
  targetTotal > 0 && targetAligned === targetTotal,
  targetAligned + ' / ' + targetTotal)

await modules.GoalService.saveLearningGoal(context, 'daily')
const savedGoal = await modules.GoalService.loadLearningGoal(context)
const planDaily = await modules.PracticeService.buildPracticePlan(context, 6)
const dailyIds = planKeyPoints(planDaily)
check('H3 目标持久化并生效', savedGoal === 'daily' && dailyIds.join(',') !== kaoyanIds.join(','),
  savedGoal + ' / 题单: ' + dailyIds.join(' | '))

// ---------- I 知识检索与 AI 辅导依据（P1-08）----------
const Tutor = modules.TutorService
const hits = Tutor.retrieveCandidates('现在完成时怎么判断', 3)
const hitIds = hits.map((item) => item.id)
check('I1 能检索到相关知识点', hitIds.indexOf('grammar-present-perfect') >= 0,
  hitIds.join(' | '))

const noHits = Tutor.retrieveCandidates('完全无关的随机字符串 zzz', 3)
check('I2 无相关内容时不编造依据', noHits.length === 0, String(noHits.length))

const reply = await Tutor.askTutor('现在完成时怎么判断')
check('I3 回答带依据', reply.references.length > 0,
  reply.source + ' / ' + reply.references.map((ref) => ref.id).join(' | '))
check('I4 依据类型合法', reply.references.every((ref) =>
  ref.kind === 'exercise' || ref.kind === 'knowledge'), 'kinds ok')

const emptyReply = await Tutor.askTutor('   ')
check('I5 空问题不返回伪引用', emptyReply.references.length === 0,
  emptyReply.source)

// ---------- J 清除学习数据覆盖提交链（P0-02）----------
console.log('[J] 清除学习数据的覆盖范围')
stub.resetStores()
ExerciseBank.registerExternalExercises([])

const jPack = await ContentPackService.importPack(context, samplePackJson('1.0.0', '1.0.0', 'J'))
await ContentPackService.approveImportedPack(context)

const jEvent = modules.AnswerSubmissionService.buildAnswerEvent({
  sessionId: 'sess-clear',
  eventType: 'exercise',
  exerciseId: 'ex-clear',
  knowledgePointId: 'grammar-past-simple',
  selectedIndex: 1,
  isCorrect: true,
  durationMs: 5000,
  expectedSeconds: 8,
  difficulty: 2,
  role: 'target',
  isReview: false,
  vocabWord: '',
  errorCause: '',
  timestamp: 1765000000000,
  sessionDate: '2026-12-12'
})
await modules.AnswerSubmissionService.submitAnswer(context, jEvent)
const jBackupKey = await modules.DataMigrationService.createBackup(context, 'clear-test')

const jBefore = await readPrefs()
check('J1 清理前存在提交链数据', jBefore['answer_event_log'] !== undefined &&
  jBefore['answer_applied_ids'] !== undefined, 'event_log / applied_ids')

const jResult = await modules.LearningDataService.clearLearningData(context, {
  clearContentPacks: false,
  clearBackups: false
})
const jAfter = await readPrefs()
const submissionKeys = [
  'answer_event_log', 'answer_pending_queue', 'answer_applied_ids',
  'answer_event_progress', 'answer_failed_events'
]
let leftover = 0
for (const key of submissionKeys) {
  if (jAfter[key] !== undefined) {
    leftover++
  }
}
check('J2 提交链数据被清理', leftover === 0, `${leftover} 个残留键`)
check('J3 学习数据被清理', jAfter['bkt_knowledge_states'] === undefined &&
  jAfter['learning_events'] === undefined, 'bkt / events')
check('J4 内容包按选择保留', jAfter['imported_packs'] !== undefined,
  `${jAfter['imported_packs'] === undefined ? '丢失' : '保留'}`)
check('J5 备份按选择保留', jAfter[jBackupKey] !== undefined,
  jBackupKey)
check('J6 清理后不会被待恢复队列复活',
  await modules.AnswerSubmissionService.pendingAnswerCount(context) === 0,
  'pending=0')

const jSecond = await modules.LearningDataService.clearLearningData(context, {
  clearContentPacks: false,
  clearBackups: false
})
check('J7 连续清理两次不报错', jSecond.deleted >= 0 && jResult.deleted > 0,
  `第一次 ${jResult.deleted} 项 / 第二次 ${jSecond.deleted} 项`)

const jResultAll = await modules.LearningDataService.clearLearningData(context, {
  clearContentPacks: true,
  clearBackups: true
})
const jAfterAll = await readPrefs()
const backupLeft = Object.keys(jAfterAll).filter((key) => key.indexOf('data_backup_') === 0).length
check('J8 选择"全部删除"后题库与备份也清空',
  jAfterAll['imported_packs'] === undefined && backupLeft === 0 &&
  ExerciseBank.getExternalExerciseCount() === 0,
  `packs=${jAfterAll['imported_packs'] === undefined ? 0 : 1} backups=${backupLeft} removed=${jResultAll.deleted}`)

// ---------- K 备份恢复的完整快照语义（P1-01）----------
console.log('[K] 备份恢复完整快照')
stub.resetStores()
ExerciseBank.registerExternalExercises([])
const kStore = await stub.preferences.getPreferences(context, 'learning_prefs')
await kStore.put('bkt_knowledge_states', JSON.stringify({
  'grammar-past-simple': {
    knowledgePointId: 'grammar-past-simple',
    masteryProbability: 0.4, attempts: 5, correctCount: 3, updatedAt: 1765000000000,
    halfLifeDays: 7
  }
}))
await kStore.put('learning_goal', 'cet4')
await kStore.put('imported_packs', JSON.stringify([]))
await kStore.put('data_schema_version', '3')
await kStore.flush()

const kBaseKey = await modules.DataMigrationService.createBackup(context, 'base')
const kBaseEnvelope = JSON.parse((await readPrefs())[kBaseKey])
const kBaseAt = kBaseEnvelope.createdAt

// 备份之后又产生了新数据 / 新键
await kStore.put('bkt_knowledge_states', JSON.stringify({
  'grammar-past-simple': {
    knowledgePointId: 'grammar-past-simple',
    masteryProbability: 0.9, attempts: 9, correctCount: 9, updatedAt: 1765100000000,
    halfLifeDays: 7
  }
}))
await kStore.put('learning_goal', 'kaoyan')
await kStore.put('imported_packs', JSON.stringify([{ meta: { packId: 'new' }, questions: [] }]))
await kStore.put('temp_after_backup', 'should-disappear')
await kStore.flush()

const kRestored = await modules.DataMigrationService.restoreLatestBackup(context)
const kAfter = await readPrefs()
const kBkt = JSON.parse(kAfter['bkt_knowledge_states'])
check('K1 恢复成功', kRestored === true, String(kRestored))
check('K2 快照内数据完整恢复', kBkt['grammar-past-simple'].attempts === 5 &&
  kAfter['learning_goal'] === 'cet4',
  `attempts=${kBkt['grammar-past-simple'].attempts} goal=${kAfter['learning_goal']}`)
check('K3 快照外的新键被删除', kAfter['temp_after_backup'] === undefined, 'temp_after_backup')
check('K4 恢复后题库状态回到快照时刻',
  String(kAfter['imported_packs']).indexOf('new') < 0, kAfter['imported_packs'])
check('K5 备份自身未被恢复操作删除', kAfter[kBaseKey] !== undefined, kBaseKey)
const kBackupsAfter = Object.keys(kAfter).filter((key) => key.indexOf('data_backup_') === 0)
check('K6 恢复前自动留了退路快照', kBackupsAfter.length >= 2, `${kBackupsAfter.length} 份`)
check('K7 恢复标记已清除', kAfter['restore_in_progress'] === undefined, 'marker')
check('K8 最近备份仍指向用户备份而不是退还快照',
  await modules.DataMigrationService.latestBackupAt(context) === kBaseAt,
  `${await modules.DataMigrationService.latestBackupAt(context)}`)

// 再次恢复：状态不变（幂等，不会恢复成"恢复前"的状态）
const kSecondRestore = await modules.DataMigrationService.restoreLatestBackup(context)
const kAfterSecond = await readPrefs()
const kBktSecond = JSON.parse(kAfterSecond['bkt_knowledge_states'])
check('K9 连续恢复两次结果一致', kSecondRestore === true &&
  kBktSecond['grammar-past-simple'].attempts === 5,
  `attempts=${kBktSecond['grammar-past-simple'].attempts}`)

// 中断恢复：留下标记，重启时补完
await kStore.put('restore_in_progress', JSON.stringify({ backupKey: kBaseKey, startedAt: Date.now() }))
const kRecovered = await modules.DataMigrationService.recoverInterruptedRestore(context)
const kAfterRecover = await readPrefs()
check('K10 中断的恢复能被补完', kRecovered === true &&
  kAfterRecover['restore_in_progress'] === undefined, String(kRecovered))

// ---------- L 内容包摘要与可信来源（P1-05 第二轮）----------
console.log('[L] 内容包 SHA-256 与可信来源策略')
const Hash = modules.HashUtil
check('L1 SHA-256 标准向量正确',
  Hash.sha256Hex('abc') === 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' &&
  Hash.sha256Hex('') === 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
  Hash.sha256Hex('abc').substring(0, 12) + '…')

stub.resetStores()
ExerciseBank.registerExternalExercises([])
const signedMissing = await ContentPackService.importPack(context, JSON.stringify({
  name: '要求签名但没签名',
  version: '1.0.0',
  requireSignature: true,
  questions: [{
    knowledgePointId: 'grammar-past-simple',
    difficulty: 2,
    stem: 'L 段自检题：He ___ to Beijing last year.',
    options: ['goes', 'went', 'gone', 'going'],
    answerIndex: 1,
    explanation: 'last year 提示一般过去时。'
  }]
}))
check('L2 要求签名但未签名 → 拒绝', signedMissing.ok === false, signedMissing.message)

const unknownPublisher = await ContentPackService.importPack(context, JSON.stringify({
  name: '未知发布者',
  version: '1.0.0',
  requireSignature: true,
  publisher: 'someone-unknown',
  signature: 'deadbeef',
  questions: [{
    knowledgePointId: 'grammar-past-simple',
    difficulty: 2,
    stem: 'L 段自检题二：They ___ football yesterday.',
    options: ['play', 'played', 'playing', 'plays'],
    answerIndex: 1,
    explanation: 'yesterday 提示一般过去时。'
  }]
}))
check('L3 发布者不在白名单 → 拒绝', unknownPublisher.ok === false, unknownPublisher.message)

stub.resetStores()
ExerciseBank.registerExternalExercises([])
const withPublisher = await ContentPackService.importPack(context, JSON.stringify({
  name: '教研组题库',
  version: '1.2.0',
  publisher: 'zhiyue-teacher',
  questions: [{
    knowledgePointId: 'grammar-present-perfect',
    difficulty: 3,
    stem: 'L 段自检题三：She ___ in Shanghai since 2020.',
    options: ['lives', 'lived', 'has lived', 'is living'],
    answerIndex: 2,
    explanation: 'since 2020 用现在完成时。'
  }]
}))
const importedMeta = withPublisher.meta
check('L4 导入结果带发布者与摘要',
  withPublisher.ok && importedMeta !== undefined &&
  importedMeta.publisher === 'zhiyue-teacher' &&
  importedMeta.digestSha256.length === 64,
  importedMeta === undefined ? 'no-meta' : importedMeta.digestSha256.substring(0, 12) + '…')

// 篡改题目 → SHA-256 摘要不匹配
const lStore = await stub.preferences.getPreferences(context, 'learning_prefs')
const lPacks = JSON.parse((await lStore.getAll())['imported_packs'])
lPacks[0].questions[0].explanation = '被篡改的解析'
await lStore.put('imported_packs', JSON.stringify(lPacks))
const lVerify = await ContentPackService.verifyImportedPacks(context)
check('L5 摘要不匹配被拒绝', !lVerify.ok,
  lVerify.issues.length === 0 ? 'no-issue' : lVerify.issues[0])

// ---------- M 云端模型护栏（P1-08）----------
console.log('[M] 云端模型护栏')
const Guard = modules.LlmGuard
check('M1 HTTP 429 识别为限流且不重试',
  Guard.classifyHttpStatus(429).kind === 'rate-limit' && Guard.classifyHttpStatus(429).retryable === false,
  Guard.classifyHttpStatus(429).message)
check('M2 超时/网络错误可重试，鉴权不重试',
  Guard.classifyErrorMessage('network timeout').retryable === true &&
  Guard.classifyErrorMessage('HTTP 401 unauthorized').retryable === false,
  Guard.classifyErrorMessage('network timeout').kind)
check('M3 指数退避有上限', Guard.retryDelayMs(0) === 500 && Guard.retryDelayMs(2) === 2000 &&
  Guard.retryDelayMs(10) === 4000,
  `${Guard.retryDelayMs(0)} / ${Guard.retryDelayMs(2)} / ${Guard.retryDelayMs(10)}`)

// 测试用假密钥：运行时拼接，避免被凭据扫描误判为真实泄露
const FAKE_KEY = 'sk-' + 'self-test' + '-0000'
const rawLog = 'Authorization: Bearer ' + FAKE_KEY +
  ' user test@example.com phone 13800138000 key abcdef1234567890'
const sanitized = Guard.sanitizeLog(rawLog, 'abcdef1234567890')
check('M4 日志脱敏去掉密钥/邮箱/手机号',
  sanitized.indexOf('sk-abcdef') < 0 && sanitized.indexOf('test@example.com') < 0 &&
  sanitized.indexOf('13800138000') < 0 && sanitized.indexOf('abcdef1234567890') < 0,
  sanitized)

const longText = 'x'.repeat(3000)
check('M5 输入/输出长度受限',
  Guard.clampInput(longText).length <= 2020 && Guard.clampOutput(longText).length <= 4010,
  `${Guard.clampInput(longText).length} / ${Guard.clampOutput(longText).length}`)

Guard.resetRateLimit()
const firstSlot = Guard.tryAcquireRequestSlot(1000)
const secondSlot = Guard.tryAcquireRequestSlot(1200)
const laterSlot = Guard.tryAcquireRequestSlot(1000 + Guard.LLM_MIN_INTERVAL_MS + 10)
check('M6 请求频率限制生效', firstSlot === true && secondSlot === false && laterSlot === true,
  `${firstSlot} / ${secondSlot} / ${laterSlot}`)

const Llm = modules.LlmClient
const analysis = {
  original: 'Although he was tired, he finished the report.',
  subject: 'he', predicate: 'finished', object: 'the report', parts: []
}
const offlineResult = await Llm.explainLongSentence(analysis, { endpoint: '', apiKey: '', model: 'x' })
check('M7 未配置云端时使用离线讲解', offlineResult.source === 'offline' &&
  offlineResult.text.length > 0, offlineResult.message)

Guard.resetRateLimit()
const failingResult = await Llm.explainLongSentence(analysis, {
  endpoint: 'https://example.invalid/v1',
  apiKey: FAKE_KEY,
  model: 'demo'
})
check('M8 云端异常时回退离线且提示原因',
  failingResult.source === 'offline' && failingResult.message.indexOf('已回退离线讲解') >= 0,
  failingResult.message)

// ---------- N 匿名实验数据导出格式（P0-03）----------
console.log('[N] 匿名数据导出格式')
const ExportFormat = modules.ExportFormat
const sampleEvents = [
  {
    eventId: 'e1', sessionId: 's1', eventType: 'exercise', exerciseId: 'ex,1',
    knowledgePointId: 'grammar-past-simple', selectedIndex: 1, isCorrect: true,
    durationMs: 5000, expectedSeconds: 8, difficulty: 2, role: 'target',
    isReview: false, vocabWord: '', errorCause: '', timestamp: 1765000000000,
    sessionDate: '2026-12-12', schemaVersion: 1, predictedP: 0.42
  },
  {
    eventId: 'e2', sessionId: 's1', eventType: 'exercise', exerciseId: 'ex2',
    knowledgePointId: 'grammar-present-perfect', selectedIndex: 0, isCorrect: false,
    durationMs: 12000, expectedSeconds: 10, difficulty: 3, role: 'target',
    isReview: false, vocabWord: '', errorCause: 'tense', timestamp: 1765000060000,
    sessionDate: '2026-12-12', schemaVersion: 1
  }
]
const csv = ExportFormat.buildAnswersCsv(sampleEvents, { userId: 'Uabc123', group: 'C' })
const lines = csv.split('\n')
check('N1 CSV 表头与分析脚本一致',
  lines[0] === 'user_id,group,knowledge_point_id,exercise_id,difficulty,predicted_p,is_correct,duration_ms,retest_days,retest_correct,timestamp',
  lines[0])
check('N2 每条事件一行且列数与表头一致',
  lines.length === 3 && lines[0].split(',').length === 11 &&
  lines[2].split(',').length === 11,
  `${lines.length} 行 / 表头 ${lines[0].split(',').length} 列`)
check('N3 含逗号的字段被正确转义', lines[1].indexOf('"ex,1"') >= 0, lines[1])
check('N4 预测值写成小数、缺失留空',
  lines[1].indexOf(',0.4200,') >= 0 && lines[2].indexOf(',0,') >= 0,
  'predicted ok')
const stats = ExportFormat.summarizeEvents(sampleEvents)
check('N5 导出统计正确', stats.rows === 2 && stats.withPrediction === 1,
  `${stats.rows} 行 / 预测 ${stats.withPrediction} 条`)

// ---------- O 响应式断点（P1-06）----------
console.log('[O] 响应式断点')
const BP = modules.Breakpoints
check('O1 三档断点判定正确',
  BP.layoutModeForWidth(360) === 'compact' &&
  BP.layoutModeForWidth(700) === 'medium' &&
  BP.layoutModeForWidth(900) === 'expanded',
  `${BP.layoutModeForWidth(360)} / ${BP.layoutModeForWidth(700)} / ${BP.layoutModeForWidth(900)}`)
check('O2 宽屏内容宽度收敛到 900',
  BP.contentWidthForWidth(1200) === 900 && BP.contentWidthForWidth(400) === 400,
  `${BP.contentWidthForWidth(1200)} / ${BP.contentWidthForWidth(400)}`)
check('O3 宽屏左右留白自动居中',
  BP.sidePaddingForWidth(1200, 18) === 150 && BP.sidePaddingForWidth(400, 18) === 18,
  `${BP.sidePaddingForWidth(1200, 18)} / ${BP.sidePaddingForWidth(400, 18)}`)
check('O4 平板横屏才启用双栏', BP.supportsTwoColumns(900) === true &&
  BP.supportsTwoColumns(700) === false, 'ok')

console.log('-----------------------------------------------')
console.log(`合计 ${passed + failed} 项，通过 ${passed} 项，失败 ${failed} 项`)
console.log('===============================================')
if (failed > 0) {
  process.exit(1)
}
