/**
 * 知跃 AI - Agent 可调用的本地工具
 *
 * 所有事实都来自本地服务（BKT / 错题 / 到期复习 / 周计划 / 题库 / 排题器），
 * 模型只负责决定调用哪些工具和把结果讲给用户听，不能自行编造学习数据。
 */

import { common } from '@kit.AbilityKit'
import { BKTState, getBKTStates } from '../algorithms/BKTService'
import {
  getAllKnowledgePointIds,
  getKnowledgePointIdsByGoal,
  getKnowledgePointName
} from '../models/KnowledgeCatalog'
import {
  PracticePlan,
  WeaknessReport,
  diagnoseWeaknesses,
  isReviewDue,
  rankWrongCandidates
} from '../algorithms/AdaptiveExerciseScheduler'
import { buildWeeklyPlan, WeeklyDayPlan, WeeklyPlan } from '../algorithms/WeeklyPlanner'
import { getExerciseById } from '../models/ExerciseBank'
import { WrongRecord } from '../models/LearningModels'
import { loadLearningGoal, goalDisplayName } from './GoalService'
import { loadWrongBook } from './PracticeService'
import { buildAgentPracticePlan, AgentPracticeRequest } from './PracticeService'
import {
  retrieveCandidates,
  TutorCandidate,
  TutorEvidence,
  TutorReference
} from './TutorService'
import { AgentConstraints } from './AgentPlanner'

export interface AgentToolResult {
  name: string
  ok: boolean
  summary: string
  details: string[]
  references: TutorReference[]
  evidences: TutorEvidence[]
  // 对可执行类工具：实际可练习/可重做/可复习的条数；用于决定动作按钮是否出现
  itemCount?: number
  // 练习生成工具返回的首要重点知识点名称，供回答一致性校验使用
  focusName?: string
}

function percent(value: number): string {
  return (value * 100).toFixed(0) + '%'
}

function capText(text: string, maxLength: number): string {
  if (text.length <= maxLength) {
    return text
  }
  return text.substring(0, maxLength) + '…'
}

function emptyResult(name: string, summary: string): AgentToolResult {
  return {
    name: name,
    ok: true,
    summary: summary,
    details: [],
    references: [],
    evidences: []
  }
}

function sortedReports(reports: WeaknessReport[]): WeaknessReport[] {
  const copy: WeaknessReport[] = []
  for (let i = 0; i < reports.length; i++) {
    copy.push(reports[i])
  }
  copy.sort((a: WeaknessReport, b: WeaknessReport) => b.priority - a.priority)
  return copy
}

interface GoalStates {
  goal: string
  ids: string[]
  states: BKTState[]
}

async function goalAndStates(context: common.UIAbilityContext): Promise<GoalStates> {
  const goal = await loadLearningGoal(context)
  let ids: string[] = getKnowledgePointIdsByGoal(goal)
  if (ids.length < 3) {
    ids = getAllKnowledgePointIds()
  }
  const states: BKTState[] = await getBKTStates(context, ids)
  return { goal: goal, ids: ids, states: states }
}

async function runLearningProfile(context: common.UIAbilityContext): Promise<AgentToolResult> {
  const data = await goalAndStates(context)
  const goal = data.goal
  const states = data.states
  let attempts = 0
  let dueCount = 0
  const now = Date.now()
  for (let i = 0; i < states.length; i++) {
    attempts += states[i].attempts
    if (isReviewDue(states[i], now)) {
      dueCount++
    }
  }
  const reports = sortedReports(diagnoseWeaknesses(states, now))
  const lines: string[] = []
  const details: string[] = []
  for (let i = 0; i < reports.length && i < 3; i++) {
    const report = reports[i]
    lines.push(report.name + ' ' + percent(report.mastery) +
      '（目标 ' + percent(report.target) + '，已练 ' + report.attempts + ' 题）')
  }
  details.push('学习目标：' + goalDisplayName(goal))
  details.push('当前到期复习：' + dueCount + ' 个知识点')
  for (let i = 0; i < lines.length; i++) {
    details.push('薄弱点 ' + (i + 1) + '：' + lines[i])
  }
  if (attempts === 0) {
    return {
      name: 'learning_profile',
      ok: true,
      summary: '还没有作答画像，建议先完成 6 题起点诊断。',
      details: details,
      references: [],
      evidences: []
    }
  }
  let summary = '目标：' + goalDisplayName(goal) + '。'
  if (reports.length > 0) {
    summary += '优先补「' + reports[0].name + '」（掌握度 ' +
      percent(reports[0].mastery) + '）。'
  }
  summary += '目前有 ' + dueCount + ' 个知识点到期。'
  return {
    name: 'learning_profile',
    ok: true,
    summary: summary,
    details: details,
    references: [],
    evidences: []
  }
}

async function runPendingReviews(context: common.UIAbilityContext): Promise<AgentToolResult> {
  const data = await goalAndStates(context)
  const states = data.states
  const now = Date.now()
  const due: BKTState[] = []
  for (let i = 0; i < states.length; i++) {
    if (isReviewDue(states[i], now)) {
      due.push(states[i])
    }
  }
  if (due.length === 0) {
    const empty = emptyResult('pending_reviews', '当前没有到期复习的知识点。')
    empty.itemCount = 0
    return empty
  }
  due.sort((a: BKTState, b: BKTState) => a.masteryProbability - b.masteryProbability)
  const details: string[] = []
  for (let i = 0; i < due.length && i < 6; i++) {
    details.push(getKnowledgePointName(due[i].knowledgePointId) + '：' +
      percent(due[i].masteryProbability) + '，已练 ' + due[i].attempts + ' 题')
  }
  return {
    name: 'pending_reviews',
    ok: true,
    summary: '有 ' + due.length + ' 个知识点到期，最该先复习「' +
      getKnowledgePointName(due[0].knowledgePointId) + '」。',
    details: details,
    references: [],
    evidences: [],
    itemCount: due.length
  }
}

async function runWrongQuestions(context: common.UIAbilityContext): Promise<AgentToolResult> {
  const records: WrongRecord[] = await loadWrongBook(context)
  if (records.length === 0) {
    const empty = emptyResult('wrong_questions', '错题本为空，答错的题会自动收录。')
    empty.itemCount = 0
    return empty
  }
  const ranked = rankWrongCandidates(records, 5)
  const details: string[] = []
  let topStem = ''
  for (let i = 0; i < ranked.length; i++) {
    const exercise = getExerciseById(ranked[i].exerciseId)
    if (exercise === undefined) {
      continue
    }
    if (topStem === '') {
      topStem = exercise.stem
    }
    details.push('错 ' + ranked[i].wrongCount + ' 次 · ' +
      getKnowledgePointName(ranked[i].knowledgePointId) + '：' + capText(exercise.stem, 70))
  }
  let summary = '错题本有 ' + records.length + ' 道错题'
  if (ranked.length > 0) {
    summary += '，错误最多的是「' +
      getKnowledgePointName(ranked[0].knowledgePointId) + '」'
    if (topStem.length > 0) {
      summary += '：' + capText(topStem, 45)
    }
  }
  return {
    name: 'wrong_questions',
    ok: true,
    summary: summary + '。',
    details: details,
    references: [],
    evidences: [],
    itemCount: records.length
  }
}

async function runTodayPlan(context: common.UIAbilityContext): Promise<AgentToolResult> {
  const data = await goalAndStates(context)
  const states = data.states
  const reports = diagnoseWeaknesses(states, Date.now())
  const dayIndex = (new Date().getDay() + 6) % 7
  const weekly: WeeklyPlan = buildWeeklyPlan(reports, dayIndex)
  let today: WeeklyDayPlan | undefined = undefined
  for (let i = 0; i < weekly.days.length; i++) {
    if (weekly.days[i].isToday) {
      today = weekly.days[i]
      break
    }
  }
  if (today === undefined || today.names.length === 0) {
    return emptyResult('today_plan', '今天暂无排期，可先用智能练习做一轮。')
  }
  const summary = '今天计划先补「' + today.names[0] + '」' +
    (today.names.length > 1 ? '和「' + today.names[1] + '」' : '') + '。'
  const details: string[] = []
  for (let i = 0; i < today.names.length; i++) {
    details.push(today.names[i])
  }
  details.push('周计划：' + weekly.summary)
  return {
    name: 'today_plan',
    ok: true,
    summary: summary,
    details: details,
    references: [],
    evidences: []
  }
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
  const evidences: TutorEvidence[] = []
  for (let i = 0; i < candidates.length; i++) {
    const item = candidates[i].evidence
    if (item !== undefined) {
      evidences.push(item)
    }
  }
  return evidences
}

async function runSearchQuestions(
  context: common.UIAbilityContext,
  question: string
): Promise<AgentToolResult> {
  const candidates = retrieveCandidates(question, 3)
  if (candidates.length === 0) {
    return emptyResult('search_questions', '题库中没有检索到直接相关的内容，我会明确说明没有依据。')
  }
  const lines: string[] = []
  for (let i = 0; i < candidates.length && i < 3; i++) {
    lines.push(candidates[i].label)
  }
  return {
    name: 'search_questions',
    ok: true,
    summary: '题库/知识点中找到 ' + candidates.length + ' 条相关依据。',
    details: lines,
    references: referencesOf(candidates),
    evidences: evidencesOf(candidates)
  }
}

async function runProposePractice(
  context: common.UIAbilityContext,
  constraints: AgentConstraints
): Promise<AgentToolResult> {
  const request: AgentPracticeRequest = {
    itemCount: constraints.itemCount,
    domain: constraints.domain
  }
  const plan: PracticePlan = await buildAgentPracticePlan(context, request)
  const details: string[] = []
  for (let i = 0; i < plan.items.length && i < 6; i++) {
    const item = plan.items[i]
    details.push((i + 1) + '. [' + getKnowledgePointName(item.exercise.knowledgePointId) +
      '] 难度 ' + item.exercise.difficulty + '｜' + capText(item.exercise.stem, 70))
  }
  for (let i = 0; i < plan.rationale.length && i < 3; i++) {
    details.push('依据：' + plan.rationale[i])
  }
  let summary = ''
  let focusName = ''
  if (plan.items.length === 0) {
    summary = '当前条件下没有可排的题，请检查题库或换个范围。'
  } else {
    focusName = plan.focusKnowledgePointIds.length > 0
      ? getKnowledgePointName(plan.focusKnowledgePointIds[0])
      : '综合练习'
    summary = '建议 ' + plan.items.length + ' 题，重点「' + focusName + '」'
    if (plan.expectedGain !== undefined) {
      summary += '，预计掌握度收益 +' + (plan.expectedGain * 100).toFixed(1) + 'pt'
    }
    summary += '，约 ' + plan.estimatedMinutes + ' 分钟。'
  }
  return {
    name: 'propose_practice',
    ok: true,
    summary: summary,
    details: details,
    references: [],
    evidences: [],
    itemCount: plan.items.length,
    focusName: focusName
  }
}

/**
 * 执行单个工具。工具内部异常会被隔离成 ok=false 的结果，交给 Agent 说明并降级。
 */
export async function runAgentTool(
  context: common.UIAbilityContext,
  name: string,
  question: string,
  constraints: AgentConstraints
): Promise<AgentToolResult> {
  try {
    if (name === 'learning_profile') {
      return await runLearningProfile(context)
    }
    if (name === 'pending_reviews') {
      return await runPendingReviews(context)
    }
    if (name === 'wrong_questions') {
      return await runWrongQuestions(context)
    }
    if (name === 'today_plan') {
      return await runTodayPlan(context)
    }
    if (name === 'search_questions') {
      return await runSearchQuestions(context, question)
    }
    if (name === 'propose_practice') {
      return await runProposePractice(context, constraints)
    }
  } catch (err) {
    const error = err as Error
    console.warn('Agent 工具执行失败：' + name + ' / ' + error.message)
  }
  return {
    name: name,
    ok: false,
    summary: '这个工具暂时没有成功返回数据。',
    details: [],
    references: [],
    evidences: []
  }
}
