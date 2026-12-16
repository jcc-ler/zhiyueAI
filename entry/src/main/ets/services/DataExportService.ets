/**
 * 知跃 AI - 匿名数据导出服务（P0-03 / P2-11）
 *
 * 用途：把本机真实作答导出为 CSV，供 docs/算法验证证据分层.md 的
 * tools/experiment/analyze.mjs 直接分析（Brier / 校准 / 复测）。
 *
 * 隐私边界：
 *   · 只导出匿名编号 + 题目/知识点 + 对错/耗时；
 *   · 不导出姓名、学号、手机号、位置、设备标识；
 *   · 文件写在应用沙箱 filesDir，由用户自己拷出。
 */

import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { fileIo } from '@kit.CoreFileKit'
import { AnswerEvent } from '../models/LearningModels'
import { buildAnswersCsv, summarizeEvents, ExportStats } from '../algorithms/ExportFormat'
import { loadRawAnswerEvents, STORE_NAME } from './AnswerSubmissionService'

const ANON_ID_KEY: string = 'anon_user_id'

export interface ExportResult {
  ok: boolean
  path: string
  rows: number
  message: string
  stats: ExportStats
}

/** 匿名编号：本机随机生成一次，之后固定；不含任何个人信息 */
export async function ensureAnonymousId(context: common.Context): Promise<string> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const existing = await store.get(ANON_ID_KEY, '')
  const id = existing as string
  if (id !== undefined && id.length > 0) {
    return id
  }
  let generated = 'U'
  for (let i = 0; i < 8; i++) {
    generated = generated + Math.floor(Math.random() * 16).toString(16)
  }
  await store.put(ANON_ID_KEY, generated)
  await store.flush()
  return generated
}

function todayTag(): string {
  const date = new Date()
  const month = date.getMonth() + 1
  const day = date.getDate()
  return date.getFullYear() + '' + (month < 10 ? '0' + month : '' + month) +
    (day < 10 ? '0' + day : '' + day)
}

/**
 * 导出匿名作答 CSV 到应用沙箱。
 * group 默认 C（本机使用 EF-BKT + EGS）；做对照实验时可由测试组织者指定。
 */
export async function exportAnswersCsv(
  context: common.UIAbilityContext,
  group: string = 'C'
): Promise<ExportResult> {
  const stats: ExportStats = {
    rows: 0,
    withPrediction: 0,
    fromTimestamp: 0,
    toTimestamp: 0
  }
  try {
    const events: AnswerEvent[] = await loadRawAnswerEvents(context)
    if (events.length === 0) {
      return {
        ok: false,
        path: '',
        rows: 0,
        message: '还没有可导出的作答记录',
        stats: stats
      }
    }
    const userId = await ensureAnonymousId(context)
    const csv = buildAnswersCsv(events, { userId: userId, group: group })
    const summary = summarizeEvents(events)
    const fileName = 'answers_' + todayTag() + '.csv'
    const path = context.filesDir + '/' + fileName

    const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE |
      fileIo.OpenMode.TRUNC)
    try {
      fileIo.writeSync(file.fd, csv)
      fileIo.fsyncSync(file.fd)
    } finally {
      fileIo.closeSync(file)
    }

    return {
      ok: true,
      path: path,
      rows: summary.rows,
      message: '已导出 ' + summary.rows + ' 条匿名作答（含预测值 ' +
        summary.withPrediction + ' 条）',
      stats: summary
    }
  } catch (err) {
    const error = err as Error
    return {
      ok: false,
      path: '',
      rows: 0,
      message: '导出失败：' + error.message,
      stats: stats
    }
  }
}
