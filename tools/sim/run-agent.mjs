/**
 * 知跃 AI - Agent 编排自检
 *
 * 不调用真实大模型，验证：
 *   · 本地规则规划、约束继承；
 *   · 云端 JSON 计划解析、白名单与题量校验；
 *   · Agent 实际调用本地工具，返回步骤轨迹与可执行动作；
 *   · 云端规划 + 回答链路的协议（HTTP 响应由加载器替身提供）。
 *
 * 真实 DeepSeek/Ollama 调用还需要在设备上配置 Key 后验证，本脚本只证明编排逻辑。
 *
 * 用法（工程根目录）：node tools/sim/run-agent.mjs
 */

import { loadStatefulProject } from './stateful-harness.mjs'

const { modules, stub } = await loadStatefulProject([
  'config/ModelConfig.ets',
  'services/LlmConfigService.ets',
  'services/TutorService.ets',
  'services/LlmClient.ets',
  'services/AgentPlanner.ets',
  'services/AgentTools.ets',
  'services/AgentService.ets',
  'services/LlmGuard.ets'
])
const Planner = modules.AgentPlanner
const Tools = modules.AgentTools
const Agent = modules.AgentService
const Config = modules.LlmConfigService
const Practice = modules.PracticeService
const ExerciseBank = modules.ExerciseBank
const Catalog = modules.KnowledgeCatalog
const Guard = modules.LlmGuard
const context = { fake: true }

let passed = 0
let failed = 0
function check(name, condition, detail) {
  if (condition) {
    passed++
    console.log('[PASS] ' + name + (detail === undefined ? '' : '  → ' + detail))
  } else {
    failed++
    console.log('[FAIL] ' + name + (detail === undefined ? '' : '  → ' + detail))
  }
}

function fakeCompletion(content) {
  return {
    responseCode: 200,
    result: JSON.stringify({
      choices: [{ message: { role: 'assistant', content } }]
    })
  }
}

function includes(list, value) {
  return list.indexOf(value) >= 0
}

console.log('[A] 本地规划与约束')
const Model = modules.ModelConfig
check('A0 云端 HTTPS 与小模型本机地址白名单', Model.isAllowedApiBase('https://api.deepseek.com/v1') &&
  Model.isAllowedApiBase('http://127.0.0.1:11434/v1') &&
  !Model.isAllowedApiBase('http://127.0.0.1.evil.com/v1') &&
  !Model.isAllowedApiBase('http://example.com/v1'), 'endpoint guard')
check('A0b Base URL 归一化', Model.normalizeApiBase('https://api.deepseek.com/v1/chat/completions/') ===
  'https://api.deepseek.com/v1' &&
  Model.chatCompletionsUrl('http://127.0.0.1:11434/v1/') ===
  'http://127.0.0.1:11434/v1/chat/completions', 'url normalize')
const wrongPlan = Planner.planAgentLocally('我的错题怎么办')
check('A1 错题问题走错题工具', includes(wrongPlan.tools, 'wrong_questions') &&
  includes(wrongPlan.tools, 'learning_profile'), wrongPlan.tools.join(','))
check('A2 只问错题不强推练习', !includes(wrongPlan.tools, 'propose_practice'),
  wrongPlan.tools.join(','))
check('A3 错题动作优先级', Planner.actionKindForPlan(wrongPlan.tools) === 'wrong',
  Planner.actionKindForPlan(wrongPlan.tools))

const planPrompt = Planner.planAgentLocally('我下周考四级，今天只有20分钟，错题有点多，先练什么？')
check('A4 规划问题包含画像/错题/复习/计划/排题', [
  'learning_profile', 'wrong_questions', 'pending_reviews', 'today_plan', 'propose_practice'
].every((tool) => includes(planPrompt.tools, tool)), planPrompt.tools.join(','))
check('A5 规划问题动作是开始练习', Planner.actionKindForPlan(planPrompt.tools) === 'practice')

const grammar3 = Planner.planAgentLocally('先补语法，再给我3题')
check('A6 解析题量 3 与语法范围', grammar3.constraints.itemCount === 3 &&
  grammar3.constraints.domain === 'grammar',
  JSON.stringify(grammar3.constraints))
check('A7 生成练习动作', Planner.actionKindForPlan(grammar3.tools) === 'practice')

const followUp = Planner.extractAgentConstraints('那再来一组', [
  { role: 'user', text: '先给我3题语法' }
])
check('A8 多轮继承题量与范围', followUp.itemCount === 3 && followUp.domain === 'grammar',
  JSON.stringify(followUp))
const concept = Planner.planAgentLocally('现在完成时怎么判断')
check('A9 概念问题走题库检索', includes(concept.tools, 'search_questions') &&
  !includes(concept.tools, 'propose_practice'), concept.tools.join(','))
const guarded = Planner.guardAgentPlan({
  intent: '学习规划',
  reason: '测试云端漏选',
  tools: ['learning_profile'],
  constraints: { itemCount: 6, domain: '' },
  source: 'cloud'
}, '我只有20分钟，先练什么？', [])
check('A10 云端漏选工具时补齐可执行动作', includes(guarded.tools, 'propose_practice') &&
  guarded.guardApplied === true, guarded.tools.join(','))
const guardedDomain = Planner.guardAgentPlan({
  intent: '学习规划',
  reason: '测试模型臆造范围',
  tools: ['learning_profile', 'propose_practice'],
  constraints: { itemCount: 6, domain: 'grammar' },
  source: 'cloud'
}, '我只有20分钟，先练什么？', [])
check('A11 模型臆造的范围被用户原话纠正', guardedDomain.constraints.domain === '',
  JSON.stringify(guardedDomain.constraints))
const guardedCount = Planner.guardAgentPlan({
  intent: '语法专项规划',
  reason: '测试模型漏读题量',
  tools: ['learning_profile', 'propose_practice'],
  constraints: { itemCount: 6, domain: 'grammar' },
  source: 'cloud'
}, '先补语法，再给我3题', [])
check('A12 模型漏读题量时按用户原话纠正', guardedCount.constraints.itemCount === 3 &&
  guardedCount.constraints.domain === 'grammar', JSON.stringify(guardedCount.constraints))
check('A13 动作回答一致性校验', Planner.isActionAnswerConsistent('建议 3 道语法题，重点一般过去时', 'practice', 3, '一般过去时') &&
  Planner.isActionAnswerConsistent('安排了三道题，重点一般过去时', 'practice', 3, '一般过去时') &&
  !Planner.isActionAnswerConsistent('建议 6 道题，重点一般过去时', 'practice', 3, '一般过去时') &&
  !Planner.isActionAnswerConsistent('建议 3 道题', 'practice', 3, '一般过去时') &&
  Planner.isActionAnswerConsistent('先处理错题', 'wrong', 0), 'answer action guard')

console.log('[B] 云端计划 JSON 解析')
const fenced = '```json\n' + JSON.stringify({
  intent: '学习规划',
  reason: '需要先看画像再排题',
  tools: ['learning_profile', 'propose_practice', 'not_a_tool', 'propose_practice'],
  constraints: { itemCount: 99, domain: 'grammar' }
}) + '\n```'
const parsed = Planner.parseAgentPlanJson(fenced, '先补语法，再给我3题', [])
check('B1 容忍代码块并校验工具白名单', parsed !== undefined &&
  parsed.tools.length === 2 && parsed.tools.indexOf('not_a_tool') < 0,
  parsed === undefined ? 'undefined' : parsed.tools.join(','))
check('B2 题量夹到上限并保留合法范围', parsed !== undefined &&
  parsed.constraints.itemCount === 10 && parsed.constraints.domain === 'grammar',
  parsed === undefined ? 'undefined' : JSON.stringify(parsed.constraints))
check('B3 非法 JSON 安全返回 undefined', Planner.parseAgentPlanJson('not-json', 'x', []) === undefined)
check('B4 全是非白名单工具时拒绝计划', Planner.parseAgentPlanJson(
  JSON.stringify({ intent: 'x', tools: ['drop_database'] }), 'x', []) === undefined)

console.log('[C] 本地工具与 Agent 回合')
stub.resetStores()
const realExercises = ExerciseBank.getExercisesForKnowledgePoint('grammar-past-simple')
const realExercise = realExercises[0]
await Practice.recordWrongAnswer(context, realExercise.id, realExercise.knowledgePointId, 0,
  'agent-seed-wrong', Date.now())

const wrongResult = await Tools.runAgentTool(context, 'wrong_questions', '我的错题怎么办', {
  itemCount: 6, domain: ''
})
check('C1 错题工具读取真实错题本', wrongResult.ok && wrongResult.itemCount === 1 &&
  wrongResult.summary.indexOf('错题本有') >= 0, wrongResult.summary)

const unknown = await Tools.runAgentTool(context, 'not_a_tool', 'x', { itemCount: 6, domain: '' })
check('C2 未知工具安全失败', !unknown.ok)

const localReply = await Agent.runAgentTurn(context, '我的错题怎么办', [])
check('C3 本地回合产生工具轨迹', localReply.source === 'local' && localReply.steps.length >= 4 &&
  localReply.steps.some((step) => step.kind === 'tool' &&
    step.title.indexOf('错题本') >= 0), localReply.steps.map((step) => step.title).join(' | '))
check('C4 错题问题返回错题重做动作', localReply.action !== undefined &&
  localReply.action.kind === 'wrong', localReply.action === undefined ? 'undefined' : localReply.action.label)

const planReply = await Agent.runAgentTurn(context, '先补语法，再给我3题', [])
check('C5 规划回合返回 3 题语法动作', planReply.action !== undefined &&
  planReply.action.kind === 'practice' && planReply.action.itemCount === 3 &&
  planReply.action.domain === 'grammar',
  planReply.action === undefined ? 'undefined' : JSON.stringify(planReply.action))
const planStep = planReply.steps.find((step) => step.kind === 'plan')
check('C6 轨迹显示题量与范围约束', planStep !== undefined &&
  planStep.detail.indexOf('题量 3') >= 0 && planStep.detail.indexOf('范围 语法') >= 0,
  planStep === undefined ? 'undefined' : planStep.detail)
const proposedPlan = await Practice.buildAgentPracticePlan(context, { itemCount: 3, domain: 'grammar' })
check('C7 生成器确实按约束出题', proposedPlan.items.length > 0 && proposedPlan.items.length <= 3 &&
  proposedPlan.items.every((item) => Catalog.getKnowledgePointById(item.exercise.knowledgePointId).domain === 'grammar'),
  proposedPlan.items.length + ' 题')

console.log('[D] 云端规划 / 回答协议（HTTP 响应由测试替身注入）')
Guard.resetRateLimit()
stub.httpControl.requests.length = 0
stub.httpControl.responses.length = 0
const saved = await Config.saveLlmConfig(context, 'https://example.invalid/v1', 'fake-key-for-protocol-test', 'mock-model')
check('D1 配置保存与 Key 查询', saved.ok && Config.isLlmConfigured())
stub.httpControl.responses.push(fakeCompletion(JSON.stringify({
  intent: '语法专项规划',
  reason: '用户要求 3 题语法',
  tools: ['learning_profile', 'propose_practice'],
  constraints: { itemCount: 3, domain: 'grammar' }
})))
const preview = await Practice.buildAgentPracticePlan(context, { itemCount: 3, domain: 'grammar' })
const previewFocus = preview.focusKnowledgePointIds.length > 0
  ? Catalog.getKnowledgePointName(preview.focusKnowledgePointIds[0])
  : '综合练习'
stub.httpControl.responses.push(fakeCompletion(
  '已根据学习画像安排 3 道语法题，重点' + previewFocus + '，请查看下方题单。'))
const cloudReply = await Agent.runAgentTurn(context, '先补语法，再给我3题', [
  { role: 'user', text: '我下周考四级' }
])
check('D2 云端链路来源清晰', cloudReply.source === 'cloud' &&
  cloudReply.steps.some((step) => step.kind === 'plan' &&
    step.detail.indexOf('云端模型选择工具') >= 0), cloudReply.source)
check('D3 云端回合产生可执行动作', cloudReply.action !== undefined &&
  cloudReply.action.kind === 'practice' && cloudReply.action.itemCount === 3,
  cloudReply.action === undefined ? 'undefined' : cloudReply.action.label)
check('D4 一次回合发起规划与回答两次请求', stub.httpControl.requests.length === 2,
  String(stub.httpControl.requests.length))
check('D5 请求地址统一为 /chat/completions', stub.httpControl.requests.every((request) =>
  request.url === 'https://example.invalid/v1/chat/completions'),
  stub.httpControl.requests.map((request) => request.url).join(' | '))
stub.httpControl.responses.length = 0
Guard.resetRateLimit()
await Config.saveLlmConfig(context, 'https://example.invalid/v1', '', 'mock-model')
const fallbackReply = await Agent.runAgentTurn(context, '现在完成时怎么判断', [])
check('D6 清除 Key 后自动回本地工具', !Config.isLlmConfigured() && fallbackReply.source === 'local',
  fallbackReply.source)

console.log('-----------------------------------------------')
console.log('合计 ' + (passed + failed) + ' 项，通过 ' + passed + ' 项，失败 ' + failed + ' 项')
console.log('===============================================')
if (failed > 0) {
  process.exit(1)
}
