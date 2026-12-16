/**
 * 知跃 AI - Agent 规划器（纯函数层）
 *
 * 职责：
 *   · 把"模型选的工具"校验成白名单内的工具列表；
 *   · 模型不可用/输出非法时，用本地规则生成同一结构的计划；
 *   · 从当前问题和最近上下文里提取"题量 / 范围"约束。
 *
 * 这里不依赖 ArkUI、存储或网络，方便在 Node 中做回归测试。
 */

export interface AgentChatMessage {
  role: string
  text: string
}

export interface AgentConstraints {
  itemCount: number
  // '' 表示不限制；'grammar' / 'vocabulary'
  domain: string
}

export interface AgentPlan {
  intent: string
  reason: string
  tools: string[]
  constraints: AgentConstraints
  // 'cloud' = 云端模型规划；'local' = 本地规则
  source: string
  // 云端计划缺少主流程必需工具时，由本地规则补齐（只补安全/可执行性，不覆盖模型意图）
  guardApplied?: boolean
}

export const AGENT_DEFAULT_ITEM_COUNT: number = 6
export const AGENT_MAX_ITEM_COUNT: number = 10
export const AGENT_MAX_TOOL_STEPS: number = 6
export const AGENT_MAX_HISTORY_MESSAGES: number = 6

export const AGENT_TOOL_NAMES: string[] = [
  'learning_profile',
  'pending_reviews',
  'wrong_questions',
  'today_plan',
  'search_questions',
  'propose_practice'
]

export const AGENT_TOOL_LABELS: string[] = [
  '学习画像',
  '到期复习',
  '错题本',
  '今日计划',
  '题库检索',
  '生成练习'
]

export function isAllowedAgentTool(name: string): boolean {
  return AGENT_TOOL_NAMES.indexOf(name) >= 0
}

export function toolLabel(name: string): string {
  const index = AGENT_TOOL_NAMES.indexOf(name)
  return index < 0 ? name : AGENT_TOOL_LABELS[index]
}

function clampItemCount(value: number): number {
  if (!Number.isFinite(value)) {
    return AGENT_DEFAULT_ITEM_COUNT
  }
  const rounded = Math.round(value)
  if (rounded < 1) {
    return 1
  }
  if (rounded > AGENT_MAX_ITEM_COUNT) {
    return AGENT_MAX_ITEM_COUNT
  }
  return rounded
}

function chineseNumber(value: string): number {
  const map: Record<string, number> = {
    '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, '五': 5,
    '六': 6, '七': 7, '八': 8, '九': 9, '十': 10
  }
  if (value === '十') {
    return 10
  }
  if (value.length === 1) {
    const result = map[value]
    return result === undefined ? -1 : result
  }
  // 十一、十二等简单中文数字
  if (value.indexOf('十') === 0) {
    const suffix = map[value.substring(1)]
    return suffix === undefined ? -1 : 10 + suffix
  }
  return -1
}

function domainFromText(text: string): string {
  if (text.indexOf('语法') >= 0 || text.indexOf('时态') >= 0 ||
    text.indexOf('从句') >= 0 || text.indexOf('虚拟语气') >= 0 ||
    text.indexOf('非谓语') >= 0) {
    return 'grammar'
  }
  if (text.indexOf('词汇') >= 0 || text.indexOf('单词') >= 0 ||
    text.indexOf('词书') >= 0 || text.indexOf('背词') >= 0) {
    return 'vocabulary'
  }
  return ''
}

function findItemCount(text: string): number {
  const digit = text.match(/(\d+)\s*(?:道题|道|题)/)
  if (digit !== null && digit.length > 1) {
    return clampItemCount(Number(digit[1]))
  }
  const chinese = text.match(/([一二两三四五六七八九十]+)\s*(?:道题|道|题)/)
  if (chinese !== null && chinese.length > 1) {
    const parsed = chineseNumber(chinese[1])
    if (parsed > 0) {
      return clampItemCount(parsed)
    }
  }
  return -1
}

function historyTexts(history: AgentChatMessage[]): string[] {
  const texts: string[] = []
  for (let i = history.length - 1; i >= 0; i--) {
    if (history[i].role === 'user') {
      texts.push(history[i].text)
    }
  }
  return texts
}

/**
 * 题量/范围约束。
 * 当前问题优先；当前问题没写题量时，沿用最近一次用户说过的题量（例如“再来一组”）。
 */
export function extractAgentConstraints(
  question: string,
  history: AgentChatMessage[] = []
): AgentConstraints {
  let itemCount = findItemCount(question)
  if (itemCount < 0) {
    const texts = historyTexts(history)
    for (let i = 0; i < texts.length; i++) {
      itemCount = findItemCount(texts[i])
      if (itemCount > 0) {
        break
      }
    }
  }
  if (itemCount < 0) {
    itemCount = AGENT_DEFAULT_ITEM_COUNT
  }

  let domain = domainFromText(question)
  if (domain === '') {
    const texts = historyTexts(history)
    for (let i = 0; i < texts.length; i++) {
      domain = domainFromText(texts[i])
      if (domain !== '') {
        break
      }
    }
  }
  return { itemCount: itemCount, domain: domain }
}

function containsAny(text: string, keywords: string[]): boolean {
  for (let i = 0; i < keywords.length; i++) {
    if (text.indexOf(keywords[i]) >= 0) {
      return true
    }
  }
  return false
}

/** 本地规则路由：没有云模型时仍能调用真实工具完成主流程。 */
export function planAgentLocally(
  question: string,
  history: AgentChatMessage[] = []
): AgentPlan {
  const text = question.toLowerCase()
  const constraints = extractAgentConstraints(question, history)
  const planningKeywords: string[] = [
    '安排', '计划', '先练', '先补', '今天', '明天', '下周', '考试', '考四级',
    '只有', '分钟', '来一组', '给我', '再给', '练什么', '学什么', '做什么'
  ]
  const planning = containsAny(text, planningKeywords) ||
    /(\d+|[一二两三四五六七八九十]+)\s*(?:道题|道|题)/.test(text)
  const wrong = text.indexOf('错题') >= 0
  const review = containsAny(text, ['复习', '到期', '遗忘'])
  const asking = containsAny(text, ['怎么', '为什么', '是什么', '区别', '判断', '讲解', '什么意思']) ||
    text.indexOf('?') >= 0 || text.indexOf('？') >= 0

  const tools: string[] = []
  const add = (name: string): void => {
    if (tools.indexOf(name) < 0) {
      tools.push(name)
    }
  }

  let intent = '学习咨询'
  let reason = '结合当前学习状态给出下一步'

  if (wrong) {
    add('learning_profile')
    add('wrong_questions')
    if (planning) {
      add('pending_reviews')
      add('today_plan')
      add('propose_practice')
      intent = '错题驱动的学习规划'
      reason = '用户提到错题并要求安排练习，需要先看画像、错题和到期项'
    } else {
      intent = '错题诊断'
      reason = '用户关心错题，先读取错题本和当前掌握度'
    }
  } else if (planning) {
    add('learning_profile')
    add('wrong_questions')
    add('pending_reviews')
    add('today_plan')
    add('propose_practice')
    intent = constraints.domain !== ''
      ? (constraints.domain === 'grammar' ? '语法专项规划' : '词汇专项规划')
      : '学习规划'
    reason = '用户需要可执行的今日/专项练习，用画像、错题、复习和题库工具共同决策'
  } else if (review) {
    add('learning_profile')
    add('pending_reviews')
    add('today_plan')
    intent = '复习规划'
    reason = '用户关心到期复习，先读取画像、到期队列和今日计划'
  } else if (asking) {
    add('search_questions')
    add('learning_profile')
    intent = '知识点解惑'
    reason = '先检索题库/知识点，再结合学习状态回答'
  } else {
    add('learning_profile')
    add('search_questions')
  }

  return {
    intent: intent,
    reason: reason,
    tools: tools,
    constraints: constraints,
    source: 'local'
  }
}

interface PlannerConstraintJson {
  itemCount?: number
  domain?: string
}

interface PlannerJson {
  intent?: string
  reason?: string
  tools?: string[]
  constraints?: PlannerConstraintJson
}

function extractJsonObject(raw: string): string {
  const trimmed = raw.trim()
  const start = trimmed.indexOf('{')
  const end = trimmed.lastIndexOf('}')
  if (start < 0 || end <= start) {
    return ''
  }
  return trimmed.substring(start, end + 1)
}

/**
 * 解析云端模型的 JSON 计划。
 * 任何字段不合规都不抛异常；工具必须命中白名单，否则返回 undefined 让调用方降级。
 */
export function parseAgentPlanJson(
  raw: string,
  question: string,
  history: AgentChatMessage[] = []
): AgentPlan | undefined {
  const jsonText = extractJsonObject(raw)
  if (jsonText.length === 0) {
    return undefined
  }
  let parsed: PlannerJson
  try {
    parsed = JSON.parse(jsonText) as PlannerJson
  } catch (err) {
    return undefined
  }
  const rawTools = parsed.tools
  if (rawTools === undefined) {
    return undefined
  }

  const tools: string[] = []
  for (let i = 0; i < rawTools.length && tools.length < AGENT_MAX_TOOL_STEPS; i++) {
    const name = rawTools[i]
    if (typeof name === 'string' && isAllowedAgentTool(name) && tools.indexOf(name) < 0) {
      tools.push(name)
    }
  }
  if (tools.length === 0) {
    return undefined
  }

  const fallbackConstraints = extractAgentConstraints(question, history)
  let itemCount = fallbackConstraints.itemCount
  let domain = fallbackConstraints.domain
  if (parsed.constraints !== undefined) {
    if (typeof parsed.constraints.itemCount === 'number') {
      itemCount = clampItemCount(parsed.constraints.itemCount)
    }
    if (parsed.constraints.domain === 'grammar' || parsed.constraints.domain === 'vocabulary') {
      domain = parsed.constraints.domain
    }
  }

  let intent = '学习咨询'
  if (parsed.intent !== undefined && parsed.intent.trim().length > 0) {
    intent = parsed.intent.trim().substring(0, 30)
  }
  let reason = '由云端模型选择与本问题相关的学习工具'
  if (parsed.reason !== undefined && parsed.reason.trim().length > 0) {
    reason = parsed.reason.trim().substring(0, 80)
  }

  return {
    intent: intent,
    reason: reason,
    tools: tools,
    constraints: { itemCount: itemCount, domain: domain },
    source: 'cloud'
  }
}

/** 由工具列表推出界面可执行动作；多个动作时规划优先，其次错题，再次复习。 */
export function actionKindForPlan(tools: string[]): string {
  if (tools.indexOf('propose_practice') >= 0) {
    return 'practice'
  }
  if (tools.indexOf('wrong_questions') >= 0) {
    return 'wrong'
  }
  if (tools.indexOf('pending_reviews') >= 0) {
    return 'review'
  }
  return ''
}

export function actionLabelForKind(kind: string): string {
  if (kind === 'practice') {
    return '开始这组练习'
  }
  if (kind === 'wrong') {
    return '开始错题重做'
  }
  if (kind === 'review') {
    return '查看复习中心'
  }
  return ''
}

function chineseCount(value: number): string {
  const map: string[] = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九', '十']
  if (value >= 0 && value <= 10) {
    return map[value]
  }
  return ''
}

/**
 * 防止模型在回答层沿用历史题量/胡说数量。
 * 动作类回答必须体现工具给的题量（练习）或对应对象（错题/复习）。
 */
export function isActionAnswerConsistent(
  answer: string,
  kind: string,
  itemCount: number,
  focusName: string = ''
): boolean {
  if (kind === 'practice') {
    if (focusName.length > 0 && answer.indexOf(focusName) < 0) {
      return false
    }
    if (answer.indexOf(itemCount + '题') >= 0 ||
      answer.indexOf(itemCount + ' 题') >= 0 ||
      answer.indexOf(itemCount + '道') >= 0 ||
      answer.indexOf(itemCount + ' 道') >= 0) {
      return true
    }
    const chinese = chineseCount(itemCount)
    if (chinese.length > 0 &&
      (answer.indexOf(chinese + '道') >= 0 || answer.indexOf(chinese + '题') >= 0)) {
      return true
    }
    return false
  }
  if (kind === 'wrong') {
    return answer.indexOf('错题') >= 0
  }
  if (kind === 'review') {
    return answer.indexOf('复习') >= 0
  }
  return true
}

/**
 * 工具覆盖保护（Guardrail）。
 *
 * 小模型/偶发输出可能漏掉主流程必需工具。本函数只保证：
 *   · 规划类问题一定真正跑 propose_practice；
 *   · 错题/复习类问题一定读取对应数据；
 *   · 知识点问题一定检索题库；
 *   · 画像工具用于给出有依据的解释。
 * 它不删除模型已经选择的工具，也不修改模型的意图/约束。
 */
export function guardAgentPlan(
  plan: AgentPlan,
  question: string,
  history: AgentChatMessage[] = []
): AgentPlan {
  // 约束由用户原话决定；guardAgentPlan 只补齐模型漏掉的必要工具/约束，不删除已选工具。
  const local = planAgentLocally(question, history)
  const tools = plan.tools.slice()
  let changed = false
  const add = (name: string): void => {
    if (tools.indexOf(name) < 0 && tools.length < AGENT_MAX_TOOL_STEPS) {
      tools.push(name)
      changed = true
    }
  }

  if (local.tools.indexOf('learning_profile') >= 0) {
    add('learning_profile')
  }
  const localAction = actionKindForPlan(local.tools)
  if (localAction === 'practice') {
    add('propose_practice')
  } else if (localAction === 'wrong') {
    add('wrong_questions')
  } else if (localAction === 'review') {
    add('pending_reviews')
  }
  if (question.indexOf('错题') >= 0 && local.tools.indexOf('wrong_questions') >= 0) {
    add('wrong_questions')
  }
  if (local.tools.indexOf('search_questions') >= 0) {
    add('search_questions')
  }
  // 纯规划/错题/复习问题不需要题库检索；若模型额外选了它，且本地规则也不需要，则移除，
  // 避免出现“规划问题却显示检索无结果”的干扰轨迹。
  if (localAction === 'practice' && local.tools.indexOf('search_questions') < 0) {
    const searchIndex = tools.indexOf('search_questions')
    if (searchIndex >= 0) {
      tools.splice(searchIndex, 1)
      changed = true
    }
  }

  // 题量/范围只认用户当前或历史上明确说过的内容：
  // 避免小模型把"3题"读成默认 6，也避免它凭空把问题限定成"语法"。
  if (plan.constraints.itemCount !== local.constraints.itemCount ||
    plan.constraints.domain !== local.constraints.domain) {
    plan.constraints = {
      itemCount: local.constraints.itemCount,
      domain: local.constraints.domain
    }
    changed = true
  }

  plan.tools = tools
  plan.guardApplied = plan.guardApplied === true || changed
  return plan
}
