/**
 * 知跃 AI - 实验结论摘要（App 内展示用）
 *
 * 这些数字来自工程里的可复现脚本，不是手写文案：
 *   · EF-BKT：tools/sim/run-efbkt.mjs
 *   · EGS：   tools/sim/run-egs.mjs
 *
 * 放在单独文件里，避免"报告页写一套、文档写另一套"。
 * 更新实验后只需改这里的一处，并同步 docs 里的报告。
 */

export interface ExperimentHighlight {
  id: string
  title: string
  baseline: string
  result: string
  delta: string
  detail: string
}

export const EXPERIMENT_HIGHLIGHTS: ExperimentHighlight[] = [
  {
    id: 'ef-bkt',
    title: '证据融合 EF-BKT',
    baseline: 'Brier 0.1214',
    result: '0.1175',
    delta: '−3.2%',
    detail: '400 人 × 40 题；无信号仅 +0.0001，反向信号会变差'
  },
  {
    id: 'egs',
    title: '期望收益排题 EGS',
    baseline: '平均掌握度 46.2%',
    result: '46.6%',
    delta: '+0.4pt',
    detail: '60 人 × 3 种子 × 6 轮；薄弱点 7.04 → 6.82，重复率 21.2% → 12.0%'
  }
]

// 报告页脚注，明确"仿真 ≠ 真人"
export const EXPERIMENT_FOOTNOTE: string =
  '数据来自工程内可复现实验脚本（tools/sim），不是真人实验；方法与效度威胁见 docs。'
