/**
 * 知跃 AI - 统一学习数据模型
 *
 * 设计原则：
 * 1. 所有学习行为最终都落到 LearningEvent，便于统计与回放；
 * 2. 知识点掌握度由 BKT 维护，本文件只描述"状态"，不描述"算法"；
 * 3. 练习题曝光（ItemExposure）单独记录，用于避免重复出题与间隔复习。
 */

// 学习行为类型：单词自评、语法练习、智能练习
export type LearningEventType = 'vocabulary' | 'grammar' | 'exercise'

// 学习结果类型
export type LearningOutcome =
  'known' | 'unknown' | 'correct' | 'incorrect'

// 单次学习行为记录
export interface LearningEvent {
  eventId: string
  eventType: LearningEventType
  contentId: string
  knowledgePointId: string
  outcome: LearningOutcome
  timestamp: number
  sessionDate: string
}

// BKT 模型参数（四元组）
export interface BKTParameters {
  initialMastery: number
  learnProbability: number
  guessProbability: number
  slipProbability: number
}

// 知识点掌握状态
export interface KnowledgeState {
  knowledgePointId: string
  masteryProbability: number
  attempts: number
  correctCount: number
  lastPracticedAt: number
}

// 学习统计数据
export interface LearningStatistics {
  vocabularyTotal: number
  vocabularyKnown: number
  grammarTotal: number
  grammarCorrect: number
  practiceTotal: number
  practiceCorrect: number
  totalStudyTime: number
}

// 单道练习题的曝光记录（用于去重与间隔复习）
export interface ItemExposure {
  exerciseId: string
  knowledgePointId: string
  timesSeen: number
  lastSeenAt: number
  lastCorrect: boolean
  // 最后一次计入曝光的作答事件 ID：同一事件重放时不再累加 timesSeen
  lastEventId?: string
  // 最后一次计入的事件时间戳：旧事件晚到不重复累加（乱序保护）
  lastEventAt?: number
}

// 一次作答
export interface PracticeAnswer {
  exerciseId: string
  knowledgePointId: string
  selectedIndex: number
  isCorrect: boolean
  durationMs: number
  // 该题是否为"到期复习"题，用于统计记忆保持率
  isReview: boolean
  // 错因归类（仅答错时写入）：tense / agreement / form / meaning / rule
  errorCause?: string
}

/**
 * 一次作答的证据：不只记录"对/错"，还记录作答时长与题目难度。
 *
 * 为什么需要它：同样一次"答对"，3 秒内脱口而出和盯着题干犹豫 40 秒，
 * 对"是否真正掌握"的说服力不同。标准 BKT 只消费 1 bit 的对错，
 * 把时长、难度这些已经采集到的信号浪费掉了。
 */
export interface AnswerEvidence {
  isCorrect: boolean
  // 实际作答耗时（毫秒）
  durationMs: number
  // 该题的预期耗时（秒），来自题库的 estimatedSeconds
  expectedSeconds: number
  // 题目难度 1~3
  difficulty: number
  // 是否跳过（跳过不产生任何证据）
  skipped: boolean
}

// 某个知识点在一次练习前后的掌握度
export interface MasterySnapshot {
  knowledgePointId: string
  before: number
  after: number
}

// 一次完整练习记录
export interface PracticeRecord {
  sessionId: string
  date: string
  total: number
  correct: number
  durationMs: number
  answers: PracticeAnswer[]
  masteryChanges: MasterySnapshot[]
}

// 断点续做：一道题在会话快照里的最小信息
export interface SavedPracticeItem {
  exerciseId: string
  role: string
  reason: string
}

/**
 * 练习会话快照：中途退出后可以续做。
 * 只存"恢复所需"的信息，题目本体仍从 ExerciseBank 取，
 * 避免题库更新后快照里留着过期的题干/选项。
 */
export interface SavedPracticeSession {
  sessionId: string
  mode: string
  date: string
  items: SavedPracticeItem[]
  headline: string
  rationale: string[]
  estimatedMinutes: number
  focusIds: string[]
  focusNames: string[]
  focusBefore: number[]
  focusAfter: number[]
  currentIndex: number
  answers: PracticeAnswer[]
  skippedCount: number
}

// 错题本条目：同一道题反复错会累加次数
export interface WrongRecord {
  exerciseId: string
  knowledgePointId: string
  wrongCount: number
  lastWrongAt: number
  lastSelectedIndex: number
  // 最后一次累加错误的作答事件 ID：同一事件重放时不再加 1
  lastEventId?: string
  // 最后一次累加错误的事件时间戳：旧事件晚到不重复累加
  lastEventAt?: number
}

// ---------------------------------------------------------------------------
// P0-01 答题提交：统一作答事件、提交结果与错误分类
//
// 设计目标（对应整改任务书 P0-01）：
//   1. 一次作答先落一条"原始事实"（AnswerEvent），派生数据（BKT / 曝光 / 错题 /
//      统计）全部由它算出，任何一步失败都能从事件重放；
//   2. eventId 是幂等键：重放同一事件不得重复增加 attempts / wrongCount / 曝光次数；
//   3. 提交结果显式区分成功、重复、失败，失败带错误分类与可重试标记，
//      不允许把"写失败"静默当成"写成功"。
// ---------------------------------------------------------------------------

// 作答事件结构版本：字段增删时递增，迁移器按它决定兼容策略
export const ANSWER_EVENT_SCHEMA_VERSION: number = 1

// 答题提交状态
// queued：已安全落盘，但因为前面还有未完成的事件，按顺序等待派生（不丢数据、不乱序）
export type AnswerSubmitStatus = 'applied' | 'duplicate' | 'queued' | 'failed'

// 存储/解析/版本/业务错误分类
export type StorageFailureCode = 'storage' | 'parse' | 'version' | 'business'

export interface StorageFailure {
  code: StorageFailureCode
  message: string
  // 版本不兼容等需要人工处理的错误不再自动重试
  retryable: boolean
}

// 一次作答的原始事实（唯一事实记录）
export interface AnswerEvent {
  eventId: string
  sessionId: string
  eventType: LearningEventType
  exerciseId: string
  knowledgePointId: string
  // 词汇自评等没有选项的场景固定为 -1
  selectedIndex: number
  isCorrect: boolean
  durationMs: number
  expectedSeconds: number
  difficulty: number
  // 该题在本轮题单中的角色：target / prerequisite / review
  role: string
  isReview: boolean
  // 词汇题的单词（非词汇题为空字符串），用于还原词级 BKT
  vocabWord: string
  errorCause: string
  timestamp: number
  sessionDate: string
  schemaVersion: number
  // 作答前该知识点的掌握度预测（P0-03 实验导出用：用于计算 Brier/校准）
  predictedP?: number
}

// 派生阶段：失败后从断点继续，避免整条链重跑
export type AnswerDeriveStage = 'raw' | 'bkt' | 'exposure' | 'wrong' | 'stats' | 'done'

// 待提交队列条目（持久化，冷启动后可恢复）
export interface PendingAnswer {
  event: AnswerEvent
  stage: AnswerDeriveStage
  attempts: number
  lastError: string
  // 入队时间：用于 FIFO 保序与队列老化排查
  queuedAt: number
}

// 阶段检查点：每个派生阶段成功后立即落盘，进程被强杀后可从这里继续
export interface AnswerProgress {
  stage: AnswerDeriveStage
  updatedAt: number
}

// 提交结果
export interface AnswerSubmitResult {
  status: AnswerSubmitStatus
  eventId: string
  failure?: StorageFailure
}

// 原始事件最多保留条数（只用于审计与重放，不参与界面统计）
export const MAX_RAW_ANSWER_EVENTS: number = 4000
// 待提交队列上限：超过后丢弃最旧的已成功条目，防止 Preferences 膨胀
// 正常路径会"提交时先排空队列"，所以这个上限主要用于异常/离线积压的兜底
export const MAX_PENDING_ANSWERS: number = 500
// 单条事件自动重试上限，超过后保留在队列里等待人工排查
export const MAX_ANSWER_SUBMIT_ATTEMPTS: number = 5

// 数据版本（结构变化时递增，便于后续迁移）
// v2 -> v3：新增答题事件日志、待提交队列、派生幂等键（lastEventId）
export const DATA_VERSION: number = 3

// 单条学习记录最多保留的条数，避免 Preferences 无限膨胀
export const MAX_LEARNING_EVENTS: number = 2000
