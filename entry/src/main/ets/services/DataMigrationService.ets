/**
 * 知跃 AI - 数据版本迁移与备份恢复（P1-04）
 *
 * 解决的问题：Preferences 里的 6 类学习数据（事件、BKT、曝光、错题、练习历史、
 * 会话快照）随着版本升级会不断增加字段。旧版本 App 写下的数据在新版本里读，
 * 一旦字段缺失就可能被当成"新用户"，用户会以为进度丢了。
 *
 * 这里提供三件事：
 *   1) migrateLearningData()：把旧结构升级到当前 DATA_VERSION，升级前先自动备份；
 *   2) createBackup() / restoreBackup()：可回滚的整库快照；
 *   3) getDataHealth()：给"数据体检"页面用的版本、备份时间、问题清单。
 *
 * 原则：版本比当前新时不做任何写入（旧代码不认识新字段，硬降级只会毁数据）。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { DATA_VERSION } from '../models/LearningModels'
import { runDataExclusive } from './DataWriteLock'

const STORE_NAME: string = 'learning_prefs'
const VERSION_KEY: string = 'data_schema_version'
const BACKUP_PREFIX: string = 'data_backup_'
// 恢复中断标记：存在时说明上次恢复到一半，下次启动会重试（幂等）
const RESTORE_MARKER_KEY: string = 'restore_in_progress'
const MAX_BACKUPS: number = 3

export type MigrationStatus = 'ok' | 'migrated' | 'version-mismatch' | 'failed'

export interface MigrationResult {
  status: MigrationStatus
  fromVersion: number
  toVersion: number
  message: string
}

export interface BackupEnvelope {
  createdAt: number
  version: number
  entryCount: number
  data: Record<string, string>
}

export interface DataHealthReport {
  version: number
  expectedVersion: number
  latestBackupAt: number
  entryCount: number
  issues: string[]
}

function readVersion(raw: Object | undefined): number {
  if (raw === undefined || raw === null) {
    return 0
  }
  const parsed = Number(raw as string)
  if (!Number.isFinite(parsed) || parsed < 0) {
    return 0
  }
  return Math.floor(parsed)
}

function isPlainObject(value: Object | undefined): boolean {
  return value !== undefined && value !== null && typeof value === 'object' && !Array.isArray(value)
}

/**
 * 迁移入口。幂等：已是当前版本时只返回 ok，不做任何写入。
 */
export async function migrateLearningData(
  context: common.UIAbilityContext
): Promise<MigrationResult> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const rawVersion = await store.get(VERSION_KEY, '0')
    const from = readVersion(rawVersion)

    if (from > DATA_VERSION) {
      return {
        status: 'version-mismatch',
        fromVersion: from,
        toVersion: DATA_VERSION,
        message: '本地数据版本（v' + from + '）高于当前应用（v' + DATA_VERSION +
          '），已停止写入以保护数据，请升级应用'
      }
    }
    if (from === DATA_VERSION) {
      return {
        status: 'ok',
        fromVersion: from,
        toVersion: DATA_VERSION,
        message: '数据版本已是最新'
      }
    }

    // 升级前先整库备份，失败则不迁移（宁可旧数据可用，也不做半截升级）
    await createBackup(context, 'pre_v' + DATA_VERSION)

    // v0/v1/v2 -> v3：补齐答题事件链需要的键，并给旧 BKT 状态补默认半衰期
    const all = await store.getAll() as Record<string, string>
    const keys: string[] = Object.keys(all)
    if (keys.indexOf('answer_event_log') < 0) {
      await store.put('answer_event_log', '[]')
    }
    if (keys.indexOf('answer_pending_queue') < 0) {
      await store.put('answer_pending_queue', '[]')
    }
    if (keys.indexOf('answer_applied_ids') < 0) {
      await store.put('answer_applied_ids', '[]')
    }

    const bktRaw = all['bkt_knowledge_states']
    if (bktRaw !== undefined) {
      try {
        const states = JSON.parse(bktRaw as string) as Record<string, Object>
        let changed = false
        const ids = Object.keys(states)
        for (let i = 0; i < ids.length; i++) {
          const state = states[ids[i]] as Record<string, Object>
          if (state === undefined || state === null) {
            continue
          }
          if (state['halfLifeDays'] === undefined) {
            state['halfLifeDays'] = 7
            changed = true
          }
          if (state['attempts'] === undefined) {
            state['attempts'] = 0
            changed = true
          }
          if (state['correctCount'] === undefined) {
            state['correctCount'] = 0
            changed = true
          }
        }
        if (changed) {
          await store.put('bkt_knowledge_states', JSON.stringify(states))
        }
      } catch (err) {
        // BKT 数据损坏：不清空，交给读取方按"数据异常"提示；只记录问题
        console.error('迁移时 BKT 数据解析失败，已保留原文')
      }
    }

    await store.put(VERSION_KEY, String(DATA_VERSION))
    await store.flush()

    return {
      status: 'migrated',
      fromVersion: from,
      toVersion: DATA_VERSION,
      message: '数据已从 v' + from + ' 升级到 v' + DATA_VERSION + '（升级前已自动备份）'
    }
  } catch (err) {
    const error = err as BusinessError
    return {
      status: 'failed',
      fromVersion: 0,
      toVersion: DATA_VERSION,
      message: '数据迁移失败：' + error.message
    }
  }
}

/**
 * 生成整库备份，返回备份键名。
 * 只保留最近 MAX_BACKUPS 份，避免 Preferences 越滚越大。
 */

export async function createBackup(
  context: common.UIAbilityContext,
  tag: string = 'manual'
): Promise<string> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const all = await store.getAll() as Record<string, string>

    const data: Record<string, string> = {}
    const keys: string[] = Object.keys(all)

    for (let i = 0; i < keys.length; i++) {
      const key = keys[i]

      // 备份里不再嵌套备份，避免指数膨胀
      if (key.indexOf(BACKUP_PREFIX) === 0) {
        continue
      }

      data[key] = all[key] as string
    }

    const envelope: BackupEnvelope = {
      createdAt: Date.now(),
      version: DATA_VERSION,
      entryCount: Object.keys(data).length,
      data: data
    }

    const backupKey = BACKUP_PREFIX + Date.now() + '_' + tag

    await store.put(backupKey, JSON.stringify(envelope))
    await store.flush()

    await pruneBackups(context)

    return backupKey
  } catch (err) {
    const error = err as BusinessError
    console.error('创建学习数据备份失败：' + error.message)
    throw new Error('创建学习数据备份失败：' + error.message)
  }
}


async function pruneBackups(context: common.UIAbilityContext): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const all = await store.getAll() as Record<string, string>
  const keys: string[] = Object.keys(all)
    .filter((key: string) => key.indexOf(BACKUP_PREFIX) === 0)
    .sort()
  if (keys.length <= MAX_BACKUPS) {
    return
  }
  const removed = keys.length - MAX_BACKUPS
  for (let i = 0; i < removed; i++) {
    await store.delete(keys[i])
  }
  await store.flush()
}

/** 最近一次备份时间；没有备份返回 0（不含"恢复前自动备份"，避免自我覆盖） */
export async function latestBackupAt(context: common.UIAbilityContext): Promise<number> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const all = await store.getAll() as Record<string, string>
  const key = pickLatestRestorableBackupKey(all)
  if (key === '') {
    return 0
  }
  try {
    const envelope = JSON.parse(all[key] as string) as BackupEnvelope
    return envelope.createdAt
  } catch (err) {
    return 0
  }
}

// 备份键按时间戳升序命名；"_before_restore" 是恢复前的安全快照，
// 不能作为下一次"恢复最新备份"的目标，否则会自己恢复自己。
function pickLatestRestorableBackupKey(all: Record<string, string>): string {
  const keys: string[] = Object.keys(all)
    .filter((key: string) => key.indexOf(BACKUP_PREFIX) === 0)
    .filter((key: string) => key.indexOf('_before_restore') < 0)
    .sort()
  return keys.length === 0 ? '' : keys[keys.length - 1]
}

/**
 * 用最近一份"用户可见备份"恢复。
 *
 * P1-01：完整快照语义 —— 备份里没有的键会被删除（备份键本身受保护），
 * 恢复前先把当前状态另存一份（tag=before_restore，不会被当作下一次恢复目标）。
 * 中断可重试：写入 restore_in_progress 标记，恢复成功后再清除。
 */
export async function restoreLatestBackup(
  context: common.UIAbilityContext
): Promise<boolean> {
  let ok = false
  await runDataExclusive(async () => {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const all = await store.getAll() as Record<string, string>
    const key = pickLatestRestorableBackupKey(all)
    if (key === '') {
      return
    }
    ok = await restoreBackupByKey(context, key)
  })
  return ok
}

export async function restoreBackupByKey(
  context: common.UIAbilityContext,
  backupKey: string
): Promise<boolean> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const current = await store.getAll() as Record<string, string>
  const raw = current[backupKey]
  if (raw === undefined) {
    return false
  }
  let envelope: BackupEnvelope
  try {
    envelope = JSON.parse(raw) as BackupEnvelope
  } catch (err) {
    return false
  }
  if (!isPlainObject(envelope.data as Object) || envelope.version > DATA_VERSION) {
    return false
  }

  // 1) 先给当前状态留退路（不会被当成恢复目标）
  await createBackup(context, 'before_restore')

  // 2) 记录可重试标记：中断后下次启动/再次点击可以继续
  await store.put(RESTORE_MARKER_KEY, JSON.stringify({
    backupKey: backupKey,
    startedAt: Date.now()
  }))
  await store.flush()

  // 3) 差集删除：当前有、快照没有的键（备份键本身受保护）
  const targetKeys: string[] = Object.keys(envelope.data)
  const extraKeys: string[] = Object.keys(current)
    .filter((key: string) => targetKeys.indexOf(key) < 0)
    .filter((key: string) => key.indexOf(BACKUP_PREFIX) < 0)
    .filter((key: string) => key !== RESTORE_MARKER_KEY)
  for (let i = 0; i < extraKeys.length; i++) {
    try {
      await store.delete(extraKeys[i])
    } catch (err) {
      // 键不存在时忽略
    }
  }

  // 4) 写回快照
  for (let i = 0; i < targetKeys.length; i++) {
    await store.put(targetKeys[i], envelope.data[targetKeys[i]])
  }
  await store.flush()

  // 5) 校验：快照键必须全部能读回
  const after = await store.getAll() as Record<string, string>
  for (let i = 0; i < targetKeys.length; i++) {
    if (after[targetKeys[i]] === undefined) {
      return false
    }
  }

  await store.delete(RESTORE_MARKER_KEY)
  await store.flush()
  return true
}

/** 启动时检测上一次恢复是否中断；若中断则重试一次（幂等） */
export async function recoverInterruptedRestore(
  context: common.UIAbilityContext
): Promise<boolean> {
  let recovered = false
  await runDataExclusive(async () => {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const raw = await store.get(RESTORE_MARKER_KEY, '')
    if (raw === '' || raw === undefined) {
      return
    }
    let marker: Record<string, Object> = {} as Record<string, Object>
    try {
      marker = JSON.parse(raw as string) as Record<string, Object>
    } catch (err) {
      await store.delete(RESTORE_MARKER_KEY)
      await store.flush()
      return
    }
    const backupKey = marker['backupKey'] as string
    if (backupKey === undefined || backupKey.length === 0) {
      await store.delete(RESTORE_MARKER_KEY)
      await store.flush()
      return
    }
    recovered = await restoreBackupByKey(context, backupKey)
  })
  return recovered
}

/** 数据体检：版本、备份时间、明显异常 */
export async function getDataHealth(
  context: common.UIAbilityContext
): Promise<DataHealthReport> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  const all = await store.getAll() as Record<string, string>
  const version = readVersion(await store.get(VERSION_KEY, '0'))
  const keys: string[] = Object.keys(all)
  const issues: string[] = []

  if (version > DATA_VERSION) {
    issues.push('数据版本 v' + version + ' 高于应用 v' + DATA_VERSION)
  } else if (version < DATA_VERSION) {
    issues.push('数据尚未迁移：v' + version + ' → v' + DATA_VERSION)
  }

  const jsonKeys: string[] = [
    'learning_events', 'answer_event_log', 'answer_pending_queue',
    'answer_applied_ids', 'answer_event_progress', 'answer_failed_events',
    'bkt_knowledge_states', 'exercise_exposure', 'wrong_book', 'wrong_cleared_at',
    'practice_history', 'imported_packs', 'vocab_word_states'
  ]
  for (let i = 0; i < jsonKeys.length; i++) {
    const key = jsonKeys[i]
    if (all[key] === undefined) {
      continue
    }
    try {
      JSON.parse(all[key] as string)
    } catch (err) {
      issues.push(key + ' 无法解析')
    }
  }

  // P1-01：上次恢复如果没跑完，这里要显式暴露，而不是装作正常
  if (all[RESTORE_MARKER_KEY] !== undefined) {
    issues.push('上次数据恢复未完成，可在启动时自动重试或重新执行恢复')
  }

  // 提交链体检：队列里还有多少条待恢复
  if (all['answer_pending_queue'] !== undefined) {
    try {
      const pending = JSON.parse(all['answer_pending_queue'] as string) as Object[]
      if (Array.isArray(pending) && pending.length > 0) {
        issues.push('有 ' + pending.length + ' 条作答待恢复')
      }
    } catch (err) {
      // 已在上面按"无法解析"记录
    }
  }

  const lastBackup = await latestBackupAt(context)
  return {
    version: version,
    expectedVersion: DATA_VERSION,
    latestBackupAt: lastBackup,
    entryCount: keys.length,
    issues: issues
  }
}
