/**
 * AI 导师服务
 *
 * 已接入 OpenAI 兼容的大模型接口；Key 配置在 entry/src/main/ets/config/ModelConfig.ets。
 * 远程调用失败（未配置、断网、余额不足等）时自动回退到本地题库检索，
 * 并在回复中说明失败原因，不再静默返回通用文案。
 */

import { http } from '@kit.NetworkKit'
import { KnowledgePoint, KNOWLEDGE_POINTS } from '../models/KnowledgeCatalog'
import { Exercise, getExercisesForKnowledgePoint } from '../models/ExerciseBank'
import { chatCompletionsUrl, isAllowedApiBase } from '../config/ModelConfig'
import { getLlmConfig, isLlmConfigured } from './LlmConfigService'
import {
  classifyErrorMessage,
  clampInput,
  clampOutput,
  LLM_MAX_ATTEMPTS,
  msUntilNextRequest,
  retryDelayMs,
  sanitizeLog,
  tryAcquireRequestSlot
} from './LlmGuard'

// P1-08/P1-04：回答要能追溯到"依据"——题目 id 或知识点 id。
// 没有依据时不编造引用，直接说明"未检索到"。
export interface TutorReference {
  // exercise / knowledge
  kind: string
  id: string
  label: string
}

/**
 * 标准检索证据结构（P1-04）：
 * 知识点 ID、题目 ID、题干、选项、标准答案、标准解析、关联知识点、内容版本。
 * 模型只能基于这里的材料回答；页面也用它做"查看原题"。
 */
export interface TutorEvidence {
  kind: string
  id: string
  knowledgePointId: string
  knowledgePointName: string
  stem: string
  options: string[]
  answerIndex: number
  answerText: string
  explanation: string
  relatedKnowledgePointIds: string[]
  contentVersion: string
}

export interface TutorReply {
  text: string
  // remote-model / local-exercise / local-knowledge / local-guide
  source: string
  references: TutorReference[]
  // 完整证据（页面可展开查看原题与解析）
  evidences: TutorEvidence[]
}

// 检索候选：分数越高越相关
export interface TutorCandidate {
  kind: string
  id: string
  label: string
  score: number
  evidence: TutorEvidence | undefined
}

// 内容版本：内置题库随发版推进；导入题用内容包版本
const BUILTIN_CONTENT_VERSION: string = 'builtin-v1.2.0'

// 意图别名：用户不会总用知识点全名提问（P1-04 模糊问法召回）
interface IntentAlias {
  keywords: string[]
  knowledgePointId: string
}

const INTENT_ALIASES: IntentAlias[] = [
  { keywords: ['过去', 'yesterday', 'last week', '已经结束'], knowledgePointId: 'grammar-past-simple' },
  { keywords: ['have done', 'has done', 'since', 'for 2020', '完成时', 'did 的区别'], knowledgePointId: 'grammar-present-perfect' },
  { keywords: ['which', 'that', '先行词', '定语'], knowledgePointId: 'grammar-relative-clause' },
  { keywords: ['主干', '长难句', '句子结构', '成分', '主谓一致', 'the number of'], knowledgePointId: 'grammar-sentence-structure' },
  { keywords: ['虚拟', 'if 条件', 'if 从句', '与现在事实相反', 'wish', 'as if'], knowledgePointId: 'grammar-subjunctive' },
  { keywords: ['非谓语', 'to do', 'doing', '分词'], knowledgePointId: 'grammar-non-finite' },
  { keywords: ['although', 'though', '让步', '状语从句'], knowledgePointId: 'grammar-adverbial-clause' },
  { keywords: ['高级词汇', 'important', '作文词', '学术词'], knowledgePointId: 'vocab-academic-core' },
  { keywords: ['进行时', '正在', 'now'], knowledgePointId: 'grammar-present-continuous' },
  { keywords: ['三单', '第三人称'], knowledgePointId: 'grammar-third-person-singular' },
  { keywords: ['be 动词', 'am is are', '动词原形'], knowledgePointId: 'grammar-verb-base' },
  { keywords: ['名词从句', '宾语从句', '主语从句'], knowledgePointId: 'grammar-noun-clause' }
]

function compact(text: string): string {
  return text.replace(/\s+/g, '')
}

interface ChatPayloadMessage {
  role: string
  content: string
}

interface ChatPayload {
  model: string
  temperature: number
  messages: ChatPayloadMessage[]
}

interface ChatChoice {
  message: ChatPayloadMessage
}

interface ChatCompletion {
  choices: ChatChoice[]
}

interface ChatErrorDetail {
  message: string
}

interface ChatErrorBody {
  error: ChatErrorDetail
}

const TUTOR_SYSTEM_PROMPT: string =
  '你是一名耐心、严谨的英语语法老师。用中文回答，先给结论，再给简短解释；' +
  '涉及例句时给出英文并说明理由。回答控制在 200 字以内，不要使用 Markdown 标题。'

export function isRemoteTutorEnabled(): boolean {
  return isLlmConfigured()
}

let exerciseCache: Exercise[] = []
let cacheReady: boolean = false

function getAllExercises(): Exercise[] {
  if (cacheReady) {
    return exerciseCache
  }
  const list: Exercise[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const pool = getExercisesForKnowledgePoint(KNOWLEDGE_POINTS[i].id)
    for (let j = 0; j < pool.length; j++) {
      list.push(pool[j])
    }
  }
  exerciseCache = list
  cacheReady = true
  return list
}

function knowledgePointName(id: string): string {
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    if (KNOWLEDGE_POINTS[i].id === id) {
      return KNOWLEDGE_POINTS[i].name
    }
  }
  return '相关知识点'
}

/** 知识点关联扩展：前置 + 后继（图谱一层邻居），用于"跨知识点问题"的召回 */
function relatedKnowledgePointIds(id: string): string[] {
  const related: string[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point = KNOWLEDGE_POINTS[i]
    if (point.id === id) {
      for (let p = 0; p < point.prerequisiteIds.length; p++) {
        if (related.indexOf(point.prerequisiteIds[p]) < 0) {
          related.push(point.prerequisiteIds[p])
        }
      }
    } else if (point.prerequisiteIds.indexOf(id) >= 0) {
      if (related.indexOf(point.id) < 0) {
        related.push(point.id)
      }
    }
  }
  return related
}

function buildEvidence(exercise: Exercise): TutorEvidence {
  return {
    kind: 'exercise',
    id: exercise.id,
    knowledgePointId: exercise.knowledgePointId,
    knowledgePointName: knowledgePointName(exercise.knowledgePointId),
    stem: exercise.stem,
    options: exercise.options,
    answerIndex: exercise.answerIndex,
    answerText: exercise.options[exercise.answerIndex],
    explanation: exercise.explanation,
    relatedKnowledgePointIds: relatedKnowledgePointIds(exercise.knowledgePointId),
    contentVersion: exercise.version === undefined ? BUILTIN_CONTENT_VERSION : exercise.version
  }
}

function buildKnowledgeEvidence(id: string, description: string): TutorEvidence {
  return {
    kind: 'knowledge',
    id: id,
    knowledgePointId: id,
    knowledgePointName: knowledgePointName(id),
    stem: '',
    options: [],
    answerIndex: -1,
    answerText: '',
    explanation: description,
    relatedKnowledgePointIds: relatedKnowledgePointIds(id),
    contentVersion: BUILTIN_CONTENT_VERSION
  }
}

function splitTerms(question: string): string[] {
  const terms: string[] = []
  const parts = question.split(/[\s，。？！、；：,.?!;:()（）]+/)
  for (let i = 0; i < parts.length; i++) {
    const term = parts[i].trim()
    if (term.length >= 2) {
      terms.push(term)
    }
  }
  return terms
}

/**
 * 检索候选：题目优先，其次是知识点。
 * 纯函数，不依赖网络与存储，便于离线自检与"检索无结果"的边界验证。
 *
 * P1-04：每条候选都带完整证据（题干/选项/答案/解析/关联知识点/内容版本）。
 */
export function retrieveCandidates(question: string, limit: number = 3): TutorCandidate[] {
  const text = question.trim()
  const result: TutorCandidate[] = []
  if (text.length === 0) {
    return result
  }
  const terms = splitTerms(text)
  const exercises = getAllExercises()

  // 1) 题目：题干命中权重 2（原文题干再 +3），解析命中权重 1
  const exerciseHits: TutorCandidate[] = []
  for (let i = 0; i < exercises.length; i++) {
    const item = exercises[i]
    let score = 0
    if (text.indexOf(item.stem.trim()) >= 0 && item.stem.trim().length >= 8) {
      score += 3
    }
    for (let t = 0; t < terms.length; t++) {
      const term = terms[t]
      if (item.stem.indexOf(term) >= 0) {
        score += 2
      }
      if (item.explanation.indexOf(term) >= 0) {
        score += 1
      }
    }
    if (score > 0) {
      exerciseHits.push({
        kind: 'exercise',
        id: item.id,
        label: knowledgePointName(item.knowledgePointId) + '｜' + item.stem,
        score: score,
        evidence: buildEvidence(item)
      })
    }
  }
  exerciseHits.sort((a: TutorCandidate, b: TutorCandidate) => b.score - a.score)

  // 2) 知识点：名称/简称命中，描述命中权重 1，意图别名权重 6
  const compactText = compact(text)
  const pointHits: TutorCandidate[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point = KNOWLEDGE_POINTS[i]
    let score = 0
    if (compactText.indexOf(compact(point.name)) >= 0) {
      score += 4
    }
    if (point.shortName.length >= 2 && compactText.indexOf(compact(point.shortName)) >= 0) {
      score += 2
    }
    for (let t = 0; t < terms.length; t++) {
      if (point.description.indexOf(terms[t]) >= 0) {
        score += 1
      }
    }
    for (let a = 0; a < INTENT_ALIASES.length; a++) {
      const alias = INTENT_ALIASES[a]
      if (alias.knowledgePointId !== point.id) {
        continue
      }
      for (let k = 0; k < alias.keywords.length; k++) {
        if (compactText.indexOf(compact(alias.keywords[k])) >= 0) {
          score += 6
        }
      }
    }
    if (score > 0) {
      pointHits.push({
        kind: 'knowledge',
        id: point.id,
        label: point.name,
        score: score,
        evidence: buildKnowledgeEvidence(point.id, point.description)
      })
    }
  }
  pointHits.sort((a: TutorCandidate, b: TutorCandidate) => b.score - a.score)

  // 3) 合并排序：让高置信的知识点（意图别名命中）能排到题目前面，
  //    同时保证不超过 limit。
  const merged: TutorCandidate[] = []
  for (let i = 0; i < exerciseHits.length; i++) {
    merged.push(exerciseHits[i])
  }
  for (let i = 0; i < pointHits.length; i++) {
    merged.push(pointHits[i])
  }
  merged.sort((a: TutorCandidate, b: TutorCandidate) => b.score - a.score)
  for (let i = 0; i < merged.length && result.length < limit; i++) {
    result.push(merged[i])
  }

  // 至少保留一条知识点依据（若召回到），避免"全是题、没有考点"
  if (pointHits.length > 0 && firstKind(result, 'knowledge') === undefined) {
    if (result.length >= limit && result.length > 0) {
      result[result.length - 1] = pointHits[0]
    } else {
      result.push(pointHits[0])
    }
  }
  return result
}

// 图谱扩展召回：在当前候选之外，补上关联知识点（只用于知识点类问题）
export function expandWithRelated(candidates: TutorCandidate[], limit: number = 3): TutorCandidate[] {
  const result: TutorCandidate[] = []
  for (let i = 0; i < candidates.length && result.length < limit; i++) {
    result.push(candidates[i])
  }
  for (let i = 0; i < candidates.length && result.length < limit; i++) {
    const evidence = candidates[i].evidence
    if (evidence === undefined) {
      continue
    }
    for (let r = 0; r < evidence.relatedKnowledgePointIds.length && result.length < limit; r++) {
      const id = evidence.relatedKnowledgePointIds[r]
      let exists = false
      for (let k = 0; k < result.length; k++) {
        if (result[k].id === id) {
          exists = true
        }
      }
      if (exists) {
        continue
      }
      const point = KNOWLEDGE_POINTS.filter((item) => item.id === id)[0]
      if (point === undefined) {
        continue
      }
      result.push({
        kind: 'knowledge',
        id: point.id,
        label: point.name,
        score: 1,
        evidence: buildKnowledgeEvidence(point.id, point.description)
      })
    }
  }
  return result
}

function referencesOf(candidates: TutorCandidate[]): TutorReference[] {
  const refs: TutorReference[] = []
  for (let i = 0; i < candidates.length; i++) {
    refs.push({
      kind: candidates[i].kind,
      id: candidates[i].id,
      label: candidates[i].label
    })
  }
  return refs
}

function evidencesOf(candidates: TutorCandidate[]): TutorEvidence[] {
  const list: TutorEvidence[] = []
  for (let i = 0; i < candidates.length; i++) {
    const evidence = candidates[i].evidence
    if (evidence !== undefined) {
      list.push(evidence)
    }
  }
  return list
}

function firstKind(candidates: TutorCandidate[], kind: string): TutorCandidate | undefined {
  for (let i = 0; i < candidates.length; i++) {
    if (candidates[i].kind === kind) {
      return candidates[i]
    }
  }
  return undefined
}

/**
 * 本地回答（离线/回退）。
 * P1-04：答案、解析、引用全部来自同一份检索证据，避免"引用了 A 题却讲了 B 题"。
 */
function localAnswer(question: string): TutorReply {
  const text = question.trim()
  if (text.length === 0) {
    return {
      text: '把你想问的题目或知识点发给我，比如「一般过去时怎么判断」「这道题为什么错」。',
      source: 'local-guide',
      references: [],
      evidences: []
    }
  }

  const candidates = retrieveCandidates(question, 3)
  const exerciseHit = firstKind(candidates, 'exercise')
  if (exerciseHit !== undefined && exerciseHit.score >= 2 && exerciseHit.evidence !== undefined) {
    const evidence = exerciseHit.evidence
    return {
      text: '这道题考的是「' + evidence.knowledgePointName + '」。\n\n' +
        evidence.stem + '\n\n' + evidence.explanation + '\n\n正确答案是：' +
        evidence.answerText +
        '。如果还想练同类题，可以去「AI 练习」或「错题重做」继续巩固。',
      source: 'local-exercise',
      references: referencesOf(candidates),
      evidences: evidencesOf(candidates)
    }
  }

  const knowledgeHit = firstKind(candidates, 'knowledge')
  if (knowledgeHit !== undefined && knowledgeHit.evidence !== undefined) {
    const evidence = knowledgeHit.evidence
    return {
      text: '「' + evidence.knowledgePointName + '」的要点：' + evidence.explanation + '\n\n' +
        '建议先做该知识点的专项练习，错题会自动进入错题本；' +
        '如果这个点已经掌握，可以去「复习中心」按遗忘曲线巩固。',
      source: 'local-knowledge',
      references: referencesOf(candidates),
      evidences: evidencesOf(candidates)
    }
  }

  // 兜底：给出可执行的下一步，不编造任何引用
  return {
    text: '我暂时没有在题库里检索到直接相关的内容。你可以换个说法，或者试试：\n' +
      '· 发一句原题，我帮你定位考点\n' +
      '· 问某个语法点（如「现在完成时」）\n' +
      '· 说「我的错题」，我告诉你下一步该练什么',
    source: 'local-guide',
    references: [],
    evidences: []
  }
}

function describeHttpError(raw: string): string {
  try {
    const body = JSON.parse(raw) as ChatErrorBody
    if (body.error !== undefined && body.error.message !== undefined) {
      return body.error.message
    }
  } catch (err) {
    // 非 JSON 错误体，直接返回原始文本
  }
  return raw
}

async function askRemote(question: string, candidates: TutorCandidate[]): Promise<string> {
  const config = getLlmConfig()
  // 云端地址必须是 HTTPS（本地回环调试除外）；请求频率受限，避免连续点击打满额度
  if (!isAllowedApiBase(config.apiBase)) {
    throw new Error('endpoint-invalid')
  }
  if (!tryAcquireRequestSlot()) {
    const waitMs = msUntilNextRequest()
    throw new Error('rate-limit: 请 ' + Math.ceil(waitMs / 1000) + ' 秒后再试')
  }
  const header: Record<string, string> = {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer ' + config.apiKey
  }
  // P1-08：把检索到的完整证据（题干/选项/答案/解析）一起给模型，
  // 并要求资料不足时明确说不确定，避免编造不存在的考点。
  let grounding = ''
  for (let i = 0; i < candidates.length; i++) {
    const evidence = candidates[i].evidence
    if (evidence === undefined) {
      grounding = grounding + (i + 1) + '. [' + candidates[i].kind + '] ' + candidates[i].label + '\n'
      continue
    }
    if (evidence.kind === 'exercise') {
      grounding = grounding + (i + 1) + '. [题目 ' + evidence.id + '｜' +
        evidence.knowledgePointName + ']\n   题干：' + evidence.stem +
        '\n   选项：' + evidence.options.join(' / ') +
        '\n   答案：' + evidence.answerText +
        '\n   解析：' + evidence.explanation +
        '\n   内容版本：' + evidence.contentVersion + '\n'
    } else {
      grounding = grounding + (i + 1) + '. [知识点 ' + evidence.id + '｜' +
        evidence.knowledgePointName + ']\n   要点：' + evidence.explanation +
        '\n   内容版本：' + evidence.contentVersion + '\n'
    }
  }
  if (grounding.length === 0) {
    grounding = '（本次没有检索到题库或知识点资料）'
  }
  const systemPrompt = TUTOR_SYSTEM_PROMPT +
    '\n\n只能依据下面列出的资料回答；资料不足以回答时，明确说"题库里没有直接依据"，不要编造引用。\n' +
    '资料：\n' + grounding

  const messages: ChatPayloadMessage[] = [
    { role: 'system', content: systemPrompt },
    { role: 'user', content: question }
  ]
  const payload: ChatPayload = {
    model: config.model,
    temperature: 0.4,
    messages: messages
  }

  const client = http.createHttp()
  try {
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: header,
      extraData: JSON.stringify(payload),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 30000
    }
    const response = await client.request(chatCompletionsUrl(config.apiBase), options)

    const raw = String(response.result)
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error('HTTP ' + response.responseCode + '：' + describeHttpError(raw))
    }

    const body = JSON.parse(raw) as ChatCompletion
    if (body.choices === undefined || body.choices.length === 0) {
      throw new Error('模型没有返回内容')
    }
    const content = body.choices[0].message.content.trim()
    if (content.length === 0) {
      throw new Error('模型返回内容为空')
    }
    return clampOutput(content)
  } finally {
    client.destroy()
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(resolve, ms)
  })
}

export async function askTutor(question: string): Promise<TutorReply> {
  const text = question.trim()
  if (text.length === 0 || !isRemoteTutorEnabled()) {
    return localAnswer(text)
  }

  const safeQuestion = clampInput(text)
  const candidates = retrieveCandidates(text, 3)
  let lastMessage = '模型调用失败'
  for (let attempt = 0; attempt < LLM_MAX_ATTEMPTS; attempt++) {
    try {
      const answer = await askRemote(safeQuestion, candidates)
      return {
        text: answer,
        source: 'remote-model',
        references: referencesOf(candidates),
        evidences: evidencesOf(candidates)
      }
    } catch (err) {
      const error = err as Error
      const info = classifyErrorMessage(error.message)
      lastMessage = info.message
      console.warn(sanitizeLog('AI 导师云端调用失败：' + error.message, getLlmConfig().apiKey))
      if (!info.retryable || attempt >= LLM_MAX_ATTEMPTS - 1) {
        break
      }
      await sleep(retryDelayMs(attempt))
    }
  }

  const local = localAnswer(text)
  return {
    text: '（模型调用失败：' + lastMessage + '，已切换到本地知识库）\n\n' + local.text,
    source: local.source,
    references: local.references,
    evidences: local.evidences
  }
}
