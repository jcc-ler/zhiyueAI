/**
 * 知跃 AI - 模型默认配置
 *
 * 这里只放"空 Key 的默认值"，不要在这里写真实密钥。
 * 运行时配置由 services/LlmConfigService.ets 读取：
 *   · 非敏感字段（apiBase/model）保存在本机 Preferences；
 *   · API Key 优先存入 AssetStoreKit，不进入源码、Git 或 HAP。
 */
export interface ModelConfigShape {
  apiBase: string
  apiKey: string
  model: string
}

export const MODEL_CONFIG: ModelConfigShape = {
  apiBase: 'https://api.deepseek.com/v1',
  apiKey: '',
  model: 'deepseek-chat'
}

function trimTrailingSlashes(value: string): string {
  let result = value.trim()
  while (result.endsWith('/')) {
    result = result.substring(0, result.length - 1)
  }
  return result
}

/** 用户可能粘贴完整的 /chat/completions 地址，这里统一还原成 Base URL。 */
export function normalizeApiBase(value: string): string {
  let base = trimTrailingSlashes(value)
  const suffix = '/chat/completions'
  while (base.endsWith(suffix)) {
    base = trimTrailingSlashes(base.substring(0, base.length - suffix.length))
  }
  return base
}

/**
 * 生产地址必须走 HTTPS。
 * 为了方便课堂演示，仅额外允许本机回环地址（配合 Ollama 与 hdc rport）；其它 HTTP 地址一律拒绝。
 */
export function isAllowedApiBase(value: string): boolean {
  const base = normalizeApiBase(value)
  if (base.indexOf('https://') === 0) {
    return base.length > 'https://'.length
  }
  const localPrefixes: string[] = [
    'http://127.0.0.1',
    'http://localhost',
    'http://10.0.2.2'
  ]
  for (let i = 0; i < localPrefixes.length; i++) {
    const prefix = localPrefixes[i]
    if (base.indexOf(prefix) === 0) {
      const rest = base.substring(prefix.length)
      // 只接受 host 后的端口/路径/结束，拒绝 http://127.0.0.1.evil.com 这类前缀绕过
      if (rest.length === 0 || rest.indexOf(':') === 0 || rest.indexOf('/') === 0) {
        return true
      }
    }
  }
  return false
}

/** OpenAI 兼容接口的完整地址；所有 AI 服务共用这一处拼接。 */
export function chatCompletionsUrl(value: string): string {
  return normalizeApiBase(value) + '/chat/completions'
}
