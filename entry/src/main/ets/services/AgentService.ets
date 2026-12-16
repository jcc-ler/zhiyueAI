/**
 * 知跃 AI - 学习规划 Agent
 *
 * 一条完整 Agent 回合：
 *   1. 云端模型（或本地规则）理解意图、选择白名单工具并给出约束；
 *   2. 应用执行真实本地工具（BKT 画像 / 错题 / 到期复习 / 周计划 / 题库 / 排题）；
 *   3. 云端模型基于工具结果总结，或由本地模板汇总；
 *   4. 返回可展示的步骤轨迹、来源和可执行动作。
 *
 * 关键约束：
 *   · 模型不能直接编造学习数据或执行任意操作；
 *   · 工具失败时回合继续，页面不崩溃；
 *   · 无 Key / 断网时走本地路由 + 同一组工具；
 *   · 不把 API Key 写入日志、界面或工具结果。
 */

import { common } from '@kit.AbilityKit'
import { http } from '@kit.NetworkKit'
import { chatCompletionsUrl, isAllowedApiBase } from '../config/ModelConfig'
import { getLlmConfig, isLlmConfigured, loadLlmConfig } from './LlmConfigService'
import {
  AGENT_DEFAULT_ITEM_COUNT,
  AGENT_MAX_TOOL_STEPS,
  AgentChatMessage,
  AgentConstraints,
  AgentPlan,
  actionKindForPlan,
  actionLabelForKind,
  guardAgentPlan,
  isActionAnswerConsistent,
  parseAgentPlanJson,
  planAgentLocally,
  toolLabel
} from './AgentPlanner'
import { AgentToolResult, runAgentTool } from './AgentTools'
import {
  classifyErrorMessage,
  classifyHttpStatus,
  clampInput,
  clampOutput,
  sanitizeLog,
  tryAcquireRequestSlot
} from './LlmGuard'
import { TutorEvidence, TutorReference } from './TutorService'

export interface AgentStep {
  kind: string
  title: string
  detail: string
  ok: boolean
  durationMs: number
}

export interface AgentAction {
  kind: string
  label: string
  itemCount: number
  domain: string
}

export interface AgentReply {
  text: string
  // cloud = 云端规划 + 云端回答；hybrid = 云端规划 + 本地回答；local = 全本地
  source: string
  steps: AgentStep[]
  references: TutorReference[]
  evidences: TutorEvidence[]
  action?: AgentAction
}

interface AgentApiMessage {
  role: string
  content: string
}

interface AgentChatPayload {
  model: string
  temperature: number
  max_tokens: number
  messages: AgentApiMessage[]
}

interface AgentChoice {
  message?: AgentApiMessage
}

interface AgentCompletion {
  choices?: AgentChoice[]
}

interface AgentErrorDetail {
  message?: string
}

interface AgentErrorBody {
  error?: AgentErrorDetail
}

const PLANNER_SYSTEM_PROMPT: string =
  '你是知跃 AI 的学习规划 Agent。你只能从下面的工具白名单中选择工具，不能调用其它工具。\n' +
  '工具：\n' +
  '1. learning_profile：读取学习目标、薄弱知识点、掌握度、练习次数、到期复习数。\n' +
  '2. pending_reviews：读取已经到期的复习知识点与掌握度。\n' +
  '3. wrong_questions：读取错题本数量、错误次数和题目。\n' +
  '4. today_plan：读取本周计划里今天该练的知识点。\n' +
  '5. search_questions：在题库/知识点中检索与问题相关的依据。\n' +
  '6. propose_practice：按题量/范围生成可开始的练习计划（预览，真正跳转需用户点击）。\n\n' +
  '请只输出一个 JSON 对象，不要 Markdown 代码块、不要额外解释：\n' +
  '{"intent":"一个不超过20字的意图","reason":"一句话说明为什么选这些工具","tools":["工具名"],' +
  '"constraints":{"itemCount":6,"domain":""}}\n\n' +
  '规则：\n' +
  '· tools 只能出现在白名单中，最多 6 个；\n' +
  '· 用户只问错题、不要求安排练习时，通常选 learning_profile + wrong_questions；\n' +
  '· 用户要今天练什么/多少分钟/多少题/先补什么时，应选 propose_practice，并尽量包含 learning_profile 与 today_plan；\n' +
  '· 用户问语法/单词/题目含义时，至少选 search_questions；\n' +
  '· 用户只是要安排练习时，不要额外选 search_questions（除非同时在问某个知识点或题目含义）；\n' +
  '· itemCount 必须是 1~10 的整数；当前问题没写题量时参考历史，默认 6；\n' +
  '· domain 只能是 ""、"grammar" 或 "vocabulary"；\n' +
  '· 多轮对话要继承用户前面说过的目标、题量、范围和限制。'

const PLANNER_RESPONSE_SYSTEM_PROMPT: string =
  '你是知跃 AI 学习 Agent 的回答层。只依据下面提供的工具结果回答用户，' +
  '不得编造题库结果、掌握度、错题数量或学习记录；工具失败时如实说明。' +
  '用中文，先给可执行建议，再给一两条关键依据，控制在 180 字以内，不要使用 Markdown 标题。' +
  '如果需要用户做练习/重做/查看复习，请提示点击下方按钮；不要声称你已经替用户执行了页面跳转。'

function capText(text: string, maxLength: number): string {
  if (text.length <= maxLength) {
    return text
  }
  return text.substring(0, maxLength) + '…'
}

function historyForPrompt(history: AgentChatMessage[]): string {
  if (history.length === 0) {
    return '（无历史对话）'
  }
  let result = ''
  for (let i = 0; i < history.length; i++) {
    const item = history[i]
    result += (item.role === 'user' ? '用户：' : '助手：') + capText(item.text, 180) + '\n'
  }
  return result
}

function describeHttpError(raw: string): string {
  try {
    const body = JSON.parse(raw) as AgentErrorBody
    if (body.error !== undefined && body.error.message !== undefined &&
      body.error.message.length > 0) {
      return body.error.message
    }
  } catch (err) {
    // 非 JSON 错误体
  }
  return raw
}

async function requestAgentModel(
  messages: AgentApiMessage[],
  temperature: number,
  maxTokens: number
): Promise<string> {
  const config = getLlmConfig()
  if (!isLlmConfigured() || !isAllowedApiBase(config.apiBase)) {
    throw new Error('model-not-configured')
  }
  const client = http.createHttp()
  try {
    const payload: AgentChatPayload = {
      model: config.model,
      temperature: temperature,
      max_tokens: maxTokens,
      messages: messages
    }
    const response = await client.request(chatCompletionsUrl(config.apiBase), {
      method: http.RequestMethod.POST,
      header: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + config.apiKey
      },
      extraData: JSON.stringify(payload),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 10000,
      readTimeout: 30000
    })
    const raw = String(response.result)
    if (response.responseCode < 200 || response.responseCode >= 300) {
      console.warn(sanitizeLog('Agent 模型调用失败：HTTP ' + response.responseCode, config.apiKey))
      const statusInfo = classifyHttpStatus(response.responseCode)
      throw new Error(statusInfo.message + '：' + describeHttpError(raw))
    }
    const parsed = JSON.parse(raw) as AgentCompletion
    const choices = parsed.choices
    if (choices === undefined || choices.length === 0 || choices[0].message === undefined) {
      throw new Error('模型没有返回内容')
    }
    const content = choices[0].message.content.trim()
    if (content.length === 0) {
      throw new Error('模型返回内容为空')
    }
    return clampOutput(content)
  } finally {
    client.destroy()
  }
}

function buildPlannerUserContent(question: string, history: AgentChatMessage[]): string {
  return '最近对话：\n' + historyForPrompt(history) +
    '\n当前用户问题：\n' + question +
    '\n\n请按系统约定只输出 JSON 规划。'
}

async function tryCloudPlan(
  question: string,
  history: AgentChatMessage[]
): Promise<AgentPlan | undefined> {
  try {
    const content = await requestAgentModel([
      { role: 'system', content: PLANNER_SYSTEM_PROMPT },
      { role: 'user', content: clampInput(buildPlannerUserContent(question, history)) }
    ], 0.1, 420)
    return parseAgentPlanJson(content, question, history)
  } catch (err) {
    const error = err as Error
    const info = classifyErrorMessage(error.message)
    console.warn(sanitizeLog('Agent 规划失败：' + error.message, getLlmConfig().apiKey))
    console.warn('Agent 规划降级原因：' + info.message)
    return undefined
  }
}

function buildToolGrounding(results: AgentToolResult[]): string {
  let text = ''
  for (let i = 0; i < results.length; i++) {
    const result = results[i]
    text += '\n[' + toolLabel(result.name) + (result.ok ? ' · 成功' : ' · 失败') + '] ' +
      result.summary + '\n'
    for (let j = 0; j < result.details.length && j < 4; j++) {
      text += '  - ' + capText(result.details[j], 160) + '\n'
    }
  }
  if (text.length === 0) {
    text = '（本次没有工具返回数据）'
  }
  return text
}

async function tryCloudAnswer(
  question: string,
  history: AgentChatMessage[],
  results: AgentToolResult[],
  action: AgentAction | undefined
): Promise<string | undefined> {
  try {
    const grounding = capText(buildToolGrounding(results), 1800)
    const actionHint = action !== undefined && action.label.length > 0
      ? '\n界面会展示按钮「' + action.label + '」。'
      : ''
    const userContent = '当前用户问题：\n' + question +
      '\n\n最近对话：\n' + historyForPrompt(history) +
      '\n\n工具结果：\n' + grounding + actionHint +
      '\n\n请基于工具结果回答，不要输出 JSON。'
    return await requestAgentModel([
      { role: 'system', content: PLANNER_RESPONSE_SYSTEM_PROMPT },
      { role: 'user', content: clampInput(userContent) }
    ], 0.3, 500)
  } catch (err) {
    const error = err as Error
    console.warn(sanitizeLog('Agent 回答层失败：' + error.message, getLlmConfig().apiKey))
    return undefined
  }
}

function constraintsText(constraints: AgentConstraints): string {
  let text = '题量 ' + constraints.itemCount
  if (constraints.domain === 'grammar') {
    text += ' · 范围 语法'
  } else if (constraints.domain === 'vocabulary') {
    text += ' · 范围 词汇'
  }
  return text
}

function toolsText(tools: string[]): string {
  const labels: string[] = []
  for (let i = 0; i < tools.length; i++) {
    labels.push(toolLabel(tools[i]))
  }
  return labels.join(' → ')
}

function localSummary(
  results: AgentToolResult[],
  action: AgentAction | undefined
): string {
  const parts: string[] = []
  for (let i = 0; i < results.length; i++) {
    const result = results[i]
    if (result.ok && result.summary.length > 0) {
      let line = result.summary
      if (result.name === 'search_questions' && result.details.length > 0) {
        line += ' 例如：' + result.details[0]
      }
      parts.push(line)
    }
  }
  if (parts.length === 0) {
    return '这次没有拿到可用的学习数据，可以稍后重试，或直接进入练习/错题本。'
  }
  let text = parts.join('\n')
  if (action !== undefined) {
    if (action.kind === 'practice') {
      text += '\n可以点击下方「' + action.label + '」直接开始。'
    } else if (action.kind === 'wrong') {
      text += '\n可以点击下方「' + action.label + '」进入错题重做。'
    } else if (action.kind === 'review') {
      text += '\n可以点击下方「' + action.label + '」查看复习队列。'
    }
  }
  return capText(text, 700)
}

function findResult(results: AgentToolResult[], name: string): AgentToolResult | undefined {
  for (let i = 0; i < results.length; i++) {
    if (results[i].name === name) {
      return results[i]
    }
  }
  return undefined
}

function buildAction(
  tools: string[],
  constraints: AgentConstraints,
  results: AgentToolResult[]
): AgentAction | undefined {
  const kind = actionKindForPlan(tools)
  if (kind.length === 0) {
    return undefined
  }
  let count = 0
  if (kind === 'practice') {
    const proposal = findResult(results, 'propose_practice')
    count = proposal === undefined || proposal.itemCount === undefined ? 0 : proposal.itemCount
  } else if (kind === 'wrong') {
    const wrong = findResult(results, 'wrong_questions')
    count = wrong === undefined || wrong.itemCount === undefined ? 0 : wrong.itemCount
  } else if (kind === 'review') {
    const reviews = findResult(results, 'pending_reviews')
    count = reviews === undefined || reviews.itemCount === undefined ? 0 : reviews.itemCount
  }
  if (count <= 0) {
    return undefined
  }
  let label = actionLabelForKind(kind)
  if (kind === 'practice') {
    label += ' · ' + count + ' 题'
  }
  return {
    kind: kind,
    label: label,
    itemCount: constraints.itemCount,
    domain: constraints.domain
  }
}

function mergeReferences(results: AgentToolResult[]): TutorReference[] {
  const refs: TutorReference[] = []
  for (let i = 0; i < results.length; i++) {
    const source = results[i].references
    for (let j = 0; j < source.length; j++) {
      refs.push(source[j])
    }
  }
  return refs
}

function mergeEvidences(results: AgentToolResult[]): TutorEvidence[] {
  const evidences: TutorEvidence[] = []
  for (let i = 0; i < results.length; i++) {
    const source = results[i].evidences
    for (let j = 0; j < source.length; j++) {
      evidences.push(source[j])
    }
  }
  return evidences
}

/**
 * 运行一个 Agent 回合。页面应把最近几轮对话作为 history 传入，以支持多轮决策。
 */
export async function runAgentTurn(
  context: common.UIAbilityContext,
  questionInput: string,
  history: AgentChatMessage[] = []
): Promise<AgentReply> {
  const question = clampInput(questionInput.trim())
  const steps: AgentStep[] = []
  if (question.length === 0) {
    return {
      text: '把你想问的学习问题或今天的时间安排发给我，比如「我只有 20 分钟，先练什么」。',
      source: 'local',
      steps: [],
      references: [],
      evidences: []
    }
  }

  await loadLlmConfig(context)
  let plan: AgentPlan | undefined = undefined
  let planFallbackReason = ''
  let plannerAttempted = false

  if (isLlmConfigured()) {
    if (!tryAcquireRequestSlot()) {
      planFallbackReason = '请求过于频繁'
    } else {
      plannerAttempted = true
      plan = await tryCloudPlan(question, history)
      if (plan === undefined) {
        planFallbackReason = '云端暂不可用'
      }
    }
  }

  const localPlan = planAgentLocally(question, history)
  if (plan !== undefined) {
    plan = guardAgentPlan(plan, question, history)
  } else {
    plan = localPlan
    if (planFallbackReason.length > 0) {
      plan.reason += '（' + planFallbackReason + '，已改用本地规则）'
    }
  }

  steps.push({
    kind: 'intent',
    title: '理解意图',
    detail: plan.intent + (plan.reason.length > 0 ? ' · ' + plan.reason : ''),
    ok: true,
    durationMs: 0
  })
  const plansPractice = plan.tools.indexOf('propose_practice') >= 0
  steps.push({
    kind: 'plan',
    title: '制定计划',
    detail: (plan.source === 'cloud' ? '云端模型选择工具：' : '本地规则选择工具：') +
      toolsText(plan.tools) +
      (plansPractice ? ' · ' + constraintsText(plan.constraints) : '') +
      (plan.guardApplied === true ? '（本地已校正约束/工具）' : ''),
    ok: true,
    durationMs: 0
  })

  const results: AgentToolResult[] = []
  for (let i = 0; i < plan.tools.length && i < AGENT_MAX_TOOL_STEPS; i++) {
    const name = plan.tools[i]
    const started = Date.now()
    const result = await runAgentTool(context, name, question, plan.constraints)
    const elapsed = Date.now() - started
    results.push(result)
    steps.push({
      kind: 'tool',
      title: '调用工具 · ' + toolLabel(name),
      detail: capText(result.summary, 120),
      ok: result.ok,
      durationMs: elapsed
    })
  }

  const action = buildAction(plan.tools, plan.constraints, results)
  let finalText = ''
  let source = 'local'

  if (plan.source === 'cloud' && plannerAttempted) {
    const cloudAnswer = await tryCloudAnswer(question, history, results, action)
    if (cloudAnswer !== undefined) {
      const proposalResult = findResult(results, 'propose_practice')
      const focusName = proposalResult !== undefined && proposalResult.focusName !== undefined
        ? proposalResult.focusName
        : ''
      if (action !== undefined &&
        !isActionAnswerConsistent(cloudAnswer, action.kind, action.itemCount, focusName)) {
        finalText = localSummary(results, action)
        source = 'hybrid'
        steps.push({
          kind: 'answer',
          title: '回答生成 · 一致性护栏',
          detail: '模型回答未完全遵循本轮工具约束，已切换为本地工具结果整理',
          ok: true,
          durationMs: 0
        })
      } else {
        finalText = cloudAnswer
        source = 'cloud'
      }
    } else {
      finalText = localSummary(results, action)
      source = 'hybrid'
      steps.push({
        kind: 'answer',
        title: '回答生成 · 本地兜底',
        detail: '云端回答层失败，已用本地工具结果整理答案',
        ok: true,
        durationMs: 0
      })
    }
  } else {
    finalText = localSummary(results, action)
  }

  return {
    text: finalText,
    source: source,
    steps: steps,
    references: mergeReferences(results),
    evidences: mergeEvidences(results),
    action: action
  }
}

/** 暴露给测试/说明使用，避免把默认题量写死在多个页面。 */
export function agentDefaultItemCount(): number {
  return AGENT_DEFAULT_ITEM_COUNT
}
