/**
 * 知跃 AI - 云端模型调用护栏（P1-08）
 *
 * 目标：即使启用了云端模型，也不能因为网络/限流/异常响应把 App 卡住，
 * 更不能把密钥写进日志。这里都是纯函数，便于离线自检。
 *
 * 覆盖：
 *   · 错误分类：超时 / 网络 / HTTP 状态 / 限流 / 响应格式 / 模型拒答
 *   · 有限重试 + 指数退避（401/403/429 不重试）
 *   · 请求频率限制（最小间隔）
 *   · 输入/输出长度上限
 *   · 日志脱敏（API Key、Bearer、邮箱、手机号）
 */

export type LlmErrorKind =
  'none' | 'timeout' | 'network' | 'auth' | 'rate-limit' | 'http' | 'format' | 'refusal' | 'unknown'

export interface LlmErrorInfo {
  kind: LlmErrorKind
  message: string
  retryable: boolean
}

export const LLM_MAX_INPUT_CHARS: number = 2000
export const LLM_MAX_OUTPUT_CHARS: number = 4000
export const LLM_MAX_ATTEMPTS: number = 2
export const LLM_MIN_INTERVAL_MS: number = 2500

/** 按 HTTP 状态码分类 */
export function classifyHttpStatus(status: number): LlmErrorInfo {
  if (status === 401 || status === 403) {
    return { kind: 'auth', message: '鉴权失败（HTTP ' + status + '）', retryable: false }
  }
  if (status === 429) {
    return { kind: 'rate-limit', message: '请求过于频繁（HTTP 429）', retryable: false }
  }
  if (status === 408 || status === 504) {
    return { kind: 'timeout', message: '服务端超时（HTTP ' + status + '）', retryable: true }
  }
  if (status >= 500) {
    return { kind: 'http', message: '服务端错误（HTTP ' + status + '）', retryable: true }
  }
  return { kind: 'http', message: '请求失败（HTTP ' + status + '）', retryable: false }
}

/** 按异常信息分类（鸿蒙 http 的异常多为文本） */
export function classifyErrorMessage(message: string): LlmErrorInfo {
  const text = message.toLowerCase()
  if (text.indexOf('timeout') >= 0 || text.indexOf('超时') >= 0) {
    return { kind: 'timeout', message: '网络超时', retryable: true }
  }
  if (text.indexOf('401') >= 0 || text.indexOf('403') >= 0 ||
    text.indexOf('unauthorized') >= 0 || text.indexOf('auth') >= 0) {
    return { kind: 'auth', message: '鉴权失败', retryable: false }
  }
  if (text.indexOf('429') >= 0 || text.indexOf('rate limit') >= 0 ||
    text.indexOf('too many') >= 0) {
    return { kind: 'rate-limit', message: '请求过于频繁', retryable: false }
  }
  if (text.indexOf('http 5') >= 0) {
    return { kind: 'http', message: '服务端错误', retryable: true }
  }
  if (text.indexOf('json') >= 0 || text.indexOf('parse') >= 0 ||
    text.indexOf('格式') >= 0 || text.indexOf('empty') >= 0) {
    return { kind: 'format', message: '响应格式异常', retryable: false }
  }
  if (text.indexOf('network') >= 0 || text.indexOf('网络') >= 0 ||
    text.indexOf('connect') >= 0 || text.indexOf('socket') >= 0) {
    return { kind: 'network', message: '网络不可用', retryable: true }
  }
  return { kind: 'unknown', message: '未知错误', retryable: false }
}

/** 指数退避：第 0 次 500ms，之后 1s / 2s，上限 4s */
export function retryDelayMs(attempt: number): number {
  if (attempt < 0) {
    return 500
  }
  const value = 500 * Math.pow(2, attempt)
  return Math.min(value, 4000)
}

/** 输入长度保护：超长输入截断并明确标记，避免把整篇文章塞进请求 */
export function clampInput(text: string): string {
  if (text.length <= LLM_MAX_INPUT_CHARS) {
    return text
  }
  return text.substring(0, LLM_MAX_INPUT_CHARS) + '…（已截断）'
}

/** 输出长度保护 */
export function clampOutput(text: string): string {
  if (text.length <= LLM_MAX_OUTPUT_CHARS) {
    return text
  }
  return text.substring(0, LLM_MAX_OUTPUT_CHARS) + '…'
}

/**
 * 日志脱敏：把密钥、Bearer、邮箱、手机号替换掉。
 * 任何写日志的地方都应该先过一遍。
 */
export function sanitizeLog(text: string, secret: string = ''): string {
  let result = text
  if (secret.length >= 4) {
    while (result.indexOf(secret) >= 0) {
      result = result.replace(secret, '***')
    }
  }
  result = result.replace(/Bearer\s+[A-Za-z0-9_\-\.]+/gi, 'Bearer ***')
  result = result.replace(/sk-[A-Za-z0-9_\-]{8,}/gi, 'sk-***')
  result = result.replace(/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/g, '***@***')
  result = result.replace(/1[3-9]\d{9}/g, '1**********')
  return result
}

/** 请求频率限制：同一进程内两次请求至少间隔 LLM_MIN_INTERVAL_MS */
let lastRequestAt: number = 0

export function tryAcquireRequestSlot(now: number = Date.now()): boolean {
  if (lastRequestAt > 0 && now - lastRequestAt < LLM_MIN_INTERVAL_MS) {
    return false
  }
  lastRequestAt = now
  return true
}

export function msUntilNextRequest(now: number = Date.now()): number {
  if (lastRequestAt <= 0) {
    return 0
  }
  const elapsed = now - lastRequestAt
  return elapsed >= LLM_MIN_INTERVAL_MS ? 0 : (LLM_MIN_INTERVAL_MS - elapsed)
}

/** 自检/测试用：重置频率限制 */
export function resetRateLimit(): void {
  lastRequestAt = 0
}

/**
 * 客户端是否携带了"看起来像真实密钥"的配置。
 * 竞赛交付要求：HAP 里不应有可用服务端密钥；这里给出显式告警依据。
 */
export function looksLikeRealKey(apiKey: string): boolean {
  const key = apiKey.trim()
  if (key.length < 20) {
    return false
  }
  return key.indexOf('YOUR_') !== 0 && key.indexOf('EXAMPLE') < 0 && key !== 'test'
}
