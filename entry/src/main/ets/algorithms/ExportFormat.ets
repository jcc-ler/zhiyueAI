/**
 * 知跃 AI - 匿名实验数据导出格式（P0-03）
 *
 * 纯函数：把原始作答事件转成《算法验证证据分层》里约定的 CSV 列。
 * 不包含任何可识别个人信息：只有匿名编号、题目/知识点、对错与耗时。
 *
 * 列（与 tools/experiment/analyze.mjs 一致）：
 *   user_id, group, knowledge_point_id, exercise_id, difficulty,
 *   predicted_p, is_correct, duration_ms, retest_days, retest_correct, timestamp
 */

import { AnswerEvent } from '../models/LearningModels'

export interface CsvBuildOptions {
  userId: string
  group: string
}

function pad(value: number, size: number): string {
  let text = '' + value
  while (text.length < size) {
    text = '0' + text
  }
  return text
}

/** 毫秒时间戳 → ISO8601（本地时区偏移用 +08:00 表示，避免运行环境差异） */
export function toIsoTime(timestamp: number): string {
  const date = new Date(timestamp)
  const year = date.getFullYear()
  const month = pad(date.getMonth() + 1, 2)
  const day = pad(date.getDate(), 2)
  const hour = pad(date.getHours(), 2)
  const minute = pad(date.getMinutes(), 2)
  const second = pad(date.getSeconds(), 2)
  return year + '-' + month + '-' + day + 'T' + hour + ':' + minute + ':' + second + '+08:00'
}

function escapeCell(value: string): string {
  if (value.indexOf(',') >= 0 || value.indexOf('"') >= 0 || value.indexOf('\n') >= 0) {
    return '"' + value.replace(/"/g, '""') + '"'
  }
  return value
}

export const CSV_HEADER: string =
  'user_id,group,knowledge_point_id,exercise_id,difficulty,' +
  'predicted_p,is_correct,duration_ms,retest_days,retest_correct,timestamp'

/**
 * 生成 CSV 文本。
 * predicted_p 缺失时留空（分析脚本会跳过校准计算，而不是拿 0 冒充）。
 */
export function buildAnswersCsv(events: AnswerEvent[], options: CsvBuildOptions): string {
  const lines: string[] = [CSV_HEADER]
  for (let i = 0; i < events.length; i++) {
    const event = events[i]
    const predicted = event.predictedP === undefined ? '' : event.predictedP.toFixed(4)
    const cells: string[] = [
      escapeCell(options.userId),
      escapeCell(options.group),
      escapeCell(event.knowledgePointId),
      escapeCell(event.exerciseId),
      String(event.difficulty),
      predicted,
      event.isCorrect ? '1' : '0',
      String(Math.max(0, Math.round(event.durationMs))),
      '0',
      '',
      toIsoTime(event.timestamp)
    ]
    lines.push(cells.join(','))
  }
  return lines.join('\n')
}

/** 导出前的样本概况，供页面提示"导出了多少条" */
export interface ExportStats {
  rows: number
  withPrediction: number
  fromTimestamp: number
  toTimestamp: number
}

export function summarizeEvents(events: AnswerEvent[]): ExportStats {
  let withPrediction = 0
  let from = 0
  let to = 0
  for (let i = 0; i < events.length; i++) {
    const event = events[i]
    if (event.predictedP !== undefined) {
      withPrediction++
    }
    if (from === 0 || event.timestamp < from) {
      from = event.timestamp
    }
    if (event.timestamp > to) {
      to = event.timestamp
    }
  }
  return { rows: events.length, withPrediction: withPrediction, fromTimestamp: from, toTimestamp: to }
}
