/**
 * 知跃 AI - 冷启动诊断测评（Placement Test）选题器
 *
 * 新用户没有任何作答记录，BKT 只能拿"先验初始值"当画像。此时如果直接排题，
 * 首页说的"你最薄弱的是 X"其实是先验，不是诊断——这是"假装个性化"。
 *
 * 诊断测评要回答的问题是：用最少的题，把 6 个知识点的后验分布收窄。
 * 信息论上的直觉：伯努利变量的方差 p(1-p) 在 p=0.5 时最大，
 * 也就是说"学生最可能对、也最可能错"的那个知识点，答一道题带来的信息量最大。
 *
 * 因此选题分数 = 不确定性 × 覆盖惩罚：
 *   uncertainty = p(1-p)
 *   已被测过的知识点乘以 0.45（第二次再测收益递减）
 *   测过两次以上乘以 0.15
 *
 * 这个策略不是最优的主动学习（真正的信息增益要对 BKT 后验做积分），
 * 但它可解释、可复现、可测试，而且明显优于"随机抽 6 题"。
 */

import { BKTState } from './BKTService'
import {
  KnowledgePoint,
  KNOWLEDGE_POINTS
} from '../models/KnowledgeCatalog'
import { Exercise, getExercisesForKnowledgePoint } from '../models/ExerciseBank'
import { masteryToDifficulty } from './AdaptiveExerciseScheduler'

// 诊断测评的题量
export const PLACEMENT_ITEM_COUNT: number = 6
// 至少覆盖多少个不同知识点，避免 6 题全测同一个点
export const PLACEMENT_MIN_DISTINCT_POINTS: number = 4

interface PlacementCandidate {
  point: KnowledgePoint
  score: number
}

// 取知识点掌握度，缺失时用该知识点的初始值兜底
function masteryOf(states: BKTState[], knowledgePointId: string): number {
  for (let i = 0; i < states.length; i++) {
    if (states[i].knowledgePointId === knowledgePointId) {
      return states[i].masteryProbability
    }
  }
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    if (KNOWLEDGE_POINTS[i].id === knowledgePointId) {
      return KNOWLEDGE_POINTS[i].parameters.initialMastery
    }
  }
  return 0.2
}

// 伯努利方差：掌握度越接近 0.5，一次作答能提供的信息越多
export function placementUncertainty(mastery: number): number {
  return mastery * (1 - mastery)
}

// 某个知识点已经被测过几次
export function askedCountOf(knowledgePointId: string, askedKnowledgePointIds: string[]): number {
  let count = 0
  for (let i = 0; i < askedKnowledgePointIds.length; i++) {
    if (askedKnowledgePointIds[i] === knowledgePointId) {
      count++
    }
  }
  return count
}

// 确定性哈希：同一份输入必得同一道题，方便测试与演示复现
function hashUnit(key: string): number {
  let hash: number = 7
  for (let i = 0; i < key.length; i++) {
    hash = (hash * 31 + key.charCodeAt(i)) % 1000003
  }
  return hash / 1000003
}

// 同一知识点内选题：难度贴近"最近发展区"，并避开已经问过的题
function pickExerciseForPoint(
  point: KnowledgePoint,
  mastery: number,
  askedExerciseIds: string[],
  seed: number,
  difficultyFloor: number = 0
): Exercise | undefined {
  const all: Exercise[] = getExercisesForKnowledgePoint(point.id)
  // 目标等级是下限：选「考研」时不该一上来只给难度 1 的题
  const targetDifficulty = Math.max(masteryToDifficulty(mastery), difficultyFloor)

  let best: Exercise | undefined = undefined
  let bestScore = -1

  for (let i = 0; i < all.length; i++) {
    const exercise = all[i]
    if (askedExerciseIds.indexOf(exercise.id) >= 0) {
      continue
    }
    let score = 60 - Math.abs(exercise.difficulty - targetDifficulty) * 25
    score += hashUnit(exercise.id + '#' + seed) * 6
    if (score > bestScore) {
      bestScore = score
      best = exercise
    }
  }

  return best
}

/**
 * 选择下一道诊断题。
 *
 * @param states 当前 BKT 状态（每答一题后重新传入）
 * @param askedExerciseIds 已经问过的题目 id
 * @param askedKnowledgePointIds 已经问过的知识点（按出现顺序，可重复）
 * @param seed 随机种子；同一个种子 + 同一份输入 → 同一道题
 * @param allowedKnowledgePointIds 学习目标覆盖的知识点；为空表示不限
 * @param difficultyFloor 学习目标对应的难度下限（0 表示不设下限）
 */
export function selectPlacementExercise(
  states: BKTState[],
  askedExerciseIds: string[],
  askedKnowledgePointIds: string[],
  seed: number = 20261206,
  allowedKnowledgePointIds: string[] = [],
  difficultyFloor: number = 0
): Exercise | undefined {
  const candidates: PlacementCandidate[] = []

  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    const point = KNOWLEDGE_POINTS[i]
    // 学习目标决定候选范围：选了「考研」就不该拿「三单」这类基础点来定位
    if (allowedKnowledgePointIds.length > 0 && allowedKnowledgePointIds.indexOf(point.id) < 0) {
      continue
    }
    const mastery = masteryOf(states, point.id)
    const uncertainty = placementUncertainty(mastery)

    const asked = askedCountOf(point.id, askedKnowledgePointIds)
    let coveragePenalty = 1
    if (asked === 1) {
      coveragePenalty = 0.45
    } else if (asked >= 2) {
      coveragePenalty = 0.15
    }

    candidates.push({
      point: point,
      score: uncertainty * coveragePenalty
    })
  }

  // 分数降序；同分时按知识点 id 保证确定性
  candidates.sort((a: PlacementCandidate, b: PlacementCandidate): number => {
    if (Math.abs(a.score - b.score) > 1e-9) {
      return b.score - a.score
    }
    return a.point.id < b.point.id ? -1 : 1
  })

  // 依次尝试：某个知识点的题问完了就换下一个
  for (let i = 0; i < candidates.length; i++) {
    const point = candidates[i].point
    const exercise = pickExerciseForPoint(
      point,
      masteryOf(states, point.id),
      askedExerciseIds,
      seed + i,
      difficultyFloor
    )
    if (exercise !== undefined) {
      return exercise
    }
  }

  return undefined
}

// 给界面用的可读理由
export function placementReason(
  knowledgePointId: string,
  states: BKTState[]
): string {
  const mastery = masteryOf(states, knowledgePointId)
  let shortName = knowledgePointId
  for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
    if (KNOWLEDGE_POINTS[i].id === knowledgePointId) {
      shortName = KNOWLEDGE_POINTS[i].shortName
    }
  }
  return '「' + shortName + '」目前最不确定（掌握度 ' +
    (mastery * 100).toFixed(0) + '%），先测它最能定位你的水平'
}

// 已覆盖的不同知识点数量，用于测评进度展示
export function distinctPointCount(askedKnowledgePointIds: string[]): number {
  const seen: string[] = []
  for (let i = 0; i < askedKnowledgePointIds.length; i++) {
    if (seen.indexOf(askedKnowledgePointIds[i]) < 0) {
      seen.push(askedKnowledgePointIds[i])
    }
  }
  return seen.length
}
