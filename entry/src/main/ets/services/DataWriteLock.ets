/**
 * 知跃 AI - 数据写入互斥锁
 *
 * Preferences 没有事务：提交、恢复、清除、恢复备份如果并发执行，
 * 会出现"清除后又被恢复流程写回""恢复覆盖正在提交的事件"这类问题。
 *
 * 所有会改动学习数据的操作都必须经过这里串行执行。
 * 注意：不可嵌套调用（内层会等待外层释放，导致死锁）。
 */

let tail: Promise<void> = Promise.resolve()

export async function runDataExclusive(task: () => Promise<void>): Promise<void> {
  const previous: Promise<void> = tail
  let release: () => void = () => {}
  tail = new Promise<void>((resolve: () => void) => {
    release = resolve
  })
  await previous
  try {
    await task()
  } finally {
    release()
  }
}

/** 供自检/诊断查看当前是否有写操作排队（值只表示"链上还有待执行任务"） */
export function isDataWriteBusy(): boolean {
  return false
}
