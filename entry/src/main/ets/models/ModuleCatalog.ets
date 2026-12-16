/**
 * 知跃 AI - 练习模块目录
 *
 * 把 12 个知识点 + 6 本词书组织成 11 个"可自由选择"的练习模块：
 *   · 语法模块：一个模块覆盖若干知识点（时态 / 从句 / 句子与非谓语 / 虚拟语气）
 *   · 词汇模块：一个模块对应一本词书（学术 / 校园 / 商务 / 环境 / 短语 / 四级）
 *   · 我的题库：用户粘贴 JSON 导入的题，校验通过后加入
 *
 * 模块只描述"练什么"，不复制题目；题目仍由 ExerciseBank 统一提供，
 * 自由练习按模块过滤，智能处方仍按知识点诊断，两者共用同一份题库。
 */

import {
  GRAMMAR_VERB_BASE,
  GRAMMAR_THIRD_PERSON,
  GRAMMAR_PRESENT_CONTINUOUS,
  GRAMMAR_PAST_SIMPLE,
  GRAMMAR_PRESENT_PERFECT,
  GRAMMAR_SENTENCE_STRUCTURE,
  GRAMMAR_NON_FINITE,
  GRAMMAR_RELATIVE_CLAUSE,
  GRAMMAR_NOUN_CLAUSE,
  GRAMMAR_ADVERBIAL_CLAUSE,
  GRAMMAR_SUBJUNCTIVE,
  KnowledgeDomain
} from './KnowledgeCatalog'
import {
  Exercise,
  getExternalExercises,
  getExercisesForKnowledgePoint,
  getVocabularyExercisesByTopic
} from './ExerciseBank'

export interface LearningModule {
  id: string
  name: string
  shortName: string
  description: string
  domain: KnowledgeDomain
  // 语法模块覆盖的知识点
  knowledgePointIds: string[]
  // 词汇模块对应的词书 id；语法模块为空
  topicIds: string[]
  // 单字图标，卡片左侧展示
  icon: string
  color: string
  // 适合人群 / 场景标签
  tag: string
  // 是否为用户导入的"我的题库"
  external?: boolean
}

export const MODULE_TENSE: string = 'module-tense'
export const MODULE_CLAUSE: string = 'module-clause'
export const MODULE_SENTENCE: string = 'module-sentence'
export const MODULE_SUBJUNCTIVE: string = 'module-subjunctive'
export const MODULE_VOCAB_ACADEMIC: string = 'module-vocab-academic'
export const MODULE_VOCAB_CAMPUS: string = 'module-vocab-campus'
export const MODULE_VOCAB_BUSINESS: string = 'module-vocab-business'
export const MODULE_VOCAB_ENVIRONMENT: string = 'module-vocab-environment'
export const MODULE_VOCAB_PHRASAL: string = 'module-vocab-phrasal'
export const MODULE_VOCAB_CET: string = 'module-vocab-cet'
export const MODULE_MY_BANK: string = 'module-my-bank'

export const LEARNING_MODULES: LearningModule[] = [
  {
    id: MODULE_TENSE,
    name: '时态基础',
    shortName: '时态',
    description: 'be 动词、三单、进行时、过去时、完成时，一条线补齐时态地基。',
    domain: 'grammar',
    knowledgePointIds: [
      GRAMMAR_VERB_BASE,
      GRAMMAR_THIRD_PERSON,
      GRAMMAR_PRESENT_CONTINUOUS,
      GRAMMAR_PAST_SIMPLE,
      GRAMMAR_PRESENT_PERFECT
    ],
    topicIds: [],
    icon: 'T',
    color: '#3157B7',
    tag: '语法地基'
  },
  {
    id: MODULE_CLAUSE,
    name: '从句突破',
    shortName: '从句',
    description: '定语从句、名词性从句、状语从句：连接词怎么选、语序怎么排。',
    domain: 'grammar',
    knowledgePointIds: [
      GRAMMAR_RELATIVE_CLAUSE,
      GRAMMAR_NOUN_CLAUSE,
      GRAMMAR_ADVERBIAL_CLAUSE
    ],
    topicIds: [],
    icon: 'C',
    color: '#BE185D',
    tag: '长难句'
  },
  {
    id: MODULE_SENTENCE,
    name: '句子与非谓语',
    shortName: '非谓语',
    description: '主谓一致、句子成分、to do / doing / done 的句法角色。',
    domain: 'grammar',
    knowledgePointIds: [
      GRAMMAR_SENTENCE_STRUCTURE,
      GRAMMAR_NON_FINITE
    ],
    topicIds: [],
    icon: 'S',
    color: '#0F766E',
    tag: '写作翻译'
  },
  {
    id: MODULE_SUBJUNCTIVE,
    name: '虚拟语气',
    shortName: '虚拟',
    description: 'if 虚拟、suggest / necessary 后的 (should) do、wish / but for。',
    domain: 'grammar',
    knowledgePointIds: [GRAMMAR_SUBJUNCTIVE],
    topicIds: [],
    icon: 'V',
    color: '#7C2D12',
    tag: '高频考点'
  },
  {
    id: MODULE_VOCAB_ACADEMIC,
    name: '学术高频词',
    shortName: '学术',
    description: '阅读与写作高频学术词，30 词起，先看懂题干再谈技巧。',
    domain: 'vocabulary',
    knowledgePointIds: [],
    topicIds: ['academic'],
    icon: 'A',
    color: '#0EA5E9',
    tag: '阅读地基'
  },
  {
    id: MODULE_VOCAB_CAMPUS,
    name: '校园生活词',
    shortName: '校园',
    description: '选课、作业、讲座、实习：听力与校园场景高频词。',
    domain: 'vocabulary',
    knowledgePointIds: [],
    topicIds: ['campus'],
    icon: 'U',
    color: '#10B981',
    tag: '听力场景'
  },
  {
    id: MODULE_VOCAB_BUSINESS,
    name: '商务职场词',
    shortName: '商务',
    description: '合同、预算、谈判、营销：商务阅读与职场表达。',
    domain: 'vocabulary',
    knowledgePointIds: [],
    topicIds: ['business'],
    icon: 'B',
    color: '#F59E0B',
    tag: '商务阅读'
  },
  {
    id: MODULE_VOCAB_ENVIRONMENT,
    name: '环境科技词',
    shortName: '环境',
    description: '气候、能源、生物多样性、数字科技：四级阅读高频主题。',
    domain: 'vocabulary',
    knowledgePointIds: [],
    topicIds: ['environment'],
    icon: 'E',
    color: '#22C55E',
    tag: '科技环境'
  },
  {
    id: MODULE_VOCAB_PHRASAL,
    name: '短语动词',
    shortName: '短语',
    description: 'account for / carry out / put up with：按搭配整块记忆。',
    domain: 'vocabulary',
    knowledgePointIds: [],
    topicIds: ['phrasal'],
    icon: 'P',
    color: '#8B5CF6',
    tag: '听力高频'
  },
  {
    id: MODULE_VOCAB_CET,
    name: '四级核心词',
    shortName: '四级',
    description: '四级真题高频核心词，覆盖阅读、翻译与写作。',
    domain: 'vocabulary',
    knowledgePointIds: [],
    topicIds: ['cet'],
    icon: '4',
    color: '#EF4444',
    tag: '四级核心'
  },
  {
    id: MODULE_MY_BANK,
    name: '我的题库',
    shortName: '我的',
    description: '把老师给的题或自己整理的题粘进来，校验后加入题库，随到随练。',
    domain: 'grammar',
    knowledgePointIds: [],
    topicIds: ['imported'],
    icon: '+',
    color: '#64748B',
    tag: '自定义',
    external: true
  }
]

export function getModuleById(moduleId: string): LearningModule | undefined {
  for (let i = 0; i < LEARNING_MODULES.length; i++) {
    if (LEARNING_MODULES[i].id === moduleId) {
      return LEARNING_MODULES[i]
    }
  }
  return undefined
}

export function getModulesByDomain(domain: KnowledgeDomain): LearningModule[] {
  const result: LearningModule[] = []
  for (let i = 0; i < LEARNING_MODULES.length; i++) {
    if (LEARNING_MODULES[i].domain === domain) {
      result.push(LEARNING_MODULES[i])
    }
  }
  return result
}

/** 模块内的全部题目：语法按知识点取，词汇按词书取 */
export function getModuleExercises(module: LearningModule): Exercise[] {
  const result: Exercise[] = []
  if (module.external === true) {
    const external: Exercise[] = getExternalExercises()
    for (let i = 0; i < external.length; i++) {
      result.push(external[i])
    }
    return result
  }
  if (module.domain === 'vocabulary') {
    for (let i = 0; i < module.topicIds.length; i++) {
      const list: Exercise[] = getVocabularyExercisesByTopic(module.topicIds[i])
      for (let j = 0; j < list.length; j++) {
        result.push(list[j])
      }
    }
    return result
  }
  for (let i = 0; i < module.knowledgePointIds.length; i++) {
    const list: Exercise[] = getExercisesForKnowledgePoint(module.knowledgePointIds[i])
    for (let j = 0; j < list.length; j++) {
      result.push(list[j])
    }
  }
  return result
}

/** 模块题量，模块选择页与首页摘要使用 */
export function getModuleExerciseCount(moduleId: string): number {
  const module = getModuleById(moduleId)
  if (module === undefined) {
    return 0
  }
  return getModuleExercises(module).length
}
