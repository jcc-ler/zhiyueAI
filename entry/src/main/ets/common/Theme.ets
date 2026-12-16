/**
 * 设计令牌（Design Tokens）
 *
 * 目的：把散落在各页面的颜色/字号/圆角收敛成一套常量，
 * 新代码一律从这里取；老代码在改动时顺带替换，避免"同一个灰有三种写法"。
 *
 * 收敛目标（写在这里是为了以后别再扩散）：
 * - 字号 6 档：10 / 11 / 12 / 14 / 16 / 20（另有 26 给主视觉）
 * - 圆角 3 档：8（小控件）/ 12（按钮、输入）/ 16（卡片）
 * - 颜色按语义命名，不按色值命名
 */

/** 颜色 */
export class AppColors {
  /** 页面底色 */
  static readonly bg: string = '#F4F6FB'
  /** 卡片底色 */
  static readonly card: string = '#FFFFFF'
  /** 主文字（标题、正文强调） */
  static readonly textPrimary: string = '#0F2557'
  /** 正文 */
  static readonly textBody: string = '#475569'
  /** 次要文字（说明、单位） */
  static readonly textSecondary: string = '#64748B'
  /** 弱化文字（占位、脚注） */
  static readonly textMuted: string = '#94A3B8'
  /** 主题色：主按钮、进度、选中态 */
  static readonly primary: string = '#3157B7'
  /** 主题色浅底（未选中胶囊、浅蓝区块） */
  static readonly primarySoft: string = '#EAF0FF'
  /** 成功 / 已掌握 */
  static readonly success: string = '#0D9488'
  static readonly successSoft: string = '#E5F7F1'
  /** 危险 / 清除类 */
  static readonly danger: string = '#DC2626'
  static readonly dangerSoft: string = '#FEF2F2'
  /** 提醒 / 待办 */
  static readonly warn: string = '#D97706'
  static readonly warnSoft: string = '#FFF7ED'
  /** 分割线与描边 */
  static readonly divider: string = '#EDF1F7'
  static readonly border: string = '#E2E8F0'
  /** 遮罩（引导层、弹层） */
  static readonly mask: string = 'rgba(15,23,42,0.72)'
}

/** 字号 */
export class AppFont {
  /** 脚注、角标 */
  static readonly xs: number = 10
  /** 辅助信息（说明文字） */
  static readonly sm: number = 11
  /** 正文小号 */
  static readonly md: number = 12
  /** 正文 */
  static readonly base: number = 14
  /** 卡片标题 */
  static readonly title: number = 16
  /** 页面标题 */
  static readonly page: number = 20
  /** 主视觉（首页品牌、诊断标语） */
  static readonly hero: number = 26
}

/** 圆角 */
export class AppRadius {
  /** 小控件：角标、胶囊 */
  static readonly sm: number = 8
  /** 按钮、输入框、次级卡片 */
  static readonly md: number = 12
  /** 主卡片、弹层 */
  static readonly lg: number = 16
}

/** 间距 */
export class AppSpace {
  static readonly xs: number = 4
  static readonly sm: number = 8
  static readonly md: number = 12
  static readonly lg: number = 16
  static readonly xl: number = 20
}
