/**
 * 知跃 AI - AI 智能练习页
 *
 * 这个页面回答一个问题："算法到底给我排了什么题，为什么排这些？"
 * 因此在界面上一共呈现四层信息：
 *   1. 处方（headline）：这一轮要攻克什么
 *   2. 依据（rationale）：诊断 / 就绪度 / 难度 / 去重 四类理由
 *   3. 题目（items）：标注每道题的角色（针对弱项 / 补前置 / 间隔复习）
 *   4. 结果（mastery changes）：练习前后 BKT 掌握度的真实变化
 */

import { promptAction, router } from '@kit.ArkUI'
import { BottomNav } from '../components/BottomNav'
import { answerFeedback } from '../common/Feedback'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import {
  AnswerEvent,
  AnswerEvidence,
  PracticeAnswer,
  MasterySnapshot,
  PracticeRecord,

  SavedPracticeItem,
  SavedPracticeSession
} from '../models/LearningModels'
import { computeLogOddsShift, oddsMultiplier, describeEvidence } from '../algorithms/EvidenceModel'
import { ErrorDiagnosis, classifyError } from '../algorithms/ErrorDiagnosis'
import { Exercise, getExerciseById } from '../models/ExerciseBank'
import {
  getKnowledgePointName,
  getAllKnowledgePointIds,
  getKnowledgePointById,

  VOCAB_ACADEMIC_CORE
} from '../models/KnowledgeCatalog'
import { BKTState, getBKTState, getBKTStates } from '../algorithms/BKTService'
import { VOCABULARY_WORDS } from '../models/VocabularyData'
import {
  ExerciseRole,
  PracticePlan,
  ScheduledExercise
} from '../algorithms/AdaptiveExerciseScheduler'
import {
  buildAgentPracticePlan,
  buildFreePracticePlan,
  buildGrammarPlan,
  buildPracticePlan,
  buildReviewPlan,
  buildWrongBookPlan,
  buildTargetedPracticePlan,
  clearPracticeSessionState,
  consumeAgentPracticeRequest,
  consumeFreePracticeRequest,
  consumePracticeMode,
  requestPracticeMode,
  AgentPracticeRequest,
  FreePracticeRequest,
  loadPracticeSessionState,
  savePracticeRecord,
  savePracticeSessionState
} from '../services/PracticeService'
import {
  buildAnswerEvent,
  describeFailure,
  recoverPendingAnswers,
  submitAnswer
} from '../services/AnswerSubmissionService'
import { waitForDataReady } from '../services/StartupCoordinator'
import { sidePaddingForWidth } from '../common/Breakpoints'
import { getTodayString } from '../models/VocabularyData'
import { WidgetSync } from '../services/WidgetSync'
import { ensureImportedLoaded } from '../services/ContentPackService'

@Entry
@Component
struct Practice {
  @State loading: boolean = true
  @State practiceMode: string = 'auto'
  @State items: ScheduledExercise[] = []
  @State headline: string = ''
  @State rationale: string[] = []
  @State estimatedMinutes: number = 0
  @State sessionId: string = ''
  // 排题依据默认收起：手机上先让学生看到题目，想看理由再点开
  @State showRationale: boolean = false
  @State currentIndex: number = 0
  @State selectedIndex: number = -1
  @State answered: boolean = false
  @State correctCount: number = 0
  @State resultPop: boolean = false
  @State skippedCount: number = 0
  @State finished: boolean = false
  @State currentMastery: number = 0
  @State currentMasteryBefore: number = 0
  @State focusIds: string[] = []
  @State focusNames: string[] = []
  @State focusBefore: number[] = []
  @State focusAfter: number[] = []
  // 本次作答的证据（时长 × 难度）折算出的几率倍数，展示给用户看"算法确实在用时"
  @State evidenceText: string = ''
  @State evidenceOddsValue: number = 1
  // 答错时的错因诊断（仅答错展示）
  @State errorLabel: string = ''
  @State errorDetail: string = ''
  @State errorAdvice: string = ''
  // 期望收益调度给出的"本轮预计提升"；<0 表示不展示（配额模式/恢复会话）
  @State expectedGain: number = -1
  // P0-01：作答提交状态。区分"已点击"和"已保存成功"，
  // 失败时保留 pendingEvent，允许用户原样重试（同一 eventId，不会重复计分）
  @State submitting: boolean = false
  @State submitFailed: boolean = false
  @State submitFailure: string = ''
  // 已保存、但因保序等待前一条事件写入（不算失败，也不会丢）
  @State submitQueued: boolean = false
  // 冷启动时自动续传的历史待提交事件条数（>0 时在顶部提示）
  @State recoveredCount: number = 0
  // P1-06：窗口宽度（平板/横屏收敛内容宽度）
  @State windowWidth: number = 360

  private pendingEvent: AnswerEvent | undefined = undefined

  private answers: PracticeAnswer[] = []
  // 记录被跳过的题号，返回上一题重新作答时可把跳过计数减回来
  private skippedIndexes: number[] = []
  private questionStartAt: number = 0
  private sessionStartAt: number = 0
  // 第一次进入时消费入口模式；"再练一组"沿用当前模式
  private planLoaded: boolean = false
  // Agent 约定的题量/领域；"再练一组"时复用，保证题单口径一致
  private activeAgentRequest: AgentPracticeRequest | undefined = undefined
  private scroller: Scroller = new Scroller()

  aboutToAppear(): void {
    this.loadPlan()
  }

  /**
   * 生成练习处方，并记录每个目标知识点的"练习前掌握度"。
   * 进入时先尝试恢复今天的未完成会话；恢复失败再生成新处方。
   */
  private async loadPlan(): Promise<void> {
    this.loading = true
    try {
      const context = getContext(this) as common.UIAbilityContext
      // 导入题库可能还没载入：练习前确保已注册，智能处方也能取到导入题
      await ensureImportedLoaded(context)
      // P1-02：等启动数据屏障完成，避免读到迁移中间态/还没续传的掌握度
      await waitForDataReady()
      // P0-01：先把上次没提交成功的作答续传掉，再生成新处方。
      // 续传在内部按 eventId 幂等，重复执行不会重复计分。
      try {
        this.recoveredCount = await recoverPendingAnswers(context)
      } catch (err) {
        console.error('待提交作答恢复失败：' + JSON.stringify(err))
      }
      // 模式由入口页通过 requestPracticeMode 指定：
      // auto = 智能处方，grammar = 语法专项，wrong = 错题重做
      const mode = this.planLoaded ? this.practiceMode : consumePracticeMode()
      // 自由练习的模块/题量/难度通过模块级请求传递，与 mode 分开消费
      const freeRequest: FreePracticeRequest | undefined =
        this.planLoaded ? undefined : consumeFreePracticeRequest()
      let agentRequest: AgentPracticeRequest | undefined = undefined
      if (mode === 'agent') {
        agentRequest = this.planLoaded
          ? this.activeAgentRequest
          : consumeAgentPracticeRequest()
        if (agentRequest === undefined) {
          agentRequest = { itemCount: 6, domain: '' }
        }
        this.activeAgentRequest = agentRequest
      }
      this.practiceMode = mode
      this.planLoaded = true

      const restored = await this.tryRestoreSession(context, mode)
      if (restored) {
        this.loading = false
        return
      }

      let plan: PracticePlan
      if (mode === 'free' && freeRequest !== undefined) {
        plan = await buildFreePracticePlan(context, freeRequest)
      } else if (mode === 'agent' && agentRequest !== undefined) {
        plan = await buildAgentPracticePlan(context, agentRequest)
      } else if (mode.indexOf('target:') === 0) {
        const targetId = mode.substring(7)
        plan = await buildTargetedPracticePlan(context, targetId, 4)
      } else if (mode === 'wrong') {
        const kpRaw = AppStorage.get<string>('wrong_filter_kp')
        const wrongKp: string = kpRaw === undefined ? '' : kpRaw
        plan = await buildWrongBookPlan(context, wrongKp)
      } else if (mode === 'grammar') {
        plan = await buildGrammarPlan(context)
      } else if (mode === 'review') {
        plan = await buildReviewPlan(context)
      } else {
        plan = await buildPracticePlan(context)
      }
      this.items = plan.items
      this.headline = plan.headline
      this.rationale = plan.rationale
      this.estimatedMinutes = plan.estimatedMinutes
      this.sessionId = plan.sessionId
      this.expectedGain = plan.expectedGain === undefined ? -1 : plan.expectedGain

      // 练习前掌握度快照
      const ids = getAllKnowledgePointIds()
      const states: BKTState[] = await getBKTStates(context, ids)

      const focusNames: string[] = []
      const focusBefore: number[] = []
      const focusAfter: number[] = []
      for (let i = 0; i < plan.focusKnowledgePointIds.length; i++) {
        const kpId = plan.focusKnowledgePointIds[i]
        focusNames.push(getKnowledgePointName(kpId))
        let mastery = 0.2
        for (let s = 0; s < states.length; s++) {
          if (states[s].knowledgePointId === kpId) {
            mastery = states[s].masteryProbability
          }
        }
        focusBefore.push(mastery)
        focusAfter.push(mastery)
      }
      this.focusIds = plan.focusKnowledgePointIds
      this.focusNames = focusNames
      this.focusBefore = focusBefore
      this.focusAfter = focusAfter

      this.currentIndex = 0
      this.selectedIndex = -1
      this.answered = false
      this.correctCount = 0
      this.skippedCount = 0
      this.finished = false
      this.answers = []
      this.sessionStartAt = Date.now()
      this.questionStartAt = Date.now()
      this.evidenceText = ''
      this.evidenceOddsValue = 1
      this.errorLabel = ''
      this.errorDetail = ''
      this.errorAdvice = ''
      this.refreshCurrentMastery()
      this.loading = false
    } catch (err) {
      const error = err as BusinessError
      console.error('生成练习处方失败：' + error.message)
      this.loading = false
      promptAction.showToast({ message: '生成练习失败，请返回重试' })
    }
  }

  // 断点续做：只恢复"今天的、同一模式、题目仍存在"的会话
  private async tryRestoreSession(
    context: common.UIAbilityContext,
    mode: string
  ): Promise<boolean> {
    const saved = await loadPracticeSessionState(context, mode)
    if (saved === undefined || saved.items.length === 0) {
      return false
    }
    if (saved.focusIds.length !== saved.focusBefore.length ||
      saved.focusIds.length !== saved.focusAfter.length ||
      saved.focusIds.length !== saved.focusNames.length) {
      return false
    }

    const items: ScheduledExercise[] = []
    for (let i = 0; i < saved.items.length; i++) {
      const exercise = getExerciseById(saved.items[i].exerciseId)
      if (exercise === undefined) {
        // 题库变了，旧快照不可用，直接重排
        return false
      }
      items.push({
        exercise: exercise,
        role: this.toRole(saved.items[i].role),
        reason: saved.items[i].reason
      })
    }

    this.items = items
    this.headline = saved.headline
    this.rationale = saved.rationale
    this.estimatedMinutes = saved.estimatedMinutes
    this.sessionId = saved.sessionId
    this.focusIds = saved.focusIds
    this.focusNames = saved.focusNames
    this.focusBefore = saved.focusBefore
    this.focusAfter = saved.focusAfter
    this.answers = saved.answers
    this.skippedCount = saved.skippedCount
    this.currentIndex = Math.max(0, Math.min(saved.currentIndex, items.length - 1))
    this.finished = false

    // 退出前可能刚答完、还没点"下一题"。此时必须恢复成"已作答"状态，
    // 否则同一道题会被再答一次，BKT 与错题本都会被重复更新。
    let restoredSelected = -1
    let restoredAnswer: PracticeAnswer | undefined = undefined
    for (let i = 0; i < saved.answers.length; i++) {
      if (saved.answers[i].exerciseId === items[this.currentIndex].exercise.id) {
        restoredSelected = saved.answers[i].selectedIndex
        restoredAnswer = saved.answers[i]
      }
    }
    this.selectedIndex = restoredSelected
    this.answered = restoredSelected >= 0

    if (restoredAnswer !== undefined) {
      const currentExercise = items[this.currentIndex].exercise
      const evidence: AnswerEvidence = {
        isCorrect: restoredAnswer.isCorrect,
        durationMs: restoredAnswer.durationMs,
        expectedSeconds: currentExercise.estimatedSeconds,
        difficulty: currentExercise.difficulty,
        skipped: false
      }
      this.evidenceOddsValue = oddsMultiplier(computeLogOddsShift(evidence))
      this.evidenceText = describeEvidence(evidence) + ' · 证据修正 ×' +
        this.evidenceOddsValue.toFixed(2)
      if (!restoredAnswer.isCorrect) {
        const diagnosis: ErrorDiagnosis = classifyError(
          currentExercise, restoredAnswer.selectedIndex, restoredAnswer.durationMs
        )
        this.errorLabel = diagnosis.label
        this.errorDetail = diagnosis.detail
        this.errorAdvice = diagnosis.advice
      } else {
        this.errorLabel = ''
        this.errorDetail = ''
        this.errorAdvice = ''
      }
    } else {
      this.evidenceText = ''
      this.evidenceOddsValue = 1
      this.errorLabel = ''
      this.errorDetail = ''
      this.errorAdvice = ''
    }

    let correct = 0
    for (let i = 0; i < saved.answers.length; i++) {
      if (saved.answers[i].isCorrect) {
        correct++
      }
    }
    this.correctCount = correct

    this.sessionStartAt = Date.now()
    this.questionStartAt = Date.now()
    this.expectedGain = -1
    this.refreshCurrentMastery()
    promptAction.showToast({ message: '已恢复上次练习进度' })
    return true
  }

  private toRole(value: string): ExerciseRole {
    if (value === 'prerequisite') {
      return 'prerequisite'
    }
    if (value === 'review') {
      return 'review'
    }
    if (value === 'extra') {
      return 'extra'
    }
    return 'target'
  }

  // 每答一题/跳过一题后落盘，杀进程重进还能接着做
  private async persistSession(): Promise<void> {
    if (this.finished || this.items.length === 0) {
      return
    }
    if (this.answers.length === 0 && this.currentIndex === 0 && this.skippedCount === 0) {
      return
    }

    const savedItems: SavedPracticeItem[] = []
    for (let i = 0; i < this.items.length; i++) {
      savedItems.push({
        exerciseId: this.items[i].exercise.id,
        role: this.items[i].role,
        reason: this.items[i].reason
      })
    }

    const state: SavedPracticeSession = {
      sessionId: this.sessionId,
      mode: this.practiceMode,
      date: getTodayString(),
      items: savedItems,
      headline: this.headline,
      rationale: this.rationale,
      estimatedMinutes: this.estimatedMinutes,
      focusIds: this.focusIds,
      focusNames: this.focusNames,
      focusBefore: this.focusBefore,
      focusAfter: this.focusAfter,
      currentIndex: this.currentIndex,
      answers: this.answers,
      skippedCount: this.skippedCount
    }

    try {
      const context = getContext(this) as common.UIAbilityContext
      await savePracticeSessionState(context, state)
    } catch (err) {
      console.error('保存练习进度失败：' + JSON.stringify(err))
    }
  }

  // 同步当前题目所属知识点的掌握度显示
  private refreshCurrentMastery(): void {
    if (this.items.length === 0) {
      return
    }
    const kpId = this.items[this.currentIndex].exercise.knowledgePointId
    for (let i = 0; i < this.focusIds.length; i++) {
      if (this.focusIds[i] === kpId) {
        this.currentMasteryBefore = this.focusBefore[i]
        this.currentMastery = this.focusAfter[i]
        return
      }
    }
    const point = getKnowledgePointById(kpId)
    const initial = point === undefined ? 0.2 : point.parameters.initialMastery
    this.currentMasteryBefore = initial
    this.currentMastery = initial
  }

  /**
   * 作答：先更新界面，再异步落盘（BKT、事件流、曝光记录）。
   */
  // 词汇题 id 形如 vocab-12-word / vocab-3-meaning；从中还原单词，走词级 BKT。
  private wordForExercise(exercise: Exercise): string {
    if (exercise.knowledgePointId !== VOCAB_ACADEMIC_CORE) {
      return ''
    }
    const parts: string[] = exercise.id.split('-')
    if (parts.length < 2) {
      return ''
    }
    const index = Number(parts[1])
    if (index < 0 || index >= VOCABULARY_WORDS.length) {
      return ''
    }
    return VOCABULARY_WORDS[index].word
  }

  private async selectAnswer(index: number): Promise<void> {
    if (this.answered || this.items.length === 0) {
      return
    }
    const item = this.items[this.currentIndex]
    const exercise = item.exercise
    const isCorrect = index === exercise.answerIndex

    this.selectedIndex = index
    this.answered = true
    answerFeedback(isCorrect)
    if (isCorrect) {
      this.correctCount += 1
    }
    // 如果这题之前被跳过，现在补答了，把跳过计数减回来
    const skippedPos = this.skippedIndexes.indexOf(this.currentIndex)
    if (skippedPos >= 0) {
      this.skippedIndexes.splice(skippedPos, 1)
      this.skippedCount = Math.max(0, this.skippedCount - 1)
    }

    const durationMs = Date.now() - this.questionStartAt
    let errorCause: string = ''
    if (isCorrect) {
      this.errorLabel = ''
      this.errorDetail = ''
      this.errorAdvice = ''
    } else {
      const diagnosis: ErrorDiagnosis = classifyError(exercise, index, durationMs)
      errorCause = diagnosis.cause
      this.errorLabel = diagnosis.label
      this.errorDetail = diagnosis.detail
      this.errorAdvice = diagnosis.advice
    }

    this.answers.push({
      exerciseId: exercise.id,
      knowledgePointId: exercise.knowledgePointId,
      selectedIndex: index,
      isCorrect: isCorrect,
      durationMs: durationMs,
      isReview: item.role === 'review',
      errorCause: errorCause
    })

    // 把"对错 + 时长 + 难度"打包成一次证据，交给 EF-BKT。
    // 时长不是装饰：同样答对，快速作答会被赋予更高的掌握几率。
    const evidence: AnswerEvidence = {
      isCorrect: isCorrect,
      durationMs: durationMs,
      expectedSeconds: exercise.estimatedSeconds,
      difficulty: exercise.difficulty,
      skipped: false
    }
    this.evidenceOddsValue = oddsMultiplier(computeLogOddsShift(evidence))
    this.evidenceText = describeEvidence(evidence) + ' · 证据修正 ×' +
      this.evidenceOddsValue.toFixed(2)

    // P0-01：一次作答只走一个入口。
    // 原始事件先落盘，再由提交服务派生 BKT / 曝光 / 错题 / 统计；
    // 失败时事件留在待提交队列，界面给出"未保存 + 重试"，不静默当成功。
    const event = buildAnswerEvent({
      sessionId: this.sessionId,
      eventType: this.practiceMode === 'grammar' ? 'grammar' : 'exercise',
      exerciseId: exercise.id,
      knowledgePointId: exercise.knowledgePointId,
      selectedIndex: index,
      isCorrect: isCorrect,
      durationMs: durationMs,
      expectedSeconds: exercise.estimatedSeconds,
      difficulty: exercise.difficulty,
      role: item.role,
      isReview: item.role === 'review',
      vocabWord: this.wordForExercise(exercise),
      errorCause: errorCause,
      timestamp: Date.now(),
      sessionDate: getTodayString(),
      // P0-03：记录作答前的模型预测，导出真人数据时可直接算 Brier/校准
      predictedP: this.currentMasteryBefore
    })
    await this.submitAnswerEvent(event)

    // 进度落盘：中途退出后可以续做。
    // 即使提交失败也要存会话，避免用户重进时丢掉已答题目。
    await this.persistSession()
  }

  /**
   * 提交一条作答并更新提交状态。
   * 成功/重复都视为"已保存"；失败时保留 pendingEvent 供原样重试。
   */
  private async submitAnswerEvent(event: AnswerEvent): Promise<void> {
    this.submitting = true
    this.submitFailed = false
    const context = getContext(this) as common.UIAbilityContext
    const result = await submitAnswer(context, event)
    this.submitting = false

    if (result.status === 'applied' || result.status === 'duplicate') {
      this.pendingEvent = undefined
      this.submitFailure = ''
      this.submitQueued = false
      await this.refreshMasteryAfterAnswer(event)
      return
    }

    if (result.status === 'queued') {
      // 已安全落盘，但前面还有未完成的事件：按顺序等待，不丢数据
      this.pendingEvent = undefined
      this.submitFailed = false
      this.submitQueued = true
      this.submitFailure = ''
      return
    }

    this.pendingEvent = event
    this.submitQueued = false
    this.submitFailed = true
    this.submitFailure = result.failure === undefined
      ? '本次作答未保存成功，可点击重试'
      : describeFailure(result.failure)
  }

  // 提交成功后再读一次 BKT，保证界面显示的是落盘后的真实掌握度
  private async refreshMasteryAfterAnswer(event: AnswerEvent): Promise<void> {
    const context = getContext(this) as common.UIAbilityContext
    let mastery = this.currentMastery
    try {
      const state = event.vocabWord === ''
        ? await getBKTState(context, event.knowledgePointId)
        : await getBKTState(context, VOCAB_ACADEMIC_CORE)
      mastery = state.masteryProbability
    } catch (err) {
      console.error('读取最新掌握度失败：' + JSON.stringify(err))
    }
    for (let i = 0; i < this.focusIds.length; i++) {
      if (this.focusIds[i] === event.knowledgePointId) {
        const next: number[] = this.focusAfter.slice()
        next[i] = mastery
        this.focusAfter = next
      }
    }
    this.currentMastery = mastery
  }

  // 重试：复用同一条事件（同一 eventId），不会重复计时或重复计分
  private async retrySubmit(): Promise<void> {
    if (this.pendingEvent === undefined || this.submitting) {
      return
    }
    await this.submitAnswerEvent(this.pendingEvent)
  }

  // 跳过本题：不写入 BKT、不进错题本，只推进进度。
  // 这样"不会做"不会被当成"答错"，避免掌握度被误判。
  private async skipQuestion(): Promise<void> {
    if (this.answered) {
      return
    }
    // 同一题反复跳过只计一次，避免返回上一题后重复累加
    if (this.skippedIndexes.indexOf(this.currentIndex) < 0) {
      this.skippedIndexes.push(this.currentIndex)
      this.skippedCount += 1
    }
    await this.nextQuestion()
  }

  // 返回上一题：已答过的题只回看解析，不重复计入 BKT；跳过过的题可以补答。
  private async previousQuestion(): Promise<void> {
    if (this.currentIndex <= 0 || this.answered) {
      return
    }
    this.currentIndex -= 1
    const exercise = this.items[this.currentIndex].exercise
    let restored: PracticeAnswer | undefined = undefined
    for (let i = this.answers.length - 1; i >= 0; i--) {
      if (this.answers[i].exerciseId === exercise.id) {
        restored = this.answers[i]
        break
      }
    }

    this.evidenceText = ''
    this.evidenceOddsValue = 1
    this.errorLabel = ''
    this.errorDetail = ''
    this.errorAdvice = ''

    if (restored === undefined) {
      // 上一题是跳过的：回到未作答状态，允许重新作答
      this.selectedIndex = -1
      this.answered = false
    } else {
      this.selectedIndex = restored.selectedIndex
      this.answered = true
      const evidence: AnswerEvidence = {
        isCorrect: restored.isCorrect,
        durationMs: restored.durationMs,
        expectedSeconds: exercise.estimatedSeconds,
        difficulty: exercise.difficulty,
        skipped: false
      }
      this.evidenceOddsValue = oddsMultiplier(computeLogOddsShift(evidence))
      this.evidenceText = describeEvidence(evidence) + ' · 证据修正 ×' +
        this.evidenceOddsValue.toFixed(2)
      if (!restored.isCorrect) {
        const diagnosis: ErrorDiagnosis = classifyError(
          exercise, restored.selectedIndex, restored.durationMs
        )
        this.errorLabel = diagnosis.label
        this.errorDetail = diagnosis.detail
        this.errorAdvice = diagnosis.advice
      }
    }

    this.refreshCurrentMastery()
    this.questionStartAt = Date.now()
    await this.persistSession()
    this.scroller.scrollEdge(Edge.Top)
  }

  private async nextQuestion(): Promise<void> {
    if (this.currentIndex < this.items.length - 1) {
      this.currentIndex += 1
      this.selectedIndex = -1
      this.answered = false
      this.evidenceText = ''
      this.evidenceOddsValue = 1
      this.errorLabel = ''
      this.errorDetail = ''
      this.errorAdvice = ''
      this.refreshCurrentMastery()
      this.questionStartAt = Date.now()
      await this.persistSession()
      this.scroller.scrollEdge(Edge.Top)
    } else {
      await this.finishSession()
    }
  }

  // 收尾：保存练习记录、展示掌握度变化
  private async finishSession(): Promise<void> {
    this.finished = true
    this.resultPop = false
    setTimeout(() => {
      animateTo({ duration: 460, curve: Curve.ExtremeDeceleration }, () => {
        this.resultPop = true
      })
    }, 80)
    this.scroller.scrollEdge(Edge.Top)

    // 全部跳过：没有任何作答，不写练习记录，也不标记"今日已完成"
    if (this.answers.length === 0) {
      try {
        const context = getContext(this) as common.UIAbilityContext
        await clearPracticeSessionState(context, this.practiceMode)
      } catch (err) {
        console.error('清除练习进度失败：' + JSON.stringify(err))
      }
      return
    }

    const changes: MasterySnapshot[] = []
    for (let i = 0; i < this.focusIds.length; i++) {
      changes.push({
        knowledgePointId: this.focusIds[i],
        before: this.focusBefore[i],
        after: this.focusAfter[i]
      })
    }

    const record: PracticeRecord = {
      sessionId: this.sessionId,
      date: getTodayString(),
      total: this.answers.length,
      correct: this.correctCount,
      durationMs: Date.now() - this.sessionStartAt,
      answers: this.answers,
      masteryChanges: changes
    }

    try {
      const context = getContext(this) as common.UIAbilityContext
      await savePracticeRecord(context, record, this.practiceMode)
      await clearPracticeSessionState(context, this.practiceMode)
      // 练习结束立即刷新桌面卡片
      WidgetSync.refresh(context).catch((err: Error) => {
        console.error('刷新服务卡片失败：' + err.message)
      })
    } catch (err) {
      console.error('保存练习记录失败：' + JSON.stringify(err))
    }
  }

  private pageTitle(): string {
    if (this.practiceMode.indexOf('target:') === 0) {
      return '知识点定向练习'
    }
    if (this.practiceMode === 'grammar') {
      return '语法专项训练'
    }
    if (this.practiceMode === 'wrong') {
      return '错题重做'
    }
    if (this.practiceMode === 'review') {
      return '到期复习'
    }
    if (this.practiceMode === 'free') {
      return '自由练习'
    }
    return 'AI 智能练习'
  }

  private roleLabel(role: ExerciseRole): string {
    if (role === 'target') {
      return this.practiceMode === 'free' ? '自选模块' : '针对弱项'
    }
    if (role === 'prerequisite') {
      return '补前置'
    }
    if (role === 'review') {
      return this.practiceMode === 'wrong' ? '错题重做' : '间隔复习'
    }
    return '补充练习'
  }

  private roleColor(role: ExerciseRole): ResourceColor {
    if (role === 'target') {
      return $r('app.color.c_primary')
    }
    if (role === 'prerequisite') {
      return $r('app.color.c_warn')
    }
    if (role === 'review') {
      return $r('app.color.c_success')
    }
    return $r('app.color.c_text_secondary')
  }

  private sidePadding(): number {
    return sidePaddingForWidth(this.windowWidth, 16)
  }

  private roleBackground(role: ExerciseRole): ResourceColor {
    if (role === 'target') {
      return $r('app.color.c_primary_soft')
    }
    if (role === 'prerequisite') {
      return $r('app.color.c_warn_tint')
    }
    if (role === 'review') {
      return $r('app.color.c_success_soft')
    }
    return $r('app.color.c_chip')
  }

  private difficultyText(difficulty: number): string {
    let text = ''
    for (let i = 0; i < 3; i++) {
      text = text + (i < difficulty ? '●' : '○')
    }
    return text
  }

  private optionBackground(index: number): ResourceColor {
    if (!this.answered) {
      return this.selectedIndex === index ? $r('app.color.c_option_picked') : $r('app.color.c_option_bg')
    }
    const answerIndex = this.items[this.currentIndex].exercise.answerIndex
    if (index === answerIndex) {
      return $r('app.color.c_option_correct')
    }
    if (index === this.selectedIndex) {
      return $r('app.color.c_option_wrong')
    }
    return $r('app.color.c_option_bg')
  }

  private optionBorderColor(index: number): ResourceColor {
    if (!this.answered) {
      return this.selectedIndex === index ? $r('app.color.c_primary') : $r('app.color.c_border')
    }
    const answerIndex = this.items[this.currentIndex].exercise.answerIndex
    if (index === answerIndex) {
      return $r('app.color.c_success')
    }
    if (index === this.selectedIndex) {
      return $r('app.color.c_danger')
    }
    return $r('app.color.c_border')
  }

  // 掌握度变化文案：四舍五入后没变化时不显示 "7% → 7%"，
  // 而是给出"持平"并配合下方的一行解释，避免用户误以为算法没反应。
  private masteryChangeText(): string {
    const before = Math.round(this.currentMasteryBefore * 100)
    const after = Math.round(this.currentMastery * 100)
    if (before === after) {
      return after + '%（持平）'
    }
    return before + '% → ' + after + '%'
  }

  private masteryUnchanged(): boolean {
    return Math.round(this.currentMasteryBefore * 100) ===
      Math.round(this.currentMastery * 100)
  }

  // P1-07：掌握度解释。用户最容易误解"掌握度下降 = 能力退步"。
  private masteryExplainText(): string {
    if (this.currentMastery < this.currentMasteryBefore) {
      return '掌握度下降不是能力退步：模型根据这次作答修正了之前的估计，连续答对会回升。'
    }
    return '掌握度是模型估计（0~100%），不等于考试分数；答题正确率见学习报告。'
  }

  // P1-07：本次练习在所有焦点知识点上的平均实际增益（百分点）
  private actualGainPt(): number {
    if (this.focusAfter.length === 0 || this.focusAfter.length !== this.focusBefore.length) {
      return 0
    }
    let sum = 0
    for (let i = 0; i < this.focusAfter.length; i++) {
      sum += this.focusAfter[i] - this.focusBefore[i]
    }
    return sum / this.focusAfter.length * 100
  }

  private progressPercent(): number {
    if (this.finished) {
      return 100
    }
    if (this.items.length === 0) {
      return 0
    }
    return (this.currentIndex + (this.answered ? 1 : 0)) / this.items.length * 100
  }

  // 证据说明拆两段：主因 + 修正倍数，各占一行
  private evidenceMain(): string {
    const idx = this.evidenceText.indexOf(' · 证据修正')
    return idx < 0 ? this.evidenceText : this.evidenceText.substring(0, idx)
  }

  private evidenceFactor(): string {
    const idx = this.evidenceText.indexOf(' · 证据修正')
    return idx < 0 ? '' : this.evidenceText.substring(idx + 3)
  }

  // 二级页入场/退场：淡入 + 上移，避免"硬切"的突兀感
  pageTransition() {
    PageTransitionEnter({ duration: 260, curve: Curve.EaseOut })
      .opacity(0)
      .translate({ y: 14 })
    PageTransitionExit({ duration: 220, curve: Curve.EaseIn })
      .opacity(0)
      .translate({ y: 6 })
  }

  build() {
    Column() {
      // 顶部栏
      Row() {
        Text('‹')
          .fontSize(32)
          .fontColor($r('app.color.c_text_primary'))
          .width(40)
          .onClick(() => router.back())

        Column() {
          Text(this.pageTitle())
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text(this.loading
            ? '正在生成处方…'
            : (this.finished
              ? '本轮完成'
              : '第 ' + (this.currentIndex + 1) + ' / ' + this.items.length + ' 题'))
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (!this.loading && !this.finished) {
          Text('✓ ' + this.correctCount)
            .fontSize(13)
            .fontColor($r('app.color.c_success'))
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor($r('app.color.c_success_soft'))
            .borderRadius(10)
        }
      }
      .width('100%')
      .padding({ left: 10, right: 18, top: 14, bottom: 10 })

      Progress({
        value: this.progressPercent(),
        total: 100,
        type: ProgressType.Linear
      })
        .color($r('app.color.c_primary'))
        .backgroundColor($r('app.color.c_border'))
        .height(5)
        .margin({ left: 18, right: 18 })

      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(48)
            .height(48)
            .color($r('app.color.c_primary'))
          Text('正在读取你的知识画像并排题…')
            .fontSize(13)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 14 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.items.length === 0) {
        Column() {
          Text('题库暂时没有可用题目')
            .fontSize(16)
            .fontColor($r('app.color.c_steel'))
          Button('返回')
            .margin({ top: 16 })
            .onClick(() => router.back())
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.finished) {
        this.FinishView()
        // 流程结束后给一个统一出口，答题过程中仍然隐藏底栏避免误触
        BottomNav({ active: '' })
      } else {
        this.QuestionView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
    // P1-06：平板/横屏时按断点收敛内容宽度
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const width = newValue.width as number
      if (width > 0) {
        this.windowWidth = width
      }
    })
  }

  @Builder
  QuestionView() {
    Column() {
    Scroll(this.scroller) {
      Column({ space: 14 }) {
        // 处方卡
        Column({ space: 10 }) {
          Row() {
            Text(
              this.practiceMode === 'wrong'
                ? '错题处方'
                : (this.practiceMode === 'grammar'
                ? '语法处方'
                : (this.practiceMode === 'review'
                  ? '复习处方'
                  : (this.practiceMode === 'free'
                    ? '自由处方'
                    : (this.practiceMode.indexOf('target:') === 0
                      ? '定向处方'
                      : 'AI 处方'))))
            )
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_on_primary'))
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor($r('app.color.c_primary'))
              .borderRadius(6)

            Blank()

            if (this.expectedGain >= 0) {
              Text('预计 +' + (this.expectedGain * 100).toFixed(1) + 'pt')
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_success'))
                .padding({ left: 6, right: 6, top: 3, bottom: 3 })
                .backgroundColor($r('app.color.c_success_soft'))
                .borderRadius(5)
                .margin({ right: 8 })
            }

            Text('约 ' + this.estimatedMinutes + ' 分钟')
              .fontSize(11)
              .fontColor($r('app.color.c_text_secondary'))
          }
          .width('100%')

          Text(this.headline)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))
            .width('100%')

          Row() {
            Text(this.showRationale ? '收起排题依据' : '为什么这样排题？')
              .fontSize(12)
              .fontColor($r('app.color.c_primary'))
              .onClick(() => {
                this.showRationale = !this.showRationale
              })
          }
          .width('100%')

          // P0-01：冷启动续传结果。有历史未保存作答被补提交时明确告知，
          // 让"数据恢复了"这件事可被用户和验收人看见。
          if (this.recoveredCount > 0) {
            Text('已自动恢复 ' + this.recoveredCount + ' 条此前未保存成功的作答')
              .fontSize(11)
              .fontColor($r('app.color.c_success'))
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor($r('app.color.c_success_soft'))
              .borderRadius(6)
          }

          if (this.showRationale) {
            Column({ space: 8 }) {
              ForEach(this.rationale, (line: string) => {
                Row() {
                  Text('·')
                    .fontSize(13)
                    .fontColor($r('app.color.c_text_muted'))
                    .margin({ right: 6, top: 1 })

                  Text(line)
                    .fontSize(12)
                    .fontColor($r('app.color.c_text_body'))
                    .lineHeight(19)
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }, (line: string, index: number) => index + '-' + line)
            }
            .width('100%')
            .padding(12)
            .backgroundColor($r('app.color.c_surface_soft'))
            .borderRadius(10)
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })

        // 题目卡
        Column({ space: 14 }) {
          Row() {
            Text(this.roleLabel(this.items[this.currentIndex].role))
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.roleColor(this.items[this.currentIndex].role))
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.roleBackground(this.items[this.currentIndex].role))
              .borderRadius(6)

            Text(getKnowledgePointName(
              this.items[this.currentIndex].exercise.knowledgePointId
            ))
              .fontSize(11)
              .fontColor($r('app.color.c_text_secondary'))
              .margin({ left: 8 })

            Blank()

            Row() {
              Text('难度')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))

              Text(this.difficultyText(this.items[this.currentIndex].exercise.difficulty))
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
                .margin({ left: 4 })
            }
          }
          .width('100%')

          Text(this.items[this.currentIndex].exercise.stem)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))
            .lineHeight(29)
            .width('100%')

          Column({ space: 10 }) {
            ForEach(this.items[this.currentIndex].exercise.options,
              (option: string, index: number) => {
                Row() {
                  Text(String.fromCharCode(65 + index))
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_text_secondary'))
                    .width(24)

                  Text(option)
                    .fontSize(15)
                    .fontColor($r('app.color.c_text_strong'))
                    .lineHeight(21)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .backgroundColor(this.optionBackground(index))
                .borderRadius(12)
                .border({ width: 1, color: this.optionBorderColor(index) })
                .onClick(() => {
                  this.selectAnswer(index)
                })
              }, (option: string, index: number) => index + '-' + option)
          }
          .width('100%')

          if (!this.answered) {
            Row() {
              if (this.currentIndex > 0) {
                Text('‹ 返回上题')
                  .fontSize(13)
                  .fontColor($r('app.color.c_text_secondary'))
                  .padding({ left: 2, right: 10, top: 8, bottom: 4 })
                  .onClick(() => {
                    this.previousQuestion()
                  })
              }

              Blank()

              Text('跳过本题 ›')
                .fontSize(13)
                .fontColor($r('app.color.c_text_muted'))
                .padding({ left: 10, right: 2, top: 8, bottom: 4 })
                .onClick(() => {
                  this.skipQuestion()
                })
            }
            .width('100%')
          }

          // 解析与掌握度变化
          if (this.answered) {
            Column({ space: 10 }) {
              Row() {
                Text(this.selectedIndex === this.items[this.currentIndex].exercise.answerIndex
                  ? '回答正确'
                  : '回答错误')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.selectedIndex === this.items[this.currentIndex].exercise.answerIndex
                    ? $r('app.color.c_success') : $r('app.color.c_danger'))

                Blank()

                Text(this.masteryChangeText())
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.currentMastery >= this.currentMasteryBefore
                    ? $r('app.color.c_success') : $r('app.color.c_warn'))
              }
              .width('100%')

              // P0-01：把"已点击"和"已保存"分开显示。
              // 保存中给明确状态，保存失败给原因和重试，绝不静默当成成功。
              if (this.submitting) {
                Row({ space: 6 }) {
                  LoadingProgress()
                    .width(14)
                    .height(14)
                    .color($r('app.color.c_primary'))
                  Text('正在保存本次作答…')
                    .fontSize(11)
                    .fontColor($r('app.color.c_text_secondary'))
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              } else if (this.submitQueued) {
                Text('本次作答已保存；前面还有待写入记录，将按顺序自动补齐')
                  .fontSize(11)
                  .fontColor($r('app.color.c_primary'))
                  .lineHeight(17)
                  .width('100%')
                  .padding(10)
                  .backgroundColor($r('app.color.c_primary_soft'))
                  .borderRadius(8)
              } else if (this.submitFailed) {
                Column({ space: 6 }) {
                  Text(this.submitFailure)
                    .fontSize(11)
                    .fontColor($r('app.color.c_warn_deep'))
                    .lineHeight(17)
                    .width('100%')

                  Text('重试保存')
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_on_primary'))
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .backgroundColor($r('app.color.c_warn'))
                    .borderRadius(8)
                    .onClick(() => {
                      this.retrySubmit()
                    })
                }
                .width('100%')
                .padding(10)
                .backgroundColor($r('app.color.c_warn_soft'))
                .borderRadius(8)
                .alignItems(HorizontalAlign.Start)
              }

              Text('该知识点掌握度已更新（BKT + 证据融合）')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))

              // P1-07：解释掌握度的含义，尤其是"越练越低"的情况
              Text(this.masteryExplainText())
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
                .lineHeight(15)
                .width('100%')

              // 让"算法在用时"这件事可见：同样是答对，快答与慢答的证据强度不同
              Row() {
                Text('证据')
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_primary'))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor($r('app.color.c_primary_soft'))
                  .borderRadius(4)

                Column({ space: 2 }) {
                  Text(this.evidenceMain())
                    .fontSize(11)
                    .fontColor($r('app.color.c_text_secondary'))

                  // 倍数单独一行，避免折行后出现孤零零的「×1.73」
                  if (this.evidenceFactor() !== '') {
                    Text(this.evidenceFactor())
                      .fontSize(11)
                      .fontColor($r('app.color.c_text_muted'))
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .margin({ left: 6 })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              // 错因诊断：答错时不只给正确答案，还说清"错在哪一类、怎么改"
              if (this.errorLabel !== '') {
                Column({ space: 5 }) {
                  Row() {
                    Text('错因')
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.c_danger'))
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor($r('app.color.c_danger_border'))
                      .borderRadius(4)

                    Text(this.errorLabel)
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.c_danger_deep'))
                      .margin({ left: 6 })
                  }
                  .width('100%')

                  Text(this.errorDetail)
                    .fontSize(11)
                    .fontColor($r('app.color.c_danger_deep'))
                    .lineHeight(17)
                    .width('100%')

                  Text('建议：' + this.errorAdvice)
                    .fontSize(11)
                    .fontColor($r('app.color.c_text_body'))
                    .lineHeight(17)
                    .width('100%')
                }
                .width('100%')
                .padding(10)
                .backgroundColor($r('app.color.c_danger_soft'))
                .borderRadius(8)
                .alignItems(HorizontalAlign.Start)
              }

              if (this.masteryUnchanged()) {
                Text('已接近掌握度下限：再答错几乎不再拉低，需要连续答对才能回升')
                  .fontSize(11)
                  .fontColor($r('app.color.c_warn'))
                  .lineHeight(17)
                  .width('100%')
              }

              Text(this.items[this.currentIndex].exercise.explanation)
                .fontSize(13)
                .fontColor($r('app.color.c_text_body'))
                .lineHeight(21)
                .width('100%')
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.c_surface_soft'))
            .borderRadius(12)
            .alignItems(HorizontalAlign.Start)

          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
      .padding({
        left: this.sidePadding(),
        right: this.sidePadding(),
        top: 14,
        bottom: 24
      })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)

    // 答完就出现的底部动作条：不用滚到卷底才找得到"下一题"
    if (this.answered) {
      Column() {
        Button(this.currentIndex === this.items.length - 1
          ? '查看本轮结果'
          : '下一题')
          .width('100%')
          .height(50)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
          .borderRadius(14)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            this.nextQuestion()
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 14 })
      .backgroundColor($r('app.color.c_bg'))
    }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  FinishView() {
    Scroll() {
      Column({ space: 16 }) {
        Column({ space: 8 }) {
          Text('本轮完成')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          if (this.answers.length === 0) {
            Text('本轮没有作答')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_secondary'))
              .margin({ top: 4 })
          } else {
            Row() {
              Text(this.correctCount + ' / ' + this.answers.length)
                .fontSize(40)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))
                .scale({ x: this.resultPop ? 1 : 0.8, y: this.resultPop ? 1 : 0.8 })
                .opacity(this.resultPop ? 1 : 0)
                .animation({ duration: 420, curve: Curve.ExtremeDeceleration })

              Text(' 正确')
                .fontSize(14)
                .fontColor($r('app.color.c_text_secondary'))
            }
            .alignItems(VerticalAlign.Bottom)
          }

          if (this.skippedCount > 0) {
            Text('跳过 ' + this.skippedCount + ' 题（不计入掌握度）')
              .fontSize(12)
              .fontColor($r('app.color.c_text_muted'))
          }

          Text(this.headline)
            .fontSize(13)
            .fontColor($r('app.color.c_text_secondary'))
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding(20)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(16)

        // 掌握度变化，这是"算法有效"的直接证据
        Column({ space: 12 }) {
          Text('练习前后掌握度变化')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))
            .width('100%')

          Text('来自 BKT 模型的实时估计')
            .fontSize(11)
            .fontColor($r('app.color.c_text_muted'))
            .width('100%')

          Text('掌握度是模型估计，不是考试分数；下降表示模型根据新作答修正了估计，不等于能力退步。')
            .fontSize(10)
            .fontColor($r('app.color.c_text_muted'))
            .lineHeight(15)
            .width('100%')

          ForEach(this.focusNames, (name: string, index: number) => {
            Column({ space: 7 }) {
              Row() {
                Text(name)
                  .fontSize(14)
                  .fontColor($r('app.color.c_steel'))

                Blank()

                Text((this.focusBefore[index] * 100).toFixed(0) + '% → ' +
                  (this.focusAfter[index] * 100).toFixed(0) + '%')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_primary'))

                Text(this.deltaText(index))
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.focusAfter[index] >= this.focusBefore[index]
                    ? $r('app.color.c_success') : $r('app.color.c_warn'))
                  .margin({ left: 8 })
              }
              .width('100%')

              Progress({
                value: this.focusAfter[index] * 100,
                total: 100,
                type: ProgressType.Linear
              })
                .width('100%')
                .height(6)
                .color($r('app.color.c_primary'))
                .backgroundColor($r('app.color.c_border'))
            }
            .width('100%')
          }, (name: string, index: number) => name + index)
        }
        .width('100%')
        .padding(16)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
        .alignItems(HorizontalAlign.Start)

        // 下一步：把最弱的知识点变成一键续练，避免"看完结果还要自己找入口"
        if (this.focusIds.length > 0) {
          Column({ space: 10 }) {
            Row() {
              Text('下一步')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('趁热打铁')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')

            Text('本轮最弱的是「' + this.weakestFocusName() + '」，现在补 4 题，记忆留存最高。')
              .fontSize(12)
              .fontColor($r('app.color.c_text_secondary'))
              .lineHeight(18)
              .width('100%')

            Button('针对「' + this.weakestFocusName() + '」再练 4 题')
              .width('100%')
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_on_primary'))
              .backgroundColor($r('app.color.c_primary'))
              .borderRadius(12)
              .onClick(() => {
                this.reviewWeakestPoint()
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)
        }

        // P1-07：把"排题时的预测"和"练习后的实际观察"摆在一起。
        // 两者口径不同（预测是期望增益，实际是 BKT 观测变化），所以明确标注、不混为一谈。
        if (this.expectedGain >= 0 && this.focusIds.length > 0) {
          Column({ space: 8 }) {
            Text('预测 vs 实际')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            Row() {
              Column({ space: 3 }) {
                Text('排题时预测')
                  .fontSize(10)
                  .fontColor($r('app.color.c_text_secondary'))

                Text('+' + (this.expectedGain * 100).toFixed(1) + 'pt')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_primary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Column({ space: 3 }) {
                Text('练习后实际')
                  .fontSize(10)
                  .fontColor($r('app.color.c_text_secondary'))

                Text((this.actualGainPt() >= 0 ? '+' : '') +
                  this.actualGainPt().toFixed(1) + 'pt')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.actualGainPt() >= this.expectedGain * 100 * 0.8
                    ? $r('app.color.c_success') : $r('app.color.c_warn'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')

            Text('预测来自排题时的期望收益，实际来自练习后 BKT 的观测变化；两者口径不同，不构成"算法准确率"结论。')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .lineHeight(15)
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)
        }

        // 错题回顾
        if (this.wrongItems().length > 0) {
          Column({ space: 10 }) {
            Text('需要再巩固的题')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            ForEach(this.wrongItems(), (item: ScheduledExercise) => {
              Column({ space: 4 }) {
                Text(item.exercise.stem)
                  .fontSize(13)
                  .fontColor($r('app.color.c_steel'))
                  .width('100%')

                Text('正确答案：' +
                  item.exercise.options[item.exercise.answerIndex])
                  .fontSize(12)
                  .fontColor($r('app.color.c_success'))
                  .width('100%')

                Text(getKnowledgePointName(item.exercise.knowledgePointId))
                  .fontSize(11)
                  .fontColor($r('app.color.c_text_muted'))
                  .width('100%')
              }
              .width('100%')
              .padding(12)
              .backgroundColor($r('app.color.c_surface_soft'))
              .borderRadius(10)
            }, (item: ScheduledExercise) => item.exercise.id)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
        }

        Button('再练一组（按最新掌握度重新排题）')
          .width('100%')
          .height(50)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
          .borderRadius(14)
          .onClick(() => {
            this.loadPlan()
          })

        Button('返回首页')
          .width('100%')
          .height(48)
          .fontSize(15)
          .fontColor($r('app.color.c_primary'))
          .backgroundColor($r('app.color.c_primary_soft'))
          .borderRadius(14)
          .onClick(() => router.back())
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
      .padding({ left: 16, right: 16, top: 16, bottom: 28 })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  private weakestFocusIndex(): number {
    let index = 0
    for (let i = 1; i < this.focusAfter.length; i++) {
      if (this.focusAfter[i] < this.focusAfter[index]) {
        index = i
      }
    }
    return index
  }

  private weakestFocusName(): string {
    return this.focusNames.length === 0 ? '' : this.focusNames[this.weakestFocusIndex()]
  }

  private reviewWeakestPoint(): void {
    if (this.focusIds.length === 0) {
      return
    }
    // 复用 KnowledgeGraph 的定向练习通道：target:<知识点> 会组 4 道题
    requestPracticeMode('target:' + this.focusIds[this.weakestFocusIndex()])
    router.replaceUrl({ url: 'pages/Practice' })
  }

  private deltaText(index: number): string {
    const delta = (this.focusAfter[index] - this.focusBefore[index]) * 100
    if (Math.round(delta) === 0) {
      return '持平'
    }
    const sign = delta > 0 ? '+' : ''
    return sign + delta.toFixed(0) + 'pt'
  }

  private wrongItems(): ScheduledExercise[] {
    const wrong: ScheduledExercise[] = []
    for (let i = 0; i < this.answers.length; i++) {
      if (!this.answers[i].isCorrect) {
        for (let j = 0; j < this.items.length; j++) {
          if (this.items[j].exercise.id === this.answers[i].exerciseId) {
            wrong.push(this.items[j])
          }
        }
      }
    }
    return wrong
  }
}
