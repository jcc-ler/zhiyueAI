/**
 * 知跃 AI - 启动数据初始化屏障（P1-02）
 *
 * 问题：冷启动时迁移、待提交事件恢复、数据体检都是异步的，
 * 页面如果直接读数据，可能读到"迁移中间态"或"待恢复事件还没补上"的旧掌握度。
 *
 * 解决：把启动流程收敛成一个状态机 + 一个可等待的 Promise。
 *   idle → running → ready（正常）
 *                  → degraded（部分能力降级，但可以进入）
 *                  → failed（迁移失败，必须提示用户，不能当空数据）
 *
 * 页面在读取核心学习数据前 await waitForDataReady()；
 * 超时不会卡死页面，而是返回 degraded 并给出提示。
 */

import { common } from '@kit.AbilityKit'
import { migrateLearningData, MigrationResult, recoverInterruptedRestore, getDataHealth } from './DataMigrationService'
import { recoverPendingAnswers } from './AnswerSubmissionService'

export type StartupStatus = 'idle' | 'running' | 'ready' | 'degraded' | 'failed'

export interface StartupResult {
  status: StartupStatus
  message: string
  migrated: boolean
  recoveredAnswers: number
  healthIssues: number
}

const INITIAL: StartupResult = {
  status: 'idle',
  message: '',
  migrated: false,
  recoveredAnswers: 0,
  healthIssues: 0
}

let current: StartupResult = INITIAL
let running: Promise<StartupResult> | null = null

export function getStartupResult(): StartupResult {
  return current
}

/**
 * 启动核心数据流程。幂等：重复调用返回同一个 Promise。
 * 顺序：恢复中断的快照恢复 → 版本迁移 → 续传待提交事件 → 数据体检。
 */
export function startDataInitialization(
  context: common.UIAbilityContext
): Promise<StartupResult> {
  if (running !== null) {
    return running
  }
  current = {
    status: 'running',
    message: '正在初始化学习数据…',
    migrated: false,
    recoveredAnswers: 0,
    healthIssues: 0
  }
  running = (async (): Promise<StartupResult> => {
    try {
      // 1) 上次恢复如果被打断，先补完（幂等）
      await recoverInterruptedRestore(context)

      // 2) 版本迁移（升级前自动备份；高版本拒绝降级）
      const migration: MigrationResult = await migrateLearningData(context)
      if (migration.status === 'version-mismatch' || migration.status === 'failed') {
        current = {
          status: 'failed',
          message: migration.message,
          migrated: false,
          recoveredAnswers: 0,
          healthIssues: 0
        }
        return current
      }

      // 3) 续传未提交的作答（按 eventId 幂等）
      let recovered = 0
      try {
        recovered = await recoverPendingAnswers(context)
      } catch (err) {
        // 恢复失败不阻塞进入页面：队列还在，下次启动继续
        current = {
          status: 'degraded',
          message: '部分作答待恢复，稍后会自动重试',
          migrated: migration.status === 'migrated',
          recoveredAnswers: 0,
          healthIssues: 1
        }
      }

      // 4) 数据体检
      const health = await getDataHealth(context)
      const issues = health.issues.length
      const status: StartupStatus = issues > 0 ? 'degraded' : 'ready'
      current = {
        status: status,
        message: status === 'ready'
          ? '学习数据已就绪'
          : ('数据检查发现 ' + issues + ' 个提示：' + health.issues.join('；')),
        migrated: migration.status === 'migrated',
        recoveredAnswers: recovered,
        healthIssues: issues
      }
      return current
    } catch (err) {
      const error = err as Error
      current = {
        status: 'failed',
        message: '数据初始化失败：' + error.message,
        migrated: false,
        recoveredAnswers: 0,
        healthIssues: 1
      }
      return current
    }
  })()
  return running
}

/**
 * 等待初始化完成。超时返回 degraded（页面照常渲染，但给出提示）。
 * 未启动时直接返回 idle，由页面决定是否显示"准备中"。
 */
export async function waitForDataReady(timeoutMs: number = 6000): Promise<StartupResult> {
  if (running === null) {
    return current
  }
  const finished = running
  let timer: number = -1
  const timeout = new Promise<StartupResult>((resolve: (value: StartupResult) => void) => {
    timer = setTimeout(() => {
      resolve({
        status: current.status === 'running' ? 'degraded' : current.status,
        message: '数据初始化较慢，已使用当前可用数据',
        migrated: current.migrated,
        recoveredAnswers: current.recoveredAnswers,
        healthIssues: current.healthIssues
      })
    }, timeoutMs)
  })
  const result = await Promise.race([finished, timeout])
  if (timer >= 0) {
    clearTimeout(timer)
  }
  return result
}
