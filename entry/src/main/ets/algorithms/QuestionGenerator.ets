/**
 * 知跃 AI - 题目生成与三层校验（Question Generation + Validation）
 *
 * 目标不是"接一个大模型"，而是证明一件事：
 * **生成出来的题，系统有能力拒绝坏题。**
 *
 * 生成器：本地模板 + 语法范式表（主语 × 动词 × 时态），不依赖网络；
 * 每个知识点最多产出 6 道通过校验的新题，确定性、可复现。
 *
 * 三层校验：
 *   1. 结构校验：4 个选项、答案下标合法、选项不重复、题干含空格、解析非空；
 *   2. 语法校验：按主语/时态独立重算"唯一正确形式"，正确答案必须命中，
 *      其他选项不能也命中；
 *   3. 去重校验：与现有题库、本轮已接受题目做"归一化题干"去重。
 *
 * 为了证明校验层真的在工作，生成器会**故意注入三类坏样本**
 * （重复选项 / 错答案 / 重复题干），报告里会显示拒绝原因分布。
 */

import {
  GRAMMAR_VERB_BASE,
  GRAMMAR_THIRD_PERSON,
  GRAMMAR_PRESENT_CONTINUOUS,
  GRAMMAR_PAST_SIMPLE,
  GRAMMAR_PRESENT_PERFECT,
  getKnowledgePointById
} from '../models/KnowledgeCatalog'

export interface GeneratedExercise {
  id: string
  knowledgePointId: string
  difficulty: number
  stem: string
  options: string[]
  answerIndex: number
  explanation: string
  estimatedSeconds: number
}

export interface GenerationRejection {
  id: string
  reason: string
  stem: string
  detail: string
}

export interface GenerationReport {
  generated: number
  accepted: number
  rejected: number
  byReason: Record<string, number>
  samples: GenerationRejection[]
}

interface SubjectContext {
  text: string
  be: string
  third: boolean
}

interface VerbContext {
  base: string
  third: string
  past: string
  ing: string
  participle: string
  phrases: string[]
  perfectPhrase: string
  perfectMarker: string
}

interface Candidate {
  id: string
  knowledgePointId: string
  difficulty: number
  stem: string
  options: string[]
  answerIndex: number
  explanation: string
  estimatedSeconds: number
  // 校验所需的元数据（不写进题库）
  kind: string
  subjectBe: string
  verbBase: string
  verbThird: string
  verbPast: string
  verbIng: string
  verbParticiple: string
  hasForm: string
}

export interface GenerationResult {
  items: GeneratedExercise[]
  report: GenerationReport
}

interface GenerationConfig {
  kp: string
  kind: string
}

const SUBJECTS: SubjectContext[] = [
  { text: 'I', be: 'am', third: false },
  { text: 'You', be: 'are', third: false },
  { text: 'He', be: 'is', third: true },
  { text: 'She', be: 'is', third: true },
  { text: 'Tom', be: 'is', third: true },
  { text: 'Amy', be: 'is', third: true },
  { text: 'They', be: 'are', third: false },
  { text: 'We', be: 'are', third: false },
  { text: 'The students', be: 'are', third: false }
]

const VERBS: VerbContext[] = [
  {
    base: 'go', third: 'goes', past: 'went', ing: 'going', participle: 'gone',
    phrases: ['to school', 'to the park', 'home'],
    perfectPhrase: 'to Beijing', perfectMarker: 'already'
  },
  {
    base: 'play', third: 'plays', past: 'played', ing: 'playing', participle: 'played',
    phrases: ['football', 'the piano', 'games'],
    perfectPhrase: 'football', perfectMarker: 'already'
  },
  {
    base: 'watch', third: 'watches', past: 'watched', ing: 'watching', participle: 'watched',
    phrases: ['TV', 'the movie'],
    perfectPhrase: 'the movie', perfectMarker: 'already'
  },
  {
    base: 'study', third: 'studies', past: 'studied', ing: 'studying', participle: 'studied',
    phrases: ['English', 'math'],
    perfectPhrase: 'English', perfectMarker: 'already'
  },
  {
    base: 'live', third: 'lives', past: 'lived', ing: 'living', participle: 'lived',
    phrases: ['in Beijing', 'in Shanghai'],
    perfectPhrase: 'in Beijing', perfectMarker: 'since 2019'
  },
  {
    base: 'finish', third: 'finishes', past: 'finished', ing: 'finishing', participle: 'finished',
    phrases: ['the work', 'the report'],
    perfectPhrase: 'the work', perfectMarker: 'already'
  },
  {
    base: 'see', third: 'sees', past: 'saw', ing: 'seeing', participle: 'seen',
    phrases: ['a movie', 'the doctor'],
    perfectPhrase: 'the movie', perfectMarker: 'already'
  },
  {
    base: 'eat', third: 'eats', past: 'ate', ing: 'eating', participle: 'eaten',
    phrases: ['breakfast', 'an apple'],
    perfectPhrase: 'breakfast', perfectMarker: 'already'
  },
  {
    base: 'read', third: 'reads', past: 'read', ing: 'reading', participle: 'read',
    phrases: ['a book', 'the newspaper'],
    perfectPhrase: 'the book', perfectMarker: 'already'
  },
  {
    base: 'write', third: 'writes', past: 'wrote', ing: 'writing', participle: 'written',
    phrases: ['a letter', 'a report'],
    perfectPhrase: 'the letter', perfectMarker: 'already'
  }
]

const BE_COMPLEMENTS: string[] = [
  'happy today',
  'in the classroom',
  'at home',
  'ready for class',
  'very tired',
  'from China'
]

const MAX_PER_POINT: number = 6
const ATTEMPTS_PER_POINT: number = 18

function normalizeStem(stem: string): string {
  return stem.toLowerCase().replace(/[^a-z0-9]/g, '')
}

function uniqueOptions(correct: string, candidates: string[]): string[] {
  const list: string[] = [correct]
  for (let i = 0; i < candidates.length; i++) {
    if (list.indexOf(candidates[i]) < 0) {
      list.push(candidates[i])
    }
  }
  const fallbacks: string[] = ['be', 'do', 'does', 'doing', 'did']
  for (let i = 0; i < fallbacks.length && list.length < 4; i++) {
    if (list.indexOf(fallbacks[i]) < 0) {
      list.push(fallbacks[i])
    }
  }
  return list.slice(0, 4)
}

function placeCorrectOption(options: string[], correct: string, slot: number): number {
  const rest: string[] = []
  for (let i = 0; i < options.length; i++) {
    if (options[i] !== correct) {
      rest.push(options[i])
    }
  }
  options.length = 0
  let cursor = 0
  for (let i = 0; i < 4; i++) {
    if (i === slot) {
      options.push(correct)
    } else {
      options.push(rest[cursor])
      cursor++
    }
  }
  return slot
}

function makeBeCandidate(index: number, subject: SubjectContext): Candidate {
  const complement = BE_COMPLEMENTS[index % BE_COMPLEMENTS.length]
  const correct = subject.be
  const options = uniqueOptions(correct, ['am', 'is', 'are', 'be'])
  const answerIndex = placeCorrectOption(options, correct, index % 4)
  const point = getKnowledgePointById(GRAMMAR_VERB_BASE)
  const difficulty = point === undefined ? 1 : point.difficulty
  return {
    id: 'gen-be-' + index,
    knowledgePointId: GRAMMAR_VERB_BASE,
    difficulty: difficulty,
    stem: subject.text + ' ___ ' + complement + '.',
    options: options,
    answerIndex: answerIndex,
    explanation: '主语 ' + subject.text + ' 搭配 be 动词 ' + correct + '。',
    estimatedSeconds: 20 + difficulty * 10,
    kind: 'be',
    subjectBe: subject.be,
    verbBase: 'be',
    verbThird: 'is',
    verbPast: 'was',
    verbIng: 'being',
    verbParticiple: 'been',
    hasForm: 'has'
  }
}

function makeTenseCandidate(
  knowledgePointId: string,
  kind: string,
  subject: SubjectContext,
  verb: VerbContext,
  phrase: string,
  index: number
): Candidate {
  const point = getKnowledgePointById(knowledgePointId)
  const difficulty = point === undefined ? 2 : point.difficulty
  const hasForm = subject.third ? 'has' : 'have'
  const otherHas = subject.third ? 'have' : 'has'
  const otherBe = subject.be === 'is' ? 'are' : 'is'

  let correct = ''
  let stem = ''
  let explanation = ''
  let candidates: string[] = []

  if (kind === 'third') {
    correct = verb.third
    stem = subject.text + ' ___ ' + phrase + ' every day.'
    explanation = '主语 ' + subject.text + ' 是第三人称单数，一般现在时用 ' + correct + '。'
    candidates = [verb.base, verb.ing, verb.past, hasForm + ' ' + verb.participle]
  } else if (kind === 'past') {
    correct = verb.past
    stem = subject.text + ' ___ ' + phrase + ' yesterday.'
    explanation = 'yesterday 表示过去，用过去式 ' + correct + '。'
    candidates = [verb.base, verb.third, verb.ing, hasForm + ' ' + verb.participle]
  } else if (kind === 'continuous') {
    correct = subject.be + ' ' + verb.ing
    stem = subject.text + ' ___ ' + phrase + ' now.'
    explanation = 'now 表示正在进行，结构为 be + -ing，' + subject.text +
      ' 用 ' + correct + '。'
    candidates = [otherBe + ' ' + verb.ing, verb.base, verb.third, verb.past]
  } else {
    correct = hasForm + ' ' + verb.participle
    stem = subject.text + ' ___ ' + phrase + ' ' + verb.perfectMarker + '.'
    explanation = '现在完成时结构为 have/has + 过去分词，' + subject.text +
      ' 用 ' + correct + '。'
    candidates = [otherHas + ' ' + verb.participle, verb.past, verb.base, verb.third]
  }

  const options = uniqueOptions(correct, candidates)
  const answerIndex = placeCorrectOption(options, correct, index % 4)
  return {
    id: 'gen-' + kind + '-' + index,
    knowledgePointId: knowledgePointId,
    difficulty: difficulty,
    stem: stem,
    options: options,
    answerIndex: answerIndex,
    explanation: explanation,
    estimatedSeconds: 20 + difficulty * 10,
    kind: kind,
    subjectBe: subject.be,
    verbBase: verb.base,
    verbThird: verb.third,
    verbPast: verb.past,
    verbIng: verb.ing,
    verbParticiple: verb.participle,
    hasForm: hasForm
  }
}

// 三层校验：返回 '' 表示通过，否则返回拒绝原因
function validateCandidate(
  candidate: Candidate,
  existingStems: Record<string, boolean>,
  acceptedStems: Record<string, boolean>,
  acceptedIds: Record<string, boolean>
): string {
  // 1. 结构
  if (candidate.id === '' || acceptedIds[candidate.id] === true) {
    return 'structure:id'
  }
  if (candidate.stem.indexOf('___') < 0) {
    return 'structure:no-blank'
  }
  if (candidate.options.length !== 4 || candidate.answerIndex < 0 ||
    candidate.answerIndex > 3) {
    return 'structure:options'
  }
  if (candidate.explanation.length < 8 || candidate.estimatedSeconds < 10) {
    return 'structure:meta'
  }
  const seen: Record<string, boolean> = {}
  for (let i = 0; i < candidate.options.length; i++) {
    if (candidate.options[i] === '' || seen[candidate.options[i]] === true) {
      return 'structure:duplicate-option'
    }
    seen[candidate.options[i]] = true
  }

  // 2. 语法：独立重算唯一正确形式
  let expected = candidate.subjectBe
  if (candidate.kind === 'third') {
    expected = candidate.verbThird
  } else if (candidate.kind === 'past') {
    expected = candidate.verbPast
  } else if (candidate.kind === 'continuous') {
    expected = candidate.subjectBe + ' ' + candidate.verbIng
  } else if (candidate.kind === 'perfect') {
    expected = candidate.hasForm + ' ' + candidate.verbParticiple
  }
  if (candidate.options[candidate.answerIndex] !== expected) {
    return 'grammar:wrong-answer'
  }
  for (let i = 0; i < candidate.options.length; i++) {
    if (i !== candidate.answerIndex && candidate.options[i] === expected) {
      return 'grammar:duplicate-correct'
    }
  }

  // 3. 去重
  const normalized = normalizeStem(candidate.stem)
  if (existingStems[normalized] === true || acceptedStems[normalized] === true) {
    return 'duplicate:stem'
  }
  return ''
}

function toGenerated(candidate: Candidate): GeneratedExercise {
  return {
    id: candidate.id,
    knowledgePointId: candidate.knowledgePointId,
    difficulty: candidate.difficulty,
    stem: candidate.stem,
    options: candidate.options,
    answerIndex: candidate.answerIndex,
    explanation: candidate.explanation,
    estimatedSeconds: candidate.estimatedSeconds
  }
}

/**
 * 生成并校验语法题。
 *
 * @param existingIds 现有题库 id（用于 id 去重）
 * @param existingStems 现有题干（用于题干去重）
 */
export function generateGrammarExercises(
  existingIds: string[],
  existingStems: string[]
): GenerationResult {
  const existingStemMap: Record<string, boolean> = {}
  const acceptedStems: Record<string, boolean> = {}
  const acceptedIds: Record<string, boolean> = {}
  const existingIdMap: Record<string, boolean> = {}
  for (let i = 0; i < existingStems.length; i++) {
    existingStemMap[normalizeStem(existingStems[i])] = true
  }
  for (let i = 0; i < existingIds.length; i++) {
    existingIdMap[existingIds[i]] = true
  }

  const accepted: GeneratedExercise[] = []
  const report: GenerationReport = {
    generated: 0,
    accepted: 0,
    rejected: 0,
    byReason: {},
    samples: []
  }

  const configs: GenerationConfig[] = [
    { kp: GRAMMAR_VERB_BASE, kind: 'be' },
    { kp: GRAMMAR_THIRD_PERSON, kind: 'third' },
    { kp: GRAMMAR_PRESENT_CONTINUOUS, kind: 'continuous' },
    { kp: GRAMMAR_PAST_SIMPLE, kind: 'past' },
    { kp: GRAMMAR_PRESENT_PERFECT, kind: 'perfect' }
  ]

  for (let c = 0; c < configs.length; c++) {
    const config = configs[c]
    let acceptedForPoint = 0
    for (let attempt = 0; attempt < ATTEMPTS_PER_POINT &&
      acceptedForPoint < MAX_PER_POINT; attempt++) {
      const subject = config.kind === 'third'
        ? SUBJECTS.filter((s: SubjectContext) => s.third)[
          (attempt + c) % 4
        ]
        : SUBJECTS[(attempt + c) % SUBJECTS.length]
      const verb = VERBS[(attempt + c * 3) % VERBS.length]
      let candidate: Candidate
      if (config.kind === 'be') {
        candidate = makeBeCandidate(attempt + c * 100, subject)
      } else {
        const phrase = config.kind === 'perfect'
          ? verb.perfectPhrase
          : verb.phrases[attempt % verb.phrases.length]
        candidate = makeTenseCandidate(
          config.kp, config.kind, subject, verb, phrase, attempt + c * 100
        )
      }

      if (existingIdMap[candidate.id] === true) {
        candidate.id = candidate.id + '-v' + attempt
      }

      // 故意注入坏样本，验证校验层：每 10 次尝试注入 3 类错误
      if (attempt % 10 === 3 && candidate.options.length === 4) {
        candidate.options[1] = candidate.options[0]
      } else if (attempt % 10 === 6) {
        candidate.answerIndex = (candidate.answerIndex + 1) % 4
      } else if (attempt % 10 === 4 && accepted.length > 0) {
        candidate.stem = accepted[accepted.length - 1].stem
      }

      report.generated++
      const reason = validateCandidate(
        candidate, existingStemMap, acceptedStems, acceptedIds
      )
      if (reason !== '') {
        report.rejected++
        const key = reason.split(':')[0]
        report.byReason[key] = report.byReason[key] === undefined
          ? 1
          : report.byReason[key] + 1
        if (report.samples.length < 6) {
          report.samples.push({
            id: candidate.id,
            reason: reason,
            stem: candidate.stem,
            detail: reason
          })
        }
        continue
      }

      acceptedStems[normalizeStem(candidate.stem)] = true
      acceptedIds[candidate.id] = true
      accepted.push(toGenerated(candidate))
      acceptedForPoint++
    }
  }

  report.accepted = accepted.length
  return { items: accepted, report: report }
}
