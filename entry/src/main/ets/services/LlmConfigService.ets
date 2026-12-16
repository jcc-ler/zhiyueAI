/**
 * 知跃 AI - 云端模型运行时配置
 *
 * 设计：
 *   · API 地址与模型名存本机 Preferences（不敏感）；
 *   · API Key 优先存 AssetStoreKit（系统安全存储），不写入源码、Git、日志或 HAP；
 *   · 没有配置时仍可使用本地工具模式，不让 AI 页面不可用；
 *   · 导师、Agent、长难句共用这一份配置。
 */

import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { asset } from '@kit.AssetStoreKit'
import { util } from '@kit.ArkTS'
import { http } from '@kit.NetworkKit'
import {
  MODEL_CONFIG,
  ModelConfigShape,
  chatCompletionsUrl,
  isAllowedApiBase,
  normalizeApiBase
} from '../config/ModelConfig'
import { classifyErrorMessage, classifyHttpStatus, sanitizeLog } from './LlmGuard'

const STORE_NAME: string = 'learning_prefs'
const CONFIG_KEY: string = 'llm_config_v1'
const API_KEY_ALIAS: string = 'zhiyue.llm.apiKey.v1'

interface StoredLlmConfig {
  apiBase?: string
  model?: string
}

interface ChatMessage {
  role: string
  content: string
}

export interface LlmTestResult {
  ok: boolean
  message: string
  latencyMs: number
}

export interface LlmConfigSaveResult {
  ok: boolean
  keyPersisted: boolean
  message: string
}

interface ChatCompletionChoice {
  message?: ChatMessage
}

interface ChatCompletionBody {
  choices?: ChatCompletionChoice[]
}

interface ChatErrorDetail {
  message?: string
}

interface ChatErrorBody {
  error?: ChatErrorDetail
}

let activeConfig: ModelConfigShape = {
  apiBase: MODEL_CONFIG.apiBase,
  apiKey: MODEL_CONFIG.apiKey,
  model: MODEL_CONFIG.model
}

function encodeText(value: string): Uint8Array {
  return util.TextEncoder.create('utf-8').encodeInto(value)
}

function decodeText(value: Uint8Array): string {
  return util.TextDecoder.create('utf-8').decodeToString(value)
}

function aliasQuery(): asset.AssetMap {
  const query: asset.AssetMap = new Map<asset.Tag, asset.Value>()
  query.set(asset.Tag.ALIAS, encodeText(API_KEY_ALIAS))
  return query
}

async function readStoredApiKey(): Promise<string> {
  try {
    const query: asset.AssetMap = new Map<asset.Tag, asset.Value>()
    query.set(asset.Tag.ALIAS, encodeText(API_KEY_ALIAS))
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
    const rows = await asset.query(query)
    if (rows.length === 0) {
      return ''
    }
    const secret = rows[0].get(asset.Tag.SECRET)
    if (secret === undefined || !(secret instanceof Uint8Array)) {
      return ''
    }
    return decodeText(secret)
  } catch (err) {
    console.warn('读取安全存储中的 API Key 失败，按未配置处理')
    return ''
  }
}

/**
 * 保存 Key。
 * 返回 false 表示系统安全存储不可用；此时调用方仍可在本进程内使用该 Key，但重启后不会保留。
 */
async function writeStoredApiKey(apiKey: string): Promise<boolean> {
  try {
    try {
      await asset.remove(aliasQuery())
    } catch (err) {
      // 首次保存时不存在旧资产，remove 报错属于正常情况
    }
    if (apiKey.length === 0) {
      return true
    }
    const attributes: asset.AssetMap = new Map<asset.Tag, asset.Value>()
    attributes.set(asset.Tag.ALIAS, encodeText(API_KEY_ALIAS))
    attributes.set(asset.Tag.SECRET, encodeText(apiKey))
    attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED)
    await asset.add(attributes)
    return true
  } catch (err) {
    console.warn('写入安全存储中的 API Key 失败')
    return false
  }
}

/** 每次运行都从本机读取，避免设置页改了配置但 AI 页面仍持旧配置。 */
export async function loadLlmConfig(context: common.Context): Promise<ModelConfigShape> {
  let apiBase: string = MODEL_CONFIG.apiBase
  let model: string = MODEL_CONFIG.model

  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(CONFIG_KEY, '')
    if (typeof raw === 'string' && raw.length > 0) {
      const saved = JSON.parse(raw) as StoredLlmConfig
      if (saved.apiBase !== undefined && isAllowedApiBase(saved.apiBase)) {
        apiBase = normalizeApiBase(saved.apiBase)
      }
      if (saved.model !== undefined && saved.model.trim().length > 0) {
        model = saved.model.trim()
      }
    }
  } catch (err) {
    console.warn('读取云端模型配置失败，使用默认地址')
  }

  const apiKey = await readStoredApiKey()
  activeConfig = {
    apiBase: apiBase,
    apiKey: apiKey,
    model: model
  }
  return activeConfig
}

export function getLlmConfig(): ModelConfigShape {
  return activeConfig
}

export function isLlmConfigured(): boolean {
  return activeConfig.apiBase.trim().length > 0 &&
    activeConfig.apiKey.trim().length > 0 &&
    activeConfig.model.trim().length > 0 &&
    isAllowedApiBase(activeConfig.apiBase)
}

/**
 * 保存配置。apiKey 传空串表示清除已保存的 Key。
 * 地址/模型保存成功后，即使系统安全存储异常，当前进程仍会使用传入的 Key。
 */
export async function saveLlmConfig(
  context: common.Context,
  apiBaseInput: string,
  apiKeyInput: string,
  modelInput: string
): Promise<LlmConfigSaveResult> {
  const apiBase = normalizeApiBase(apiBaseInput)
  const apiKey = apiKeyInput.trim()
  const model = modelInput.trim()

  if (apiBase.length === 0 || !isAllowedApiBase(apiBase)) {
    return {
      ok: false,
      keyPersisted: false,
      message: 'API 地址必须使用 https://；课堂本地调试仅允许 http://127.0.0.1、localhost 或 10.0.2.2。'
    }
  }
  if (model.length === 0) {
    return { ok: false, keyPersisted: false, message: '请填写模型名称' }
  }

  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const save: StoredLlmConfig = { apiBase: apiBase, model: model }
    await store.put(CONFIG_KEY, JSON.stringify(save))
    await store.flush()
  } catch (err) {
    return { ok: false, keyPersisted: false, message: '保存 API 地址/模型失败，请稍后重试' }
  }

  const keyPersisted = await writeStoredApiKey(apiKey)
  activeConfig = {
    apiBase: apiBase,
    apiKey: apiKey,
    model: model
  }

  if (apiKey.length === 0) {
    return { ok: true, keyPersisted: true, message: '已保存地址与模型；当前未配置 API Key，将使用本地工具模式。' }
  }
  if (!keyPersisted) {
    return {
      ok: true,
      keyPersisted: false,
      message: '地址与模型已保存；系统安全存储暂不可用，API Key 仅在本次运行内有效。'
    }
  }
  return { ok: true, keyPersisted: true, message: '配置已保存，API Key 已写入系统安全存储。' }
}

function describeErrorBody(raw: string): string {
  try {
    const body = JSON.parse(raw) as ChatErrorBody
    if (body.error !== undefined && body.error.message !== undefined &&
      body.error.message.length > 0) {
      return body.error.message
    }
  } catch (err) {
    // 非 JSON 错误体
  }
  return raw
}

/** 设置页的“测试连接”：真实发一次最小 chat/completions 请求，不写入任何对话记录。 */
export async function testLlmConnection(
  apiBaseInput: string,
  apiKey: string,
  model: string
): Promise<LlmTestResult> {
  const apiBase = normalizeApiBase(apiBaseInput)
  if (!isAllowedApiBase(apiBase)) {
    return { ok: false, message: 'API 地址必须是 HTTPS（本地回环地址除外）', latencyMs: 0 }
  }
  if (apiKey.trim().length === 0) {
    return { ok: false, message: '请先填写 API Key（本地 Ollama 可填任意占位值）', latencyMs: 0 }
  }
  if (model.trim().length === 0) {
    return { ok: false, message: '请填写模型名称', latencyMs: 0 }
  }

  const started = Date.now()
  const client = http.createHttp()
  try {
    const messages: ChatMessage[] = [
      { role: 'user', content: '只回复 OK，不要解释。' }
    ]
    const response = await client.request(chatCompletionsUrl(apiBase), {
      method: http.RequestMethod.POST,
      header: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + apiKey.trim()
      },
      extraData: JSON.stringify({
        model: model.trim(),
        messages: messages,
        temperature: 0,
        max_tokens: 8
      }),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 6000,
      readTimeout: 20000
    })
    if (response.responseCode < 200 || response.responseCode >= 300) {
      const statusInfo = classifyHttpStatus(response.responseCode)
      const raw = String(response.result)
      return {
        ok: false,
        message: statusInfo.message + '：' + sanitizeLog(describeErrorBody(raw), apiKey.trim()),
        latencyMs: Date.now() - started
      }
    }
    const parsed = JSON.parse(String(response.result)) as ChatCompletionBody
    const choices = parsed.choices
    if (choices === undefined || choices.length === 0 || choices[0].message === undefined ||
      choices[0].message.content.trim().length === 0) {
      return { ok: false, message: '模型返回内容为空', latencyMs: Date.now() - started }
    }
    return {
      ok: true,
      message: '连接成功，模型返回：' + choices[0].message.content.trim(),
      latencyMs: Date.now() - started
    }
  } catch (err) {
    const error = err as Error
    const info = classifyErrorMessage(error.message)
    return {
      ok: false,
      message: info.message + '：' + sanitizeLog(error.message, apiKey.trim()),
      latencyMs: Date.now() - started
    }
  } finally {
    client.destroy()
  }
}
