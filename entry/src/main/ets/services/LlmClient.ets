/**
 * 知跃 AI - 可插拔 LLM 适配器
 *
 * 设计目标：没有 API key 时也必须能完整演示。
 *   · offline：由 LongSentenceParser 的结果拼出可解释讲解；
 *   · cloud：配置 endpoint/key/model 后走 OpenAI 兼容的 /chat/completions；
 *   · 任何网络/解析失败都回退 offline，不阻断页面。
 *
 * 注意：不要把真实 key 提交到仓库；LLM_CONFIG 默认留空。
 */

import { http } from '@kit.NetworkKit'
import { LongSentenceAnalysis } from '../algorithms/LongSentenceParser'
import { chatCompletionsUrl, isAllowedApiBase } from '../config/ModelConfig'
import { getLlmConfig } from './LlmConfigService'
import {
  classifyErrorMessage,
  clampInput,
  clampOutput,
  LLM_MAX_ATTEMPTS,
  msUntilNextRequest,
  retryDelayMs,
  sanitizeLog,
  tryAcquireRequestSlot
} from './LlmGuard'

export interface LlmConfig {
  endpoint: string
  apiKey: string
  model: string
}

export interface LlmResult {
  text: string
  source: string
  message: string
}

/** 可注入的适配器接口；真实运行时的默认值来自统一的 LlmConfigService。 */
export function isCloudConfigured(config: LlmConfig): boolean {
  return config.endpoint.length > 0 && config.apiKey.length > 0 &&
    config.model.length > 0
}

export function offlineExplanation(analysis: LongSentenceAnalysis): string {
  if (analysis.subject === '' && analysis.predicate === '') {
    return '这句话没有识别出明确的主干。先找主语和谓语，再判断从句修饰谁。'
  }

  let text = '这句话的主干是「' + analysis.subject + ' + ' +
    analysis.predicate + (analysis.object === '' ? '' : ' + ' + analysis.object) +
    '」。'

  if (analysis.parts.length > 0) {
    text += '它包含 ' + analysis.parts.length + ' 个从句/修饰：'
    for (let i = 0; i < analysis.parts.length; i++) {
      text += '「' + analysis.parts[i].text + '」是' +
        analysis.parts[i].role + '；'
    }
  } else {
    text += '没有明显从句，重点看时态、主谓一致和介词短语。'
  }

  text += '翻译时先翻主干，再把修饰放回先行词或主句前后。'
  return text
}

interface ChatMessage {
  role: string
  content: string
}

interface ChatChoice {
  message?: ChatMessage
}

interface ChatResponse {
  choices?: ChatChoice[]
}

function buildPrompt(analysis: LongSentenceAnalysis): string {
  let parts = ''
  for (let i = 0; i < analysis.parts.length; i++) {
    parts += '\n- ' + analysis.parts[i].role + '：' + analysis.parts[i].text
  }
  return '请用四六级阅读老师的方式，讲解下面这句话：\n' +
    analysis.original + '\n\n已知主干：' + analysis.subject + ' + ' +
    analysis.predicate + ' + ' + analysis.object + '\n从句/修饰：' +
    (parts === '' ? '无明显从句' : parts) +
    '\n\n要求：先给中文主干，再逐个讲从句作用，最后给翻译顺序。控制在 180 字内。'
}

async function requestOnce(
  analysis: LongSentenceAnalysis,
  config: LlmConfig
): Promise<LlmResult> {
  const client = http.createHttp()
  try {
    const messages: ChatMessage[] = [
      { role: 'system', content: '你是大学英语四六级阅读老师，讲解要短、准、可操作。' },
      { role: 'user', content: clampInput(buildPrompt(analysis)) }
    ]
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ' + config.apiKey
    }
    const response = await client.request(config.endpoint, {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: JSON.stringify({
        model: config.model,
        messages: messages,
        temperature: 0.2
      }),
      connectTimeout: 8000,
      readTimeout: 15000
    })

    if (response.responseCode !== 200) {
      throw new Error('HTTP ' + response.responseCode)
    }

    const raw = response.result as string
    const parsed = JSON.parse(raw) as ChatResponse
    const choices = parsed.choices
    if (choices === undefined || choices.length === 0 ||
      choices[0].message === undefined ||
      choices[0].message.content === undefined) {
      throw new Error('empty completion')
    }

    return {
      text: clampOutput(choices[0].message.content),
      source: 'cloud',
      message: '云端 LLM · ' + config.model
    }
  } finally {
    client.destroy()
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(resolve, ms)
  })
}

/**
 * 云端讲解：带频率限制、有限重试（指数退避）和错误分类。
 * 任何失败都回退离线规则讲解，保证页面不被云端阻塞。
 */
async function cloudExplain(
  analysis: LongSentenceAnalysis,
  config: LlmConfig
): Promise<LlmResult> {
  const fallback = offlineExplanation(analysis)
  if (!isCloudConfigured(config)) {
    return {
      text: fallback,
      source: 'offline',
      message: '未配置云端 API，使用离线规则讲解'
    }
  }
  if (!isAllowedApiBase(config.endpoint)) {
    return {
      text: fallback,
      source: 'offline',
      message: '云端地址不合法，已使用离线规则讲解'
    }
  }

  // 频率限制：避免用户连续点击把额度打满
  if (!tryAcquireRequestSlot()) {
    const waitMs = msUntilNextRequest()
    return {
      text: fallback,
      source: 'offline',
      message: '请求过于频繁，请 ' + Math.ceil(waitMs / 1000) + ' 秒后重试（已用离线讲解）'
    }
  }

  let lastMessage = '云端不可用'
  for (let attempt = 0; attempt < LLM_MAX_ATTEMPTS; attempt++) {
    try {
      return await requestOnce(analysis, config)
    } catch (err) {
      const error = err as Error
      const info = classifyErrorMessage(error.message)
      lastMessage = info.message
      console.warn(sanitizeLog('云端讲解失败：' + error.message, config.apiKey))
      if (!info.retryable || attempt >= LLM_MAX_ATTEMPTS - 1) {
        break
      }
      await sleep(retryDelayMs(attempt))
    }
  }

  return {
    text: fallback,
    source: 'offline',
    message: '云端不可用（' + lastMessage + '），已回退离线讲解'
  }
}

function activeLongSentenceConfig(): LlmConfig {
  const runtime = getLlmConfig()
  return {
    endpoint: runtime.apiBase.length > 0 ? chatCompletionsUrl(runtime.apiBase) : '',
    apiKey: runtime.apiKey,
    model: runtime.model
  }
}

export async function explainLongSentence(
  analysis: LongSentenceAnalysis,
  config?: LlmConfig
): Promise<LlmResult> {
  return cloudExplain(analysis, config !== undefined ? config : activeLongSentenceConfig())
}
