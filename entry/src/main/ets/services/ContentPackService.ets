/**
 * 知跃 AI - 自定义题库导入与内容包管理（P1-05）
 *
 * 让题库不再"写死在代码里"：
 *   · 用户/老师把 JSON 粘进"我的题库"，校验通过后写入 Preferences；
 *   · 导入题注册到 ExerciseBank，审核通过后进入智能处方与自由练习；
 *   · 校验不通过逐条说明原因（知识点不存在 / 选项不足 / 答案下标越界 / 重复题干）。
 *
 * P1-05 在导入链路上补了四件事：
 *   1) 内容包元数据：packId / version / checksum / knowledgeVersion / minAppVersion；
 *   2) 两阶段提交：先写"待生效"区并回读校验，成功才切到正式区；
 *   3) 回滚：保留上一份可用的内容包，切换失败可退回去；
 *   4) 完整性校验：启动或导入时重算 checksum，损坏的包被拒绝但不会连累其它包。
 *
 * JSON 结构：
 * {
 *   "name": "我的四级冲刺",
 *   "version": "1.0.0",
 *   "checksum": "可选，缺省由 App 计算",
 *   "packId": "可选，缺省自动生成",
 *   "minAppVersion": "可选，默认 1.0.0",
 *   "questions": [ ... ]
 * }
 */

import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { Exercise, getAllExerciseStems, registerExternalExercises } from '../models/ExerciseBank'
import { getKnowledgePointById } from '../models/KnowledgeCatalog'
import { sha256Hex, normalizeDigest } from '../algorithms/HashUtil'
import { findPublisher, isTrustedPublisher } from '../config/TrustedPublishers'

const STORE_NAME: string = 'learning_prefs'
const PACKS_KEY: string = 'imported_packs'
const PENDING_PACKS_KEY: string = 'imported_packs_pending'
const BACKUP_PACKS_KEY: string = 'imported_packs_backup'
const LEGACY_QUESTIONS_KEY: string = 'imported_questions'
const MAX_IMPORT: number = 200

// 当前内容包协议的最低应用版本：低于它无法保证字段兼容
export const APP_VERSION: string = '1.1.0'
export const CONTENT_SCHEMA_VERSION: string = '1'

export interface ContentPackMeta {
  packId: string
  name: string
  version: string
  // FNV 校验（旧字段，保留兼容）
  checksum: string
  // SHA-256 内容摘要（P1-05 正式完整性依据）
  digestSha256: string
  knowledgeVersion: string
  minAppVersion: string
  importedAt: number
  questionCount: number
  // 发布者与签名（P1-05 可信来源）
  publisher: string
  signature: string
  requireSignature: boolean
  generatedAt: string
}

export interface ContentPack {
  meta: ContentPackMeta
  questions: Exercise[]
}

export class ImportResult {
  ok: boolean = false
  accepted: number = 0
  rejected: number = 0
  message: string = ''
  errors: string[] = []
  exercises: Exercise[] = []
  // 成功时带回内容包元数据，页面可以展示版本与校验码
  meta: ContentPackMeta | undefined = undefined
}

export interface PackVerifyResult {
  ok: boolean
  packCount: number
  questionCount: number
  issues: string[]
}

// 最近一次读取时发现的内容包问题（供"数据体检"展示）
let lastPackIssues: string[] = []

export function getLastPackIssues(): string[] {
  return lastPackIssues
}

function normalizeStem(text: string): string {
  return text.trim().toLowerCase()
}

function isNonEmptyString(value: Object | undefined): boolean {
  return typeof value === 'string' && (value as string).trim().length > 0
}

function toRecord(value: Object | undefined): Record<string, Object> {
  return (value === undefined || value === null) ? {} as Record<string, Object> : value as Record<string, Object>
}

/* ---------------------------------------------------------------------------
 * 内容包指纹：FNV-1a 32 位，足够发现"传输/存储过程中被改动"，不需要密码学强度
 * ------------------------------------------------------------------------- */

function canonicalQuestion(exercise: Exercise): string {
  return [
    exercise.id,
    exercise.knowledgePointId,
    String(exercise.difficulty),
    exercise.stem.trim(),
    exercise.options.join('|'),
    String(exercise.answerIndex),
    exercise.explanation.trim()
  ].join('§')
}

export function computePackChecksum(questions: Exercise[]): string {
  let hash = 0x811c9dc5
  for (let i = 0; i < questions.length; i++) {
    const text = canonicalQuestion(questions[i])
    for (let c = 0; c < text.length; c++) {
      hash ^= text.charCodeAt(c)
      // FNV 质数 16777619，用移位避免 32 位溢出精度问题
      hash = (hash + (hash << 1) + (hash << 4) + (hash << 7) + (hash << 8) + (hash << 24)) >>> 0
    }
  }
  return ('00000000' + hash.toString(16)).slice(-8)
}

/**
 * 内容包 SHA-256 摘要（P1-05）：按题目顺序拼接规范化串后整体哈希。
 * 与 checksum 使用同一份规范化输入，避免两套口径不一致。
 */
export function computePackDigest(questions: Exercise[]): string {
  let payload = ''
  for (let i = 0; i < questions.length; i++) {
    payload = payload + canonicalQuestion(questions[i]) + '\n'
  }
  return sha256Hex(payload)
}

function compareVersion(left: string, right: string): number {
  const a = left.split('.').map((part: string) => Number(part) || 0)
  const b = right.split('.').map((part: string) => Number(part) || 0)
  const size = Math.max(a.length, b.length)
  for (let i = 0; i < size; i++) {
    const x = a[i] === undefined ? 0 : a[i]
    const y = b[i] === undefined ? 0 : b[i]
    if (x !== y) {
      return x < y ? -1 : 1
    }
  }
  return 0
}

/* ---------------------------------------------------------------------------
 * 校验（保持原有逐条错误说明，自检脚本依赖这些文案）
 * ------------------------------------------------------------------------- */

/** 校验一段 JSON；不写盘、不注册，方便页面先预览结果 */
export function validatePack(text: string): ImportResult {
  const result = new ImportResult()
  if (text.trim().length === 0) {
    result.message = '题库内容为空'
    return result
  }

  let parsed: Object
  try {
    parsed = JSON.parse(text) as Object
  } catch (err) {
    result.message = 'JSON 解析失败，请检查括号与引号'
    return result
  }

  const pack = toRecord(parsed)
  const rawQuestions = pack['questions'] as Object[]
  if (rawQuestions === undefined || rawQuestions === null) {
    result.message = '缺少 questions 数组'
    return result
  }
  if (!Array.isArray(rawQuestions)) {
    result.message = 'questions 必须是数组'
    return result
  }
  if (rawQuestions.length === 0) {
    result.message = 'questions 为空'
    return result
  }

  const existingStems: string[] = []
  const allStems = getAllExerciseStems()
  for (let i = 0; i < allStems.length; i++) {
    existingStems.push(normalizeStem(allStems[i]))
  }

  const accepted: Exercise[] = []
  const errors: string[] = []
  const total = Math.min(rawQuestions.length, MAX_IMPORT)

  for (let i = 0; i < total; i++) {
    const raw = toRecord(rawQuestions[i])
    const label = '第 ' + (i + 1) + ' 题'
    const kpId = raw['knowledgePointId'] as string
    if (!isNonEmptyString(kpId) || getKnowledgePointById(kpId) === undefined) {
      errors.push(label + '：知识点不存在（' + (kpId === undefined ? '空' : kpId) + '）')
      continue
    }
    const stem = raw['stem'] as string
    if (!isNonEmptyString(stem)) {
      errors.push(label + '：题干为空')
      continue
    }
    const optionsRaw = raw['options'] as Object[]
    if (optionsRaw === undefined || !Array.isArray(optionsRaw) || optionsRaw.length !== 4) {
      errors.push(label + '：options 必须是 4 个选项')
      continue
    }
    const options: string[] = []
    let optionsOk = true
    for (let j = 0; j < optionsRaw.length; j++) {
      const option = optionsRaw[j] as string
      if (!isNonEmptyString(option)) {
        optionsOk = false
        break
      }
      options.push(option.trim())
    }
    if (!optionsOk) {
      errors.push(label + '：存在空选项')
      continue
    }
    const answerIndex = raw['answerIndex'] as number
    if (typeof answerIndex !== 'number' || answerIndex < 0 || answerIndex > 3 ||
      Math.floor(answerIndex) !== answerIndex) {
      errors.push(label + '：answerIndex 必须是 0~3 的整数')
      continue
    }
    const explanation = raw['explanation'] as string
    if (!isNonEmptyString(explanation)) {
      errors.push(label + '：缺少解析')
      continue
    }
    let difficulty: number = 2
    const difficultyRaw = raw['difficulty'] as number
    if (typeof difficultyRaw === 'number' && difficultyRaw >= 1 && difficultyRaw <= 3) {
      difficulty = Math.floor(difficultyRaw)
    }

    const normalized = normalizeStem(stem)
    if (existingStems.indexOf(normalized) >= 0) {
      errors.push(label + '：题干与现有题库重复')
      continue
    }
    existingStems.push(normalized)

    accepted.push({
      id: 'ext-' + Date.now() + '-' + i,
      knowledgePointId: kpId,
      topicId: 'imported',
      difficulty: difficulty,
      stem: stem.trim(),
      options: options,
      answerIndex: answerIndex,
      explanation: explanation.trim(),
      estimatedSeconds: 20 + difficulty * 10
    })
  }

  result.accepted = accepted.length
  result.rejected = rawQuestions.length - accepted.length
  result.exercises = accepted
  result.errors = errors
  result.ok = accepted.length > 0
  if (accepted.length === 0) {
    result.message = '没有题目通过校验'
  } else {
    result.message = '通过 ' + accepted.length + ' 题' +
      (result.rejected > 0 ? '，拒绝 ' + result.rejected + ' 题' : '')
  }
  return result
}

/* ---------------------------------------------------------------------------
 * 内容包读写
 * ------------------------------------------------------------------------- */

function flatten(packs: ContentPack[]): Exercise[] {
  const list: Exercise[] = []
  for (let i = 0; i < packs.length; i++) {
    for (let j = 0; j < packs[i].questions.length; j++) {
      list.push(packs[i].questions[j])
    }
  }
  return list
}

function parsePacks(raw: string): ContentPack[] | undefined {
  try {
    return JSON.parse(raw) as ContentPack[]
  } catch (err) {
    return undefined
  }
}

/**
 * 读取内容包列表。
 * 损坏的包会被剔除并记入 lastPackIssues，其它包照常可用（不因一个坏包全盘失效）。
 */
async function readPacks(context: common.Context): Promise<ContentPack[]> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const issues: string[] = []
  const raw = await store.get(PACKS_KEY, '[]')

  let packs = parsePacks(raw as string)
  if (packs === undefined) {
    issues.push('内容包索引损坏，已尝试从备份恢复')
    const backupRaw = await store.get(BACKUP_PACKS_KEY, '[]')
    packs = parsePacks(backupRaw as string)
    if (packs === undefined) {
      lastPackIssues = issues
      return []
    }
  }

  const valid: ContentPack[] = []
  for (let i = 0; i < packs.length; i++) {
    const pack = packs[i]
    if (pack === undefined || pack.meta === undefined || !Array.isArray(pack.questions)) {
      issues.push('第 ' + (i + 1) + ' 个内容包结构不完整，已跳过')
      continue
    }
    const checksum = computePackChecksum(pack.questions)
    if (checksum !== pack.meta.checksum) {
      issues.push('内容包「' + pack.meta.name + '」校验失败（应为 ' +
        pack.meta.checksum + '，实际 ' + checksum + '），已拒绝加载')
      continue
    }
    // P1-05：SHA-256 是正式完整性依据；旧包没有该字段时给出提示但仍可加载
    const digest = computePackDigest(pack.questions)
    if (pack.meta.digestSha256 === undefined || pack.meta.digestSha256 === '') {
      issues.push('内容包「' + pack.meta.name + '」是旧格式（无 SHA-256 摘要），建议重新导出')
    } else if (normalizeDigest(pack.meta.digestSha256) !== digest) {
      issues.push('内容包「' + pack.meta.name + '」摘要不匹配（应为 ' +
        normalizeDigest(pack.meta.digestSha256).substring(0, 12) + '…，实际 ' +
        digest.substring(0, 12) + '…），已拒绝加载')
      continue
    }
    // 可信来源策略：要求签名的包必须带签名，且发布者必须在白名单
    if (pack.meta.requireSignature === true) {
      if (pack.meta.signature === undefined || pack.meta.signature === '') {
        issues.push('内容包「' + pack.meta.name + '」要求签名但未提供签名，已拒绝加载')
        continue
      }
      if (!isTrustedPublisher(pack.meta.publisher)) {
        issues.push('内容包「' + pack.meta.name + '」的发布者「' +
          (pack.meta.publisher === undefined ? '未声明' : pack.meta.publisher) +
          '」不在可信名单，已拒绝加载')
        continue
      }
    } else if (pack.meta.signature !== undefined && pack.meta.signature !== '' &&
      !isTrustedPublisher(pack.meta.publisher)) {
      issues.push('内容包「' + pack.meta.name + '」带签名但发布者未在可信名单，按"未验证来源"处理')
    }
    if (compareVersion(pack.meta.minAppVersion === undefined ? '1.0.0' : pack.meta.minAppVersion,
      APP_VERSION) > 0) {
      issues.push('内容包「' + pack.meta.name + '」要求 App ≥ ' +
        pack.meta.minAppVersion + '，当前 ' + APP_VERSION + '，已跳过')
      continue
    }
    valid.push(pack)
  }
  lastPackIssues = issues
  return valid
}

async function writePacks(context: common.Context, packs: ContentPack[]): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(PACKS_KEY, JSON.stringify(packs))
  await store.flush()
}

function defaultMeta(pack: Record<string, Object>, questions: Exercise[]): ContentPackMeta {
  const name = isNonEmptyString(pack['name'] as string) ? (pack['name'] as string) : '未命名题库'
  const version = isNonEmptyString(pack['version'] as string) ? (pack['version'] as string) : '1.0.0'
  const minAppVersion = isNonEmptyString(pack['minAppVersion'] as string)
    ? (pack['minAppVersion'] as string)
    : '1.0.0'
  const knowledgeVersion = isNonEmptyString(pack['knowledgeVersion'] as string)
    ? (pack['knowledgeVersion'] as string)
    : 'catalog-v1'
  const packId = isNonEmptyString(pack['packId'] as string)
    ? (pack['packId'] as string)
    : 'pack-' + Date.now()
  const publisher = isNonEmptyString(pack['publisher'] as string)
    ? (pack['publisher'] as string)
    : ''
  const signature = isNonEmptyString(pack['signature'] as string)
    ? (pack['signature'] as string)
    : ''
  const requireSignature = pack['requireSignature'] === true
  const generatedAt = isNonEmptyString(pack['generatedAt'] as string)
    ? (pack['generatedAt'] as string)
    : ''
  return {
    packId: packId,
    name: name,
    version: version,
    checksum: computePackChecksum(questions),
    digestSha256: computePackDigest(questions),
    knowledgeVersion: knowledgeVersion,
    minAppVersion: minAppVersion,
    importedAt: Date.now(),
    questionCount: questions.length,
    publisher: publisher,
    signature: signature,
    requireSignature: requireSignature,
    generatedAt: generatedAt
  }
}

/** 从 Preferences 读取已导入题目并注册到 ExerciseBank（只注册已审核题） */
export async function loadImported(context: common.Context): Promise<Exercise[]> {
  let packs = await readPacks(context)

  // 旧版本只存了扁平题目数组：升级时包一层，避免用户导入的题凭空消失
  if (packs.length === 0) {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const legacyRaw = await store.get(LEGACY_QUESTIONS_KEY, '[]')
    try {
      const legacy = JSON.parse(legacyRaw as string) as Exercise[]
      if (Array.isArray(legacy) && legacy.length > 0) {
        const meta: ContentPackMeta = {
          packId: 'legacy-' + Date.now(),
          name: '历史导入题库',
          version: '0.9.0',
          checksum: computePackChecksum(legacy),
          digestSha256: computePackDigest(legacy),
          knowledgeVersion: 'catalog-v1',
          minAppVersion: '1.0.0',
          importedAt: Date.now(),
          questionCount: legacy.length,
          publisher: '',
          signature: '',
          requireSignature: false,
          generatedAt: ''
        }
        packs = [{ meta: meta, questions: legacy }]
        await writePacks(context, packs)
      }
    } catch (err) {
      // 旧数据损坏：不影响内置题库
    }
  }

  const list = flatten(packs)
  registerExternalExercises(list)
  return list
}

let loaded: boolean = false

/** 启动时只加载一次；页面也可以主动调用 */
export async function ensureImportedLoaded(context: common.Context): Promise<void> {
  if (loaded) {
    return
  }
  loaded = true
  await loadImported(context)
}

/**
 * 导入内容包：
 *   校验 → 写待生效区 → 回读校验 checksum → 备份旧包 → 切换 → 注册。
 * 任何一步失败都保留原题库不变（验收要求"更新失败不破坏旧包"）。
 */
export async function importPack(context: common.Context, text: string): Promise<ImportResult> {
  const existingPacks = await readPacks(context)
  // 先注册已有导入题，validatePack 才能对"跨包重复"做去重
  registerExternalExercises(flatten(existingPacks))

  const result = validatePack(text)
  if (!result.ok) {
    return result
  }

  let packJson: Record<string, Object> = {} as Record<string, Object>
  try {
    packJson = JSON.parse(text) as Record<string, Object>
  } catch (err) {
    // validatePack 已保证可解析，这里只是兜底
  }

  const accepted: Exercise[] = []
  for (let i = 0; i < result.exercises.length && accepted.length < MAX_IMPORT; i++) {
    const item = result.exercises[i]
    item.auditStatus = 'pending'
    item.source = 'import'
    accepted.push(item)
  }

  const meta = defaultMeta(packJson, accepted)
  if (compareVersion(meta.minAppVersion, APP_VERSION) > 0) {
    result.ok = false
    result.message = '该内容包要求 App ≥ ' + meta.minAppVersion + '，当前 ' + APP_VERSION
    return result
  }
  // P1-05：要求签名 / 声明发布者的包在导入阶段就做可信来源检查，
  // 不能等写盘后再由读取侧拒绝（否则用户会看到"导入成功"却用不了）。
  if (meta.requireSignature) {
    if (meta.signature === '') {
      result.ok = false
      result.message = '该内容包要求签名，但 manifest 中缺少 signature，已拒绝导入'
      return result
    }
    if (!isTrustedPublisher(meta.publisher)) {
      result.ok = false
      result.message = '发布者「' + (meta.publisher === '' ? '未声明' : meta.publisher) +
        '」不在可信名单，已拒绝导入'
      return result
    }
  }
  for (let i = 0; i < accepted.length; i++) {
    accepted[i].packId = meta.packId
    accepted[i].version = meta.version
  }
  meta.checksum = computePackChecksum(accepted)
  meta.digestSha256 = computePackDigest(accepted)
  meta.questionCount = accepted.length

  const nextPacks: ContentPack[] = []
  for (let i = 0; i < existingPacks.length; i++) {
    nextPacks.push(existingPacks[i])
  }
  nextPacks.push({ meta: meta, questions: accepted })

  const store = await preferences.getPreferences(context, STORE_NAME)
  try {
    // 1) 写待生效区并回读校验：避免"写了一半"直接污染正式区
    await store.put(PENDING_PACKS_KEY, JSON.stringify(nextPacks))
    await store.flush()
    const readBackRaw = await store.get(PENDING_PACKS_KEY, '[]')
    const readBack = parsePacks(readBackRaw as string)
    if (readBack === undefined || readBack.length !== nextPacks.length) {
      result.ok = false
      result.message = '写入校验失败，已保留原题库'
      return result
    }
    const last = readBack[readBack.length - 1]
    if (computePackChecksum(last.questions) !== meta.checksum ||
      computePackDigest(last.questions) !== meta.digestSha256) {
      result.ok = false
      result.message = '内容包校验失败（摘要不一致），已保留原题库'
      return result
    }

    // 2) 备份旧包 → 切换
    await store.put(BACKUP_PACKS_KEY, JSON.stringify(existingPacks))
    await store.put(PACKS_KEY, JSON.stringify(nextPacks))
    await store.delete(PENDING_PACKS_KEY)
    await store.flush()
  } catch (err) {
    result.ok = false
    result.message = '写入本地题库失败，已保留原题库'
    return result
  }

  registerExternalExercises(flatten(nextPacks))
  result.meta = meta
  result.accepted = accepted.length
  result.message = '已导入 ' + accepted.length + ' 题（待审核）· 版本 ' + meta.version +
    ' · 摘要 ' + meta.digestSha256.substring(0, 8) +
    (meta.publisher === '' ? ' · 未声明发布者' : ' · 发布者 ' + meta.publisher)
  return result
}

/** 审核通过：把导入题标记为 reviewed，正式进入练习池（P1-03） */
export async function approveImportedPack(context: common.Context): Promise<number> {
  const packs = await readPacks(context)
  let approved = 0
  const now = Date.now()
  for (let i = 0; i < packs.length; i++) {
    const questions = packs[i].questions
    for (let j = 0; j < questions.length; j++) {
      if (questions[j].auditStatus !== 'reviewed') {
        questions[j].auditStatus = 'reviewed'
        questions[j].reviewedBy = '本机审核'
        questions[j].reviewedAt = now
        approved++
      }
    }
    packs[i].meta.checksum = computePackChecksum(questions)
    packs[i].meta.digestSha256 = computePackDigest(questions)
  }
  if (approved > 0) {
    await writePacks(context, packs)
    registerExternalExercises(flatten(packs))
  }
  return approved
}

/** 回滚到上一个可用内容包；没有备份时返回 false */
export async function rollbackImportedPack(context: common.Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const backupRaw = await store.get(BACKUP_PACKS_KEY, '[]')
  const backup = parsePacks(backupRaw as string)
  if (backup === undefined || backup.length === 0) {
    return false
  }
  const currentRaw = await store.get(PACKS_KEY, '[]')
  await store.put('imported_packs_rolledback', currentRaw as string)
  await store.put(PACKS_KEY, JSON.stringify(backup))
  await store.flush()
  registerExternalExercises(flatten(backup))
  return true
}

/** 完整性自检：校验全部内容包，返回问题清单 */
export async function verifyImportedPacks(context: common.Context): Promise<PackVerifyResult> {
  const packs = await readPacks(context)
  const issues = getLastPackIssues().slice()
  let questionCount = 0
  for (let i = 0; i < packs.length; i++) {
    questionCount += packs[i].questions.length
  }
  return {
    ok: issues.length === 0,
    packCount: packs.length,
    questionCount: questionCount,
    issues: issues
  }
}

/** 当前生效的内容包元数据（页面展示版本/校验码/题量） */
export async function getActivePackMeta(context: common.Context): Promise<ContentPackMeta[]> {
  const packs = await readPacks(context)
  const result: ContentPackMeta[] = []
  for (let i = 0; i < packs.length; i++) {
    result.push(packs[i].meta)
  }
  return result
}

/** 清空"我的题库" */
export async function clearImported(context: common.Context): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    await store.put(PACKS_KEY, '[]')
    await store.put(LEGACY_QUESTIONS_KEY, '[]')
    await store.flush()
  } catch (err) {
    console.error('清空导入题库失败')
  }
  registerExternalExercises([])
}

/** 页面"填入示例"用：3 道可校验通过的题 */
export function samplePack(): string {
  return '{\n' +
    '  "name": "我的四级冲刺",\n' +
    '  "version": "1.0.0",\n' +
    '  "questions": [\n' +
    '    {\n' +
    '      "knowledgePointId": "grammar-past-simple",\n' +
    '      "difficulty": 2,\n' +
    '      "stem": "He ___ to Beijing last year.",\n' +
    '      "options": ["goes", "went", "gone", "going"],\n' +
    '      "answerIndex": 1,\n' +
    '      "explanation": "last year 提示一般过去时，go 的过去式是 went。"\n' +
    '    },\n' +
    '    {\n' +
    '      "knowledgePointId": "grammar-present-perfect",\n' +
    '      "difficulty": 3,\n' +
    '      "stem": "She ___ in Shanghai since 2020.",\n' +
    '      "options": ["lives", "lived", "has lived", "is living"],\n' +
    '      "answerIndex": 2,\n' +
    '      "explanation": "since 2020 表示从过去持续到现在，用现在完成时 has lived。"\n' +
    '    },\n' +
    '    {\n' +
    '      "knowledgePointId": "grammar-relative-clause",\n' +
    '      "difficulty": 3,\n' +
    '      "stem": "The book ___ I bought yesterday is very useful.",\n' +
    '      "options": ["who", "which", "where", "when"],\n' +
    '      "answerIndex": 1,\n' +
    '      "explanation": "先行词是物 book，定语从句用 which 或 that 引导。"\n' +
    '    }\n' +
    '  ]\n' +
    '}'
}
