/**
 * 知跃 AI - 复习紧急度
 *
 * 纯函数，供复习中心排序与标签使用：
 *   · 逾期 >= 3 天：紧急
 *   · 逾期 1~2 天：尽快
 *   · 今天到期：今天
 *   · 未逾期（理论上不进队列）：按今天处理
 */

export type ReviewUrgency = 'critical' | 'soon' | 'today'

export function reviewUrgency(overdueDays: number): ReviewUrgency {
  if (overdueDays >= 3) {
    return 'critical'
  }
  if (overdueDays >= 1) {
    return 'soon'
  }
  return 'today'
}

export function reviewUrgencyLabel(urgency: string): string {
  if (urgency === 'critical') {
    return '紧急'
  }
  if (urgency === 'soon') {
    return '尽快'
  }
  return '今天'
}

export function reviewUrgencyColor(urgency: string): string {
  if (urgency === 'critical') {
    return '#DC2626'
  }
  if (urgency === 'soon') {
    return '#D97706'
  }
  return '#0D9488'
}

/**
 * 复习排序比较器：
 *   overdue：逾期天数降序，再按掌握度升序
 *   mastery：掌握度升序，再按逾期天数降序
 */
export function compareReviewPriority(
  aOverdue: number,
  aMastery: number,
  bOverdue: number,
  bMastery: number,
  mode: string
): number {
  if (mode === 'mastery') {
    if (aMastery !== bMastery) {
      return aMastery - bMastery
    }
    return bOverdue - aOverdue
  }
  if (aOverdue !== bOverdue) {
    return bOverdue - aOverdue
  }
  return aMastery - bMastery
}
