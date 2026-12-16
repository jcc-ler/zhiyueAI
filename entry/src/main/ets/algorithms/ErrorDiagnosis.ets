/**
 * 知跃 AI - 错因诊断（Error Diagnosis）
 *
 * 目标：答错时不止给正确答案，还要给出"错在哪一类"：
 *   时态混淆 / 主谓一致 / 词形变化 / 词义混淆 / 语法规则 / 审题粗心
 *
 * 这是一个**规则诊断器**，不是大模型：
 *   · 输入：题目、所选选项、作答时长；
 *   · 规则：按知识点 + 选项形态判断最可能的错因；
 *   · 输出：错因标签 + 一句"你选了什么、正确是什么、为什么" + 一条改进建议。
 *
 * 规则可解释、可单测；后续可以用真实错题数据学习一个分类器替换它。
 */

import { Exercise } from '../models/ExerciseBank'
import {
  GRAMMAR_VERB_BASE,
  GRAMMAR_THIRD_PERSON,
  GRAMMAR_PRESENT_CONTINUOUS,
  GRAMMAR_PAST_SIMPLE,
  GRAMMAR_PRESENT_PERFECT,
  VOCAB_ACADEMIC_CORE
} from '../models/KnowledgeCatalog'

export type ErrorCause =
  'tense' | 'agreement' | 'form' | 'meaning' | 'rule' | 'unknown'

export interface ErrorDiagnosis {
  cause: ErrorCause
  label: string
  detail: string
  advice: string
  // 作答明显快于预期：提示可能粗心，但不覆盖认知错因
  fast: boolean
}

export function errorCauseLabel(cause: string): string {
  if (cause === 'tense') {
    return '时态混淆'
  }
  if (cause === 'agreement') {
    return '主谓一致'
  }
  if (cause === 'form') {
    return '词形变化'
  }
  if (cause === 'meaning') {
    return '词义混淆'
  }
  if (cause === 'rule') {
    return '语法规则'
  }
  return '待归类'
}

const BE_FORMS: string[] = ['am', 'is', 'are', 'be', 'was', 'were']

function isBe(value: string): boolean {
  return BE_FORMS.indexOf(value.toLowerCase()) >= 0
}

function hasAux(value: string): boolean {
  const lower = value.toLowerCase()
  return lower.indexOf('is ') === 0 || lower.indexOf('are ') === 0 ||
    lower.indexOf('am ') === 0 || lower.indexOf('has ') === 0 ||
    lower.indexOf('have ') === 0
}

function endsWith(value: string, suffix: string): boolean {
  return value.toLowerCase().endsWith(suffix)
}

function fastEnough(durationMs: number, expectedSeconds: number): boolean {
  if (expectedSeconds <= 0 || durationMs <= 0) {
    return false
  }
  return durationMs < expectedSeconds * 1000 * 0.35
}

function makeDiagnosis(
  cause: ErrorCause,
  detail: string,
  advice: string,
  fast: boolean
): ErrorDiagnosis {
  return {
    cause: cause,
    label: errorCauseLabel(cause),
    detail: detail + (fast ? '（作答很快，注意先审题再选）' : ''),
    advice: advice,
    fast: fast
  }
}

/**
 * 诊断一次答错。
 *
 * 只在"答错"时调用；答对返回 unknown，避免误用。
 */
export function classifyError(
  exercise: Exercise,
  selectedIndex: number,
  durationMs: number
): ErrorDiagnosis {
  const fast = fastEnough(durationMs, exercise.estimatedSeconds)
  if (selectedIndex < 0 || selectedIndex >= exercise.options.length ||
    selectedIndex === exercise.answerIndex) {
    return makeDiagnosis('unknown', '这次作答没有可诊断的错因。', '', fast)
  }

  const selected = exercise.options[selectedIndex]
  const correct = exercise.options[exercise.answerIndex]
  const kp = exercise.knowledgePointId
  const pair = '你选了「' + selected + '」，正确是「' + correct + '」。'

  if (kp === VOCAB_ACADEMIC_CORE) {
    return makeDiagnosis(
      'meaning',
      pair + '这两个词在中文释义上接近，需要靠例句和搭配区分。',
      '回到词卡，把正确词的例句读一遍，再用它造一个自己的句子。',
      fast
    )
  }

  if (kp === GRAMMAR_VERB_BASE) {
    if (isBe(selected) && isBe(correct)) {
      return makeDiagnosis(
        'agreement',
        pair + 'be 动词要跟着主语变：I 用 am，第三人称单数用 is，其余用 are。',
        '先找主语，再决定 be 动词；把 am/is/are 三列各写一个例句。',
        fast
      )
    }
    return makeDiagnosis(
      'rule', pair + '这道题考的是动词原形/一般现在时的基本规则。',
      '先判断主语，再决定用原形还是三单形式。', fast
    )
  }

  if (kp === GRAMMAR_THIRD_PERSON) {
    if (isBe(selected) && isBe(correct)) {
      return makeDiagnosis(
        'agreement', pair + '主谓一致没有对上。',
        '先判断主语是不是第三人称单数，再决定动词形式。', fast
      )
    }
    if (endsWith(selected, 'ing')) {
      return makeDiagnosis(
        'form', pair + '你选的是 -ing 形式，但一般现在时不需要进行时结构。',
        '看到 every day 这类频率词，优先考虑一般现在时。', fast
      )
    }
    if (endsWith(selected, 'ed') || (selected.length > 2 && selected.endsWith('t') &&
      correct.endsWith('s'))) {
      return makeDiagnosis(
        'tense', pair + '你选的更像过去式，但题干是 every day 的一般现在时。',
        '先找时间标志词（every day / yesterday / now），再定时态。', fast
      )
    }
    return makeDiagnosis(
      'agreement', pair + '主语是第三人称单数时，一般现在时动词要加 -s / -es。',
      '把主语和动词圈出来，先判断是不是三单，再决定要不要加 -s/-es。', fast
    )
  }

  if (kp === GRAMMAR_PAST_SIMPLE) {
    if (isBe(selected) && isBe(correct)) {
      return makeDiagnosis(
        'agreement', pair + '过去时的 be 动词也要跟主语一致。',
        '先判断主语单复数，再选 was / were。', fast
      )
    }
    if (endsWith(selected, 'ing')) {
      return makeDiagnosis(
        'form', pair + '你选的是 -ing 形式，但 yesterday 需要过去式。',
        '看到 yesterday / last week / ago，先把动词变过去式。', fast
      )
    }
    return makeDiagnosis(
      'tense', pair + '题干是过去时间，应该用过去式而不是原形/三单。',
      '先找过去时间标志词，再检查规则动词 -ed 和不规则动词表。', fast
    )
  }

  if (kp === GRAMMAR_PRESENT_CONTINUOUS) {
    if (endsWith(selected, 'ing') && !hasAux(selected)) {
      return makeDiagnosis(
        'form', pair + '进行时必须是 be + -ing，你漏了 be 动词。',
        '先写 be（am/is/are），再把动词变成 -ing。', fast
      )
    }
    if (hasAux(selected) && hasAux(correct) &&
      selected.split(' ')[0] !== correct.split(' ')[0]) {
      return makeDiagnosis(
        'agreement', pair + 'be 动词和主语没有对上。',
        '先判断主语，再选 am/is/are，最后加 -ing。', fast
      )
    }
    return makeDiagnosis(
      'tense', pair + 'now / at the moment 提示正在进行，需要用现在进行时。',
      '看到 now / Look! / Listen!，先想 be + -ing。', fast
    )
  }

  if (kp === GRAMMAR_PRESENT_PERFECT) {
    if (!hasAux(selected)) {
      return makeDiagnosis(
        'tense', pair + '现在完成时必须是 have/has + 过去分词。',
        '先判断主语用 have 还是 has，再选过去分词。', fast
      )
    }
    if (hasAux(selected) && hasAux(correct) &&
      selected.split(' ')[0] !== correct.split(' ')[0]) {
      return makeDiagnosis(
        'agreement', pair + 'have / has 要跟主语一致。',
        '第三人称单数用 has，其余用 have。', fast
      )
    }
    return makeDiagnosis(
      'form', pair + '你选的助动词对了，但后面的分词形式不对。',
      '复习不规则动词的过去分词（go-gone, see-seen, write-written）。', fast
    )
  }

  return makeDiagnosis(
    'rule', pair + '这次错误更接近语法规则本身，而不是时态标志词。',
    '把题干的主语、时间词、动词三处圈出来，逐个对照规则。', fast
  )
}
