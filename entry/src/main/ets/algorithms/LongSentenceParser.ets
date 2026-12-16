/**
 * 知跃 AI - 长难句解析（离线规则版）
 *
 * 目标：给四六级阅读里的长句一个"可解释的骨架"：
 *   主干（主语/谓语/宾语）+ 从句/非谓语 + 翻译顺序提示。
 *
 * 这不是大模型，而是可单测的规则解析器：
 *   · 先按逗号/分号切分
 *   · 识别 although/because/if/when/that/which/who/what/to do/-ing/-ed
 *   · 主句取"没有引导词"的段；没有逗号时按关系词/名词从句拆
 *   · 主干用有限动词表 + 词形启发式定位
 *
 * 输出是"提示级"而不是"精确句法树"；复杂句允许降级为"找到主干 + 标出从句"。
 */

export interface SentencePart {
  text: string
  role: string
  explanation: string
}

export interface LongSentenceAnalysis {
  original: string
  mainClause: string
  subject: string
  predicate: string
  object: string
  parts: SentencePart[]
  hints: string[]
  source: string
}

const BE_AUX: string[] = [
  'am', 'is', 'are', 'was', 'were', 'be', 'been', 'being',
  'has', 'have', 'had', 'do', 'does', 'did',
  'can', 'could', 'will', 'would', 'shall', 'should',
  'may', 'might', 'must'
]

const IRREGULAR_VERBS: string[] = [
  'said', 'made', 'went', 'came', 'saw', 'knew', 'thought',
  'took', 'gave', 'found', 'told', 'became', 'left', 'felt',
  'brought', 'began', 'kept', 'held', 'wrote', 'stood',
  'heard', 'let', 'meant', 'set', 'met', 'ran', 'paid',
  'sat', 'spoke', 'lay', 'led', 'grew', 'lost', 'fell',
  'sent', 'built', 'understood', 'drew', 'broke', 'spent',
  'cut', 'rose', 'drove', 'bought', 'wore', 'chose'
]

const SUBORDINATORS: string[] = [
  'although', 'though', 'because', 'since', 'if', 'unless',
  'when', 'while', 'before', 'after', 'as', 'that', 'which',
  'who', 'whom', 'whose', 'where', 'what', 'whether', 'why'
]

const PREPOSITIONS: string[] = [
  'before', 'after', 'in', 'on', 'at', 'for', 'with', 'from',
  'by', 'during', 'under', 'over', 'to', 'about', 'of'
]

function normalize(input: string): string {
  return input.replace(/\s+/g, ' ').trim()
}

function wordsOf(input: string): string[] {
  const cleaned = input.replace(/[.,;:!?]+$/g, '')
  return cleaned.length === 0 ? [] : cleaned.split(' ')
}

function lower(word: string): string {
  return word.toLowerCase().replace(/[^a-z']/g, '')
}

function isVerb(word: string): boolean {
  const w = lower(word)
  if (w.length === 0) {
    return false
  }
  if (BE_AUX.indexOf(w) >= 0 || IRREGULAR_VERBS.indexOf(w) >= 0) {
    return true
  }
  if (w.endsWith('ed') && w.length > 3) {
    return true
  }
  if (w.endsWith('es') && w.length > 3) {
    return true
  }
  if (w.endsWith('s') && !w.endsWith('ss') && w.length > 3 &&
    w !== 'this' && w !== 'his' && w !== 'its' && w !== 'us') {
    return true
  }
  return false
}

function firstVerbIndex(tokens: string[], start: number): number {
  for (let i = start; i < tokens.length; i++) {
    if (isVerb(tokens[i])) {
      return i
    }
  }
  return -1
}

function lastVerbIndex(tokens: string[]): number {
  for (let i = tokens.length - 1; i >= 0; i--) {
    if (isVerb(tokens[i])) {
      return i
    }
  }
  return -1
}

function hasLeadingSubordinator(tokens: string[]): boolean {
  if (tokens.length === 0) {
    return false
  }
  const first = lower(tokens[0])
  if (SUBORDINATORS.indexOf(first) >= 0) {
    return true
  }
  // 句首的非谓语/不定式也视为修饰成分，不是主句
  if (first === 'to' || first.endsWith('ing') || first.endsWith('ed')) {
    return true
  }
  return false
}

function classifyPart(text: string): SentencePart {
  const tokens = wordsOf(text)
  const first = tokens.length === 0 ? '' : lower(tokens[0])
  let role = '修饰成分'
  let explanation = '先把它当作补充信息，找到它修饰的名词或动作。'

  if (first === 'although' || first === 'though' ||
    (first === 'even' && tokens.length > 1 && lower(tokens[1]) === 'though')) {
    role = '让步状语从句'
    explanation = 'Although/though 引导让步，翻译成“虽然……”，主句通常在后面。'
  } else if (first === 'because' || first === 'since' || first === 'as') {
    role = '原因状语从句'
    explanation = 'Because/since/as 引导原因，翻译成“因为/由于……”。'
  } else if (first === 'if' || first === 'unless') {
    role = '条件状语从句'
    explanation = 'If/unless 引导条件，翻译成“如果/除非……”。'
  } else if ((first === 'before' || first === 'after') &&
    firstVerbIndex(tokens, 1) < 0) {
    role = '介词短语'
    explanation = 'before/after + 名词是介词短语，作时间状语；不是从句。'
  } else if (first === 'when' || first === 'while' ||
    first === 'before' || first === 'after' || first === 'as') {
    role = '时间状语从句'
    explanation = 'When/while/before/after 引导时间，先确定动作发生的先后。'
  } else if (first === 'that' || first === 'which' || first === 'who' ||
    first === 'whom' || first === 'whose' || first === 'where') {
    role = '定语从句'
    explanation = '关系词引导定语从句，修饰前面的名词；先找先行词。'
  } else if (first === 'what' || first === 'whether') {
    role = '名词性从句'
    explanation = 'What/whether 引导名词性从句，整体在句子里充当主语/宾语/表语。'
  } else if (first === 'to') {
    role = '不定式'
    explanation = 'to do 表示目的、将来或具体动作，常作目的状语。'
  } else if (first.endsWith('ing')) {
    role = '现在分词'
    explanation = '现在分词表示主动/伴随，逻辑主语通常与主句主语一致。'
  } else if (first.endsWith('ed')) {
    role = '过去分词'
    explanation = '过去分词表示被动/完成，先判断它修饰的名词。'
  } else if (PREPOSITIONS.indexOf(first) >= 0) {
    role = '介词短语'
    explanation = '介词短语常作时间/地点/方式状语；先确定它修饰哪个动作或名词。'
  }

  return {
    text: normalize(text),
    role: role,
    explanation: explanation
  }
}

function skeletonOf(mainClause: string): string[] {
  const tokens = wordsOf(mainClause)
  if (tokens.length === 0) {
    return ['', '', '']
  }

  let verbIndex = firstVerbIndex(tokens, 0)
  if (verbIndex <= 0) {
    return [normalize(mainClause), '', '']
  }

  // 主语从句：What he said surprised everyone → 第一个动词在从句内，
  // 真正的谓语是后面那个动词。
  if (lower(tokens[0]) === 'what' || lower(tokens[0]) === 'whether') {
    const nextVerb = firstVerbIndex(tokens, verbIndex + 1)
    if (nextVerb > verbIndex) {
      verbIndex = nextVerb
    }
  }

  let predicate = tokens[verbIndex]
  // be/助动词 + 实义动词：was built / has finished
  if (BE_AUX.indexOf(lower(tokens[verbIndex])) >= 0 &&
    verbIndex + 1 < tokens.length && isVerb(tokens[verbIndex + 1])) {
    predicate = predicate + ' ' + tokens[verbIndex + 1]
  }

  const subject = tokens.slice(0, verbIndex).join(' ')
  const object = tokens.slice(verbIndex + 1).join(' ')
  return [normalize(subject), normalize(predicate), normalize(object)]
}

export function parseLongSentence(input: string): LongSentenceAnalysis {
  const original = normalize(input)
  if (original.length === 0) {
    return {
      original: '',
      mainClause: '',
      subject: '',
      predicate: '',
      object: '',
      parts: [],
      hints: ['请输入一个英文句子，例如：Although he was tired, he finished the report.'],
      source: 'offline-rule'
    }
  }

  const rawSegments = original.split(/[,;]+/)
  const segments: string[] = []
  for (let i = 0; i < rawSegments.length; i++) {
    const seg = normalize(rawSegments[i])
    if (seg.length > 0) {
      segments.push(seg)
    }
  }

  const parts: SentencePart[] = []
  let mainClause = ''
  let mainIndex = -1

  if (segments.length > 1) {
    for (let i = 0; i < segments.length; i++) {
      if (!hasLeadingSubordinator(wordsOf(segments[i]))) {
        mainIndex = i
        break
      }
    }
    if (mainIndex < 0) {
      mainIndex = segments.length - 1
    }
    mainClause = segments[mainIndex]
    for (let i = 0; i < segments.length; i++) {
      if (i !== mainIndex) {
        parts.push(classifyPart(segments[i]))
      }
    }
  } else {
    // 单句：优先处理关系从句 / 名词性从句
    const tokens = wordsOf(original)
    let relIndex = -1
    for (let i = 1; i < tokens.length; i++) {
      const w = lower(tokens[i])
      if (w === 'that' || w === 'which' || w === 'who' ||
        w === 'whom' || w === 'whose') {
        relIndex = i
        break
      }
    }

    if (relIndex > 0) {
      const afterVerb = lastVerbIndex(tokens)
      if (afterVerb > relIndex) {
        const subjectPart = tokens.slice(0, relIndex).join(' ')
        const relativePart = tokens.slice(relIndex, afterVerb).join(' ')
        const rest = tokens.slice(afterVerb).join(' ')
        mainClause = subjectPart + ' ' + rest
        parts.push(classifyPart(relativePart))
      } else {
        mainClause = original
      }
    } else if (lower(tokens[0]) === 'what' ||
      lower(tokens[0]) === 'whether') {
      const verbIndex = firstVerbIndex(tokens, 1)
      if (verbIndex > 0) {
        const clause = tokens.slice(0, verbIndex).join(' ')
        mainClause = original
        parts.push(classifyPart(clause))
      } else {
        mainClause = original
      }
    } else {
      mainClause = original
    }
  }

  const skeleton = skeletonOf(mainClause)

  // 宾语后面的介词短语单独拆出来：the report before midnight
  const objectTokens = wordsOf(skeleton[2])
  let prepIndex = -1
  for (let i = 1; i < objectTokens.length; i++) {
    if (PREPOSITIONS.indexOf(lower(objectTokens[i])) >= 0) {
      prepIndex = i
      break
    }
  }
  if (prepIndex > 0) {
    parts.push(classifyPart(objectTokens.slice(prepIndex).join(' ')))
    skeleton[2] = objectTokens.slice(0, prepIndex).join(' ')
  }

  const hints: string[] = []
  hints.push('先抓主干：' + (skeleton[1] === ''
    ? '这句话没有找到明确谓语，先看语序。'
    : skeleton[0] + ' + ' + skeleton[1] +
      (skeleton[2] === '' ? '' : ' + ' + skeleton[2]) + '。'))

  if (parts.length > 0) {
    hints.push('再拆修饰：' + parts.length + ' 个从句/短语；先确认每个从句的引导词和它修饰的对象。')
    hints.push('翻译顺序：先翻主干，再把从句/修饰按中文习惯塞回先行词或主句前后。')
  } else {
    hints.push('这句话没有明显从句；先确认时态和主谓一致，再处理介词短语。')
  }

  return {
    original: original,
    mainClause: normalize(mainClause),
    subject: skeleton[0],
    predicate: skeleton[1],
    object: skeleton[2],
    parts: parts,
    hints: hints,
    source: 'offline-rule'
  }
}
