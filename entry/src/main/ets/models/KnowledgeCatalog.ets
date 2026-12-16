/**
 * 知跃 AI - 知识点目录（Knowledge Catalog）
 *
 * 这是整个系统的"知识地图"：算法据此判断前置关系、目标掌握度与难度，
 * 页面据此展示名称与配色。题库、调度器、报告都从这里取知识点元数据，
 * 避免出现"同一个知识点在三个页面写三遍"的重复定义。
 */

import { BKTParameters } from './LearningModels'

// 知识领域
export type KnowledgeDomain = 'grammar' | 'vocabulary'

// 知识点定义
export interface KnowledgePoint {
  id: string
  name: string
  shortName: string
  // P1-02：学习阶段（基础 / 进阶 / 高阶），用于目标分层与推荐筛选
  stage: string
  // 适用学习目标：basic（基础巩固）/ cet4（四六级）/ kaoyan（考研）/ daily（日常）
  goalTags: string[]
  domain: KnowledgeDomain
  description: string
  // 前置知识点：必须先达到基础掌握度，再练本知识点效率才高
  prerequisiteIds: string[]
  // 目标掌握度：达到即视为"已掌握"
  targetMastery: number
  // 认知难度 1~3，用于练习难度匹配
  difficulty: number
  // 该知识点单独标定的 BKT 参数
  parameters: BKTParameters
  color: string
}

export const GRAMMAR_VERB_BASE: string = 'grammar-verb-base'
export const GRAMMAR_THIRD_PERSON: string = 'grammar-third-person-singular'
export const GRAMMAR_PRESENT_CONTINUOUS: string = 'grammar-present-continuous'
export const GRAMMAR_PAST_SIMPLE: string = 'grammar-past-simple'
export const GRAMMAR_PRESENT_PERFECT: string = 'grammar-present-perfect'
export const GRAMMAR_SENTENCE_STRUCTURE: string = 'grammar-sentence-structure'
export const GRAMMAR_NON_FINITE: string = 'grammar-non-finite'
export const GRAMMAR_RELATIVE_CLAUSE: string = 'grammar-relative-clause'
export const GRAMMAR_NOUN_CLAUSE: string = 'grammar-noun-clause'
export const GRAMMAR_ADVERBIAL_CLAUSE: string = 'grammar-adverbial-clause'
export const GRAMMAR_SUBJUNCTIVE: string = 'grammar-subjunctive'
export const VOCAB_ACADEMIC_CORE: string = 'vocab-academic-core'

// 知识点清单：顺序即展示顺序
export const KNOWLEDGE_POINTS: KnowledgePoint[] = [
  {
    id: GRAMMAR_VERB_BASE,
    name: '动词原形与 be 动词',
    shortName: '动词基础',
    stage: '基础',
    goalTags: ['basic', 'daily'],
    domain: 'grammar',
    description: '掌握动词原形、be 动词（am/is/are）以及主谓一致的最基础规则，是其他时态的前置知识。',
    prerequisiteIds: [],
    targetMastery: 0.85,
    difficulty: 1,
    parameters: {
      initialMastery: 0.3,
      learnProbability: 0.12,
      guessProbability: 0.25,
      slipProbability: 0.08
    },
    color: '#0D9488'
  },
  {
    id: GRAMMAR_THIRD_PERSON,
    name: '第三人称单数',
    shortName: '三单',
    stage: '基础',
    goalTags: ['basic', 'daily'],
    domain: 'grammar',
    description: '一般现在时中，主语为第三人称单数时动词加 -s / -es 的变化规则。',
    prerequisiteIds: [GRAMMAR_VERB_BASE],
    targetMastery: 0.85,
    difficulty: 1,
    parameters: {
      initialMastery: 0.2,
      learnProbability: 0.1,
      guessProbability: 0.2,
      slipProbability: 0.1
    },
    color: '#3157B7'
  },
  {
    id: GRAMMAR_PRESENT_CONTINUOUS,
    name: '现在进行时',
    shortName: '进行时',
    stage: '基础',
    goalTags: ['basic', 'daily'],
    domain: 'grammar',
    description: '表示此刻正在发生的动作，结构为 am / is / are + 动词 -ing 形式。',
    prerequisiteIds: [GRAMMAR_VERB_BASE],
    targetMastery: 0.85,
    difficulty: 2,
    parameters: {
      initialMastery: 0.2,
      learnProbability: 0.1,
      guessProbability: 0.2,
      slipProbability: 0.12
    },
    color: '#2563EB'
  },
  {
    id: GRAMMAR_PAST_SIMPLE,
    name: '一般过去时',
    shortName: '过去时',
    stage: '基础',
    goalTags: ['basic', 'cet4', 'daily'],
    domain: 'grammar',
    description: '表示过去发生的动作或状态，规则动词加 -ed，不规则动词需要单独记忆。',
    prerequisiteIds: [GRAMMAR_VERB_BASE],
    targetMastery: 0.85,
    difficulty: 2,
    parameters: {
      initialMastery: 0.15,
      learnProbability: 0.1,
      guessProbability: 0.2,
      slipProbability: 0.15
    },
    color: '#D97706'
  },
  {
    id: GRAMMAR_PRESENT_PERFECT,
    name: '现在完成时',
    shortName: '完成时',
    stage: '进阶',
    goalTags: ['cet4', 'kaoyan'],
    domain: 'grammar',
    description: '结构为 have / has + 过去分词，表示过去发生并与现在有联系的动作，是过去时的进阶。',
    prerequisiteIds: [GRAMMAR_PAST_SIMPLE],
    targetMastery: 0.85,
    difficulty: 3,
    parameters: {
      initialMastery: 0.1,
      learnProbability: 0.08,
      guessProbability: 0.18,
      slipProbability: 0.18
    },
    color: '#7C3AED'
  },
  {
    id: GRAMMAR_SENTENCE_STRUCTURE,
    name: '句子成分与主谓一致',
    shortName: '句子结构',
    stage: '基础',
    goalTags: ['basic', 'cet4', 'kaoyan'],
    domain: 'grammar',
    description: '识别主谓宾、定语与状语，处理 The number of / neither...nor / each of 等主谓一致。四六级长难句的地基。',
    prerequisiteIds: [GRAMMAR_VERB_BASE],
    targetMastery: 0.85,
    difficulty: 2,
    parameters: {
      initialMastery: 0.15,
      learnProbability: 0.09,
      guessProbability: 0.2,
      slipProbability: 0.12
    },
    color: '#0F766E'
  },
  {
    id: GRAMMAR_NON_FINITE,
    name: '非谓语动词',
    shortName: '非谓语',
    stage: '进阶',
    goalTags: ['cet4', 'kaoyan'],
    domain: 'grammar',
    description: 'to do / doing / done 的句法角色：目的、伴随、被动、完成。四六级阅读与翻译高频。',
    prerequisiteIds: [GRAMMAR_SENTENCE_STRUCTURE, GRAMMAR_PRESENT_PERFECT],
    targetMastery: 0.85,
    difficulty: 3,
    parameters: {
      initialMastery: 0.1,
      learnProbability: 0.07,
      guessProbability: 0.22,
      slipProbability: 0.16
    },
    color: '#6D28D9'
  },
  {
    id: GRAMMAR_RELATIVE_CLAUSE,
    name: '定语从句',
    shortName: '定语从句',
    stage: '进阶',
    goalTags: ['cet4', 'kaoyan'],
    domain: 'grammar',
    description: 'who / which / that / whose / when / where 的选择，以及限制性与非限制性定语从句。',
    prerequisiteIds: [GRAMMAR_SENTENCE_STRUCTURE],
    targetMastery: 0.85,
    difficulty: 3,
    parameters: {
      initialMastery: 0.12,
      learnProbability: 0.08,
      guessProbability: 0.2,
      slipProbability: 0.14
    },
    color: '#BE185D'
  },
  {
    id: GRAMMAR_NOUN_CLAUSE,
    name: '名词性从句',
    shortName: '名词从句',
    stage: '进阶',
    goalTags: ['cet4', 'kaoyan'],
    domain: 'grammar',
    description: '主语/宾语/表语/同位语从句：that / what / whether / if 的选择与语序。',
    prerequisiteIds: [GRAMMAR_SENTENCE_STRUCTURE],
    targetMastery: 0.85,
    difficulty: 3,
    parameters: {
      initialMastery: 0.1,
      learnProbability: 0.07,
      guessProbability: 0.22,
      slipProbability: 0.16
    },
    color: '#C2410C'
  },
  {
    id: GRAMMAR_ADVERBIAL_CLAUSE,
    name: '状语从句',
    shortName: '状语从句',
    stage: '进阶',
    goalTags: ['cet4', 'kaoyan', 'daily'],
    domain: 'grammar',
    description: '时间/条件/让步/原因/结果/目的状语从句的连词选择，以及 however / no matter how 等结构。',
    prerequisiteIds: [GRAMMAR_SENTENCE_STRUCTURE],
    targetMastery: 0.85,
    difficulty: 2,
    parameters: {
      initialMastery: 0.15,
      learnProbability: 0.09,
      guessProbability: 0.22,
      slipProbability: 0.12
    },
    color: '#0369A1'
  },
  {
    id: GRAMMAR_SUBJUNCTIVE,
    name: '虚拟语气',
    shortName: '虚拟语气',
    stage: '高阶',
    goalTags: ['kaoyan'],
    domain: 'grammar',
    description: 'if 虚拟、suggest / necessary 后的 (should) do、wish / as if / but for 等结构。四六级翻译与写作高频。',
    prerequisiteIds: [GRAMMAR_PAST_SIMPLE, GRAMMAR_SENTENCE_STRUCTURE],
    targetMastery: 0.85,
    difficulty: 3,
    parameters: {
      initialMastery: 0.08,
      learnProbability: 0.06,
      guessProbability: 0.2,
      slipProbability: 0.18
    },
    color: '#7C2D12'
  },
  {
    id: VOCAB_ACADEMIC_CORE,
    name: '高频学术词汇',
    shortName: '学术词汇',
    stage: '进阶',
    goalTags: ['cet4', 'kaoyan'],
    domain: 'vocabulary',
    description: '阅读与写作中出现频率最高的学术词汇，采用"看词辨义 / 看义辨词"双向练习。',
    prerequisiteIds: [],
    targetMastery: 0.85,
    difficulty: 2,
    parameters: {
      initialMastery: 0.2,
      learnProbability: 0.06,
      guessProbability: 0.35,
      slipProbability: 0.1
    },
    color: '#0EA5E9'
  }
]

// 按 id 查询知识点
export function getKnowledgePointById(id: string): KnowledgePoint | undefined {
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    if (KNOWLEDGE_POINTS[i].id === id) {
      return KNOWLEDGE_POINTS[i]
    }
  }
  return undefined
}

// 查询知识点名称，找不到时回退为 id，保证界面不出现空白
export function getKnowledgePointName(id: string): string {
  const point = getKnowledgePointById(id)
  return point === undefined ? id : point.name
}

// 按领域筛选
export function getKnowledgePointsByDomain(domain: KnowledgeDomain): KnowledgePoint[] {
  const result: KnowledgePoint[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    if (KNOWLEDGE_POINTS[i].domain === domain) {
      result.push(KNOWLEDGE_POINTS[i])
    }
  }
  return result
}

// 取所有知识点 id，供批量读取掌握度使用
export function getAllKnowledgePointIds(): string[] {
  const ids: string[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    ids.push(KNOWLEDGE_POINTS[i].id)
  }
  return ids
}

// ---------------------------------------------------------------------------
// P1-02 学习目标分层
//
// 不加目标筛选时，高阶用户会被大量基础题占据题位；
// 加了目标后，调度器先按目标缩候选集，再算收益。
// ---------------------------------------------------------------------------

export interface LearningGoalOption {
  id: string
  label: string
  description: string
}

export const GOAL_ALL: string = 'all'
export const DEFAULT_GOAL: string = 'cet4'

export const LEARNING_GOALS: LearningGoalOption[] = [
  {
    id: GOAL_ALL,
    label: '不限',
    description: '所有知识点都可能出现'
  },
  {
    id: 'basic',
    label: '基础巩固',
    description: '从动词、时态、句子结构补起'
  },
  {
    id: 'cet4',
    label: '四六级',
    description: '高频语法 + 学术词汇'
  },
  {
    id: 'kaoyan',
    label: '考研',
    description: '长难句、非谓语、虚拟语气'
  },
  {
    id: 'daily',
    label: '日常提升',
    description: '够用就好的常用表达'
  }
]

export function getGoalLabel(goal: string): string {
  for (let i = 0; i < LEARNING_GOALS.length; i++) {
    if (LEARNING_GOALS[i].id === goal) {
      return LEARNING_GOALS[i].label
    }
  }
  return '不限'
}

/** 按学习目标筛选知识点；goal 为 all 或未知时返回全部 */
export function getKnowledgePointsByGoal(goal: string): KnowledgePoint[] {
  if (goal === GOAL_ALL || goal.length === 0) {
    return KNOWLEDGE_POINTS.slice()
  }
  const result: KnowledgePoint[] = []
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point = KNOWLEDGE_POINTS[i]
    if (point.goalTags.indexOf(goal) >= 0) {
      result.push(point)
    }
  }
  return result
}

/** 按学习目标筛选知识点 id */
export function getKnowledgePointIdsByGoal(goal: string): string[] {
  const points = getKnowledgePointsByGoal(goal)
  const ids: string[] = []
  for (let i = 0; i < points.length; i++) {
    ids.push(points[i].id)
  }
  return ids
}
