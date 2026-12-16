/**
 * 知跃 AI - 学习目标服务（P1-02）
 *
 * 学习目标决定"先练什么"：基础巩固、四六级、考研、日常。
 * 目标保存在本地 Preferences，练习/报告/图谱都可以读它做筛选。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import {
  DEFAULT_GOAL,
  GOAL_ALL,
  LEARNING_GOALS,
  getGoalLabel
} from '../models/KnowledgeCatalog'

const STORE_NAME: string = 'learning_prefs'
const GOAL_KEY: string = 'learning_goal'

function isValidGoal(goal: string): boolean {
  for (let i = 0; i < LEARNING_GOALS.length; i++) {
    if (LEARNING_GOALS[i].id === goal) {
      return true
    }
  }
  return false
}

/** 读取学习目标；没设置过或数据异常时回退到默认目标 */
export async function loadLearningGoal(context: common.Context): Promise<string> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(GOAL_KEY, DEFAULT_GOAL)
    const goal = raw as string
    return isValidGoal(goal) ? goal : DEFAULT_GOAL
  } catch (err) {
    return DEFAULT_GOAL
  }
}

/** 保存学习目标 */
export async function saveLearningGoal(
  context: common.Context,
  goal: string
): Promise<void> {
  if (!isValidGoal(goal)) {
    return
  }
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(GOAL_KEY, goal)
  await store.flush()
}

/** 是否设置过目标（首次使用时用来决定要不要引导） */
export async function hasLearningGoal(context: common.Context): Promise<boolean> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(GOAL_KEY, '')
    const goal = raw as string
    return goal.length > 0 && isValidGoal(goal)
  } catch (err) {
    return false
  }
}

export function goalDisplayName(goal: string): string {
  return goal === GOAL_ALL ? '不限' : getGoalLabel(goal)
}
