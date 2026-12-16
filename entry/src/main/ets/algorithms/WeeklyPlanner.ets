/**
 * 知跃 AI - 每周计划生成
 *
 * 输入：按优先级排好的弱项报告、今天是周几
 * 输出：7 天计划，每天 2 个知识点槽位
 *
 * 规则：
 *   · 只从 gap > 0.02 的弱项里选；全部达标时进入"保持"模式
 *   · 按优先级轮转分配，避免连续两天只练同一个点
 *   · 纯函数、确定性，方便单测与离线演示
 */

import { WeaknessReport } from './AdaptiveExerciseScheduler'
import { getKnowledgePointName } from '../models/KnowledgeCatalog'

export interface WeeklyDayPlan {
  dayIndex: number
  label: string
  knowledgePointIds: string[]
  names: string[]
  reason: string
  isToday: boolean
}

export interface WeeklyPlan {
  days: WeeklyDayPlan[]
  totalSlots: number
  summary: string
}

interface WeeklyFocus {
  id: string
  name: string
}

const DAY_LABELS: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日']

export function buildWeeklyPlan(
  reports: WeaknessReport[],
  todayIndex: number
): WeeklyPlan {
  const weak: WeaknessReport[] = []
  for (let i = 0; i < reports.length; i++) {
    if (reports[i].gap > 0.02) {
      weak.push(reports[i])
    }
  }

  const source: WeaknessReport[] = weak.length > 0 ? weak : reports
  const maintenance = weak.length === 0

  // 前置未达标时，计划排"可直接练的前置"，而不是排一个被卡住的高阶点。
  const focuses: WeeklyFocus[] = []
  const focusIndex: Record<string, boolean> = {}
  for (let i = 0; i < source.length; i++) {
    const report = source[i]
    const id = report.blockingPrerequisiteId !== ''
      ? report.blockingPrerequisiteId
      : report.knowledgePointId
    if (focusIndex[id] !== true) {
      focusIndex[id] = true
      focuses.push({
        id: id,
        name: report.blockingPrerequisiteId !== ''
          ? getKnowledgePointName(id)
          : report.name
      })
    }
  }

  const days: WeeklyDayPlan[] = []

  for (let d = 0; d < 7; d++) {
    const ids: string[] = []
    const names: string[] = []
    if (focuses.length > 0) {
      const first = focuses[(d * 2) % focuses.length]
      ids.push(first.id)
      names.push(first.name)
      if (focuses.length > 1) {
        const second = focuses[(d * 2 + 1) % focuses.length]
        if (second.id !== first.id) {
          ids.push(second.id)
          names.push(second.name)
        }
      }
    }

    let reason = '本周重点'
    if (names.length > 0) {
      reason = (maintenance ? '保持「' : '先补「') + names[0] + '」'
    }

    days.push({
      dayIndex: d,
      label: DAY_LABELS[d],
      knowledgePointIds: ids,
      names: names,
      reason: reason,
      isToday: d === todayIndex
    })
  }

  const covered: Record<string, boolean> = {}
  for (let d = 0; d < days.length; d++) {
    for (let i = 0; i < days[d].knowledgePointIds.length; i++) {
      covered[days[d].knowledgePointIds[i]] = true
    }
  }
  const coveredCount = Object.keys(covered).length
  const summary = maintenance
    ? '全部达标：本周做 14 个保持槽位，防止遗忘'
    : '7 天 · 14 个槽位 · 覆盖 ' + coveredCount + ' 个可执行薄弱点'

  return {
    days: days,
    totalSlots: 14,
    summary: summary
  }
}
