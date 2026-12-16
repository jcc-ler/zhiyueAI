/**
 * 知跃 AI - 断点与布局工具（P1-06）
 *
 * 目标：平板/横屏不是把手机页面拉宽，而是按窗口宽度收敛内容宽度并预留双栏能力。
 * 这里只放纯函数，便于自检；页面根据窗口宽度调用。
 *
 * 断点参考（vp）：
 *   compact  < 600   手机竖屏
 *   medium   600~839 手机横屏 / 小平板
 *   expanded >= 840  平板横屏
 */

export type LayoutMode = 'compact' | 'medium' | 'expanded'

export const BREAKPOINT_MEDIUM: number = 600
export const BREAKPOINT_EXPANDED: number = 840
export const MAX_CONTENT_WIDTH: number = 900

export function layoutModeForWidth(width: number): LayoutMode {
  if (width >= BREAKPOINT_EXPANDED) {
    return 'expanded'
  }
  if (width >= BREAKPOINT_MEDIUM) {
    return 'medium'
  }
  return 'compact'
}

/** 是否适合双栏（平板横屏） */
export function supportsTwoColumns(width: number): boolean {
  return width >= BREAKPOINT_EXPANDED
}

/**
 * 计算左右留白：窄屏用基础边距，宽屏把内容限制在 MAX_CONTENT_WIDTH 内并居中。
 * 这样平板上不会出现"被拉成一张大纸"的手机布局。
 */
export function sidePaddingForWidth(width: number, basePadding: number = 18): number {
  if (width <= MAX_CONTENT_WIDTH) {
    return basePadding
  }
  return Math.max(basePadding, Math.floor((width - MAX_CONTENT_WIDTH) / 2))
}

/** 内容宽度（用于需要显式宽度的地方） */
export function contentWidthForWidth(width: number): number {
  if (width <= 0) {
    return 0
  }
  return Math.min(width, MAX_CONTENT_WIDTH)
}
