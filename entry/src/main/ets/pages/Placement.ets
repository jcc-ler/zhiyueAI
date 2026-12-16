/**
 * 知跃 AI - 冷启动诊断测评
 *
 * 新用户进来时，BKT 只有先验值。首页如果直接说"你最薄弱的是 X"，
 * 那是先验，不是诊断。这个页面用 6 道自适应题把先验收窄：
 *   · 每次选"当前最不确定（p 接近 0.5）"的知识点
 *   · 题目难度贴近当前掌握度（最近发展区）
 *   · 已测过的知识点降权，保证覆盖面
 *
 * 结果直接写入 BKT 与事件流，首页/报告/图谱立刻使用同一份画像。
 */

import { promptAction, router } from '@kit.ArkUI'
import { BottomNav } from '../components/BottomNav'
import { answerFeedback } from '../common/Feedback'
import { common } from '@kit.AbilityKit'
import { AnswerEvidence, PracticeAnswer } from '../models/LearningModels'
import { Exercise } from '../models/ExerciseBank'
import {
  getAllKnowledgePointIds,
  getKnowledgePointById,
  getKnowledgePointName
} from '../models/KnowledgeCatalog'
import { BKTState, getBKTStates, updateAndSaveBKT } from '../algorithms/BKTService'
import {
  PLACEMENT_ITEM_COUNT,
  distinctPointCount,
  placementReason,
  selectPlacementExercise
} from '../algorithms/PlacementSelector'
import { computeLogOddsShift, oddsMultiplier, describeEvidence } from '../algorithms/EvidenceModel'
import {
  recordExposure,
  savePracticeAnswerEvent
} from '../services/PracticeService'
import { markPlacementDone } from '../services/PlacementService'
import { loadLearningGoal } from '../services/GoalService'
import { getKnowledgePointIdsByGoal } from '../models/KnowledgeCatalog'

@Entry
@Component
struct Placement {
  @State stage: string = 'intro'
  @State loading: boolean = false
  @State errorText: string = ''
  // 学习目标：决定诊断题从哪些知识点里抽、以及难度下限
  private goalIds: string[] = []
  private goalFloor: number = 0
  private sessionSeed: number = 20261206
  @State currentIndex: number = 0
  @State selectedIndex: number = -1
  @State answered: boolean = false
  @State correctCount: number = 0

  @State currentStem: string = ''
  @State currentOptions: string[] = []
  @State currentAnswerIndex: number = 0
  @State currentKpId: string = ''
  @State currentKpName: string = ''
  @State currentDifficulty: number = 1
  @State currentExplanation: string = ''
  @State reasonText: string = ''
  @State masteryBefore: number = 0
  @State masteryAfter: number = 0
  @State evidenceText: string = ''
  @State coveredPoints: number = 0

  @State resultNames: string[] = []
  @State resultBefore: number[] = []
  @State resultAfter: number[] = []
  @State resultColors: string[] = []

  private allIds: string[] = []
  private beforeMastery: number[] = []
  private askedExerciseIds: string[] = []
  private askedKpIds: string[] = []
  private answers: PracticeAnswer[] = []
  private currentExercise: Exercise | undefined = undefined
  private questionStartAt: number = 0
  private placementStartAt: number = 0

  aboutToAppear(): void {
    this.prepare()
  }

  // 目标 → 候选知识点 + 难度下限。目标点太少时退回不限，避免排不出题
  private async loadGoalScope(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const goal = await loadLearningGoal(context)
      if (goal === '') {
        this.goalIds = []
        this.goalFloor = 0
        return
      }
      const ids = getKnowledgePointIdsByGoal(goal)
      this.goalIds = ids.length >= 3 ? ids : []
      if (goal === 'kaoyan') {
        this.goalFloor = 3
      } else if (goal === 'basic') {
        this.goalFloor = 1
      } else {
        this.goalFloor = 2
      }
    } catch (err) {
      this.goalIds = []
      this.goalFloor = 0
    }
  }

  private async prepare(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      this.allIds = getAllKnowledgePointIds()
      const states: BKTState[] = await getBKTStates(context, this.allIds)
      const before: number[] = []
      for (let i = 0; i < this.allIds.length; i++) {
        before.push(this.masteryOf(states, this.allIds[i]))
      }
      this.beforeMastery = before
    } catch (err) {
      console.error('诊断测评初始化失败：' + JSON.stringify(err))
    }
  }

  private masteryOf(states: BKTState[], knowledgePointId: string): number {
    for (let i = 0; i < states.length; i++) {
      if (states[i].knowledgePointId === knowledgePointId) {
        return states[i].masteryProbability
      }
    }
    return 0.2
  }

  private async startPlacement(): Promise<void> {
    this.loading = true
    this.errorText = ''
    // 每进一次诊断换一个种子：同一份画像重测也能看到不同的题
    this.sessionSeed = Date.now() % 1000000
    await this.loadGoalScope()
    this.askedExerciseIds = []
    this.askedKpIds = []
    this.answers = []
    this.currentIndex = 0
    this.correctCount = 0
    this.coveredPoints = 0
    this.placementStartAt = Date.now()

    const loaded = await this.loadNextQuestion()
    this.loading = false
    if (loaded) {
      this.stage = 'quiz'
    } else {
      this.errorText = '题库暂时没有可用题目，请稍后重试'
    }
  }

  // 读取最新 BKT → 选下一题 → 写入界面状态
  private async loadNextQuestion(): Promise<boolean> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const states: BKTState[] = await getBKTStates(context, this.allIds)
      const next = selectPlacementExercise(
        states,
        this.askedExerciseIds,
        this.askedKpIds,
        this.sessionSeed + this.currentIndex,
        this.goalIds,
        this.goalFloor
      )
      if (next === undefined) {
        return false
      }

      this.currentExercise = next
      this.currentStem = next.stem
      this.currentOptions = next.options
      this.currentAnswerIndex = next.answerIndex
      this.currentKpId = next.knowledgePointId
      this.currentKpName = getKnowledgePointName(next.knowledgePointId)
      this.currentDifficulty = next.difficulty
      this.currentExplanation = next.explanation
      this.reasonText = placementReason(next.knowledgePointId, states)
      this.masteryBefore = this.masteryOf(states, next.knowledgePointId)
      this.masteryAfter = this.masteryBefore
      this.evidenceText = ''
      this.selectedIndex = -1
      this.answered = false
      this.questionStartAt = Date.now()
      return true
    } catch (err) {
      console.error('选择诊断题失败：' + JSON.stringify(err))
      return false
    }
  }

  private async selectAnswer(index: number): Promise<void> {
    if (this.answered || this.currentExercise === undefined) {
      return
    }
    const exercise = this.currentExercise
    const isCorrect = index === exercise.answerIndex
    this.selectedIndex = index
    this.answered = true
    answerFeedback(isCorrect)
    if (isCorrect) {
      this.correctCount += 1
    }

    const durationMs = Date.now() - this.questionStartAt
    const evidence: AnswerEvidence = {
      isCorrect: isCorrect,
      durationMs: durationMs,
      expectedSeconds: exercise.estimatedSeconds,
      difficulty: exercise.difficulty,
      skipped: false
    }
    this.evidenceText = describeEvidence(evidence) + ' · 证据修正 ×' +
      oddsMultiplier(computeLogOddsShift(evidence)).toFixed(2)

    const context = getContext(this) as common.UIAbilityContext

    try {
      const state = await updateAndSaveBKT(
        context, exercise.knowledgePointId, isCorrect, evidence
      )
      this.masteryAfter = state.masteryProbability
    } catch (err) {
      console.error('诊断更新 BKT 失败：' + JSON.stringify(err))
    }

    try {
      await savePracticeAnswerEvent(
        context, exercise.id, exercise.knowledgePointId, isCorrect
      )
    } catch (err) {
      console.error('诊断写入事件流失败：' + JSON.stringify(err))
    }

    await recordExposure(context, exercise.id, exercise.knowledgePointId, isCorrect)

    this.answers.push({
      exerciseId: exercise.id,
      knowledgePointId: exercise.knowledgePointId,
      selectedIndex: index,
      isCorrect: isCorrect,
      durationMs: durationMs,
      isReview: false
    })
    this.askedExerciseIds.push(exercise.id)
    this.askedKpIds.push(exercise.knowledgePointId)
    this.coveredPoints = distinctPointCount(this.askedKpIds)
  }

  private async nextQuestion(): Promise<void> {
    if (this.currentIndex < PLACEMENT_ITEM_COUNT - 1) {
      this.currentIndex += 1
      const loaded = await this.loadNextQuestion()
      if (!loaded) {
        await this.finishPlacement()
      }
    } else {
      await this.finishPlacement()
    }
  }

  private async finishPlacement(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      await markPlacementDone(context)
      const states: BKTState[] = await getBKTStates(context, this.allIds)

      const names: string[] = []
      const before: number[] = []
      const after: number[] = []
      const colors: string[] = []
      for (let i = 0; i < this.allIds.length; i++) {
        const id = this.allIds[i]
        const point = getKnowledgePointById(id)
        names.push(getKnowledgePointName(id))
        before.push(this.beforeMastery.length > i ? this.beforeMastery[i] : 0.2)
        after.push(this.masteryOf(states, id))
        colors.push(point === undefined ? '#3157B7' : point.color)
      }
      this.resultNames = names
      this.resultBefore = before
      this.resultAfter = after
      this.resultColors = colors
      this.stage = 'result'
    } catch (err) {
      console.error('诊断收尾失败：' + JSON.stringify(err))
      promptAction.showToast({ message: '诊断结果保存失败，请重试' })
    }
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
    if (index === this.currentAnswerIndex) {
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
    if (index === this.currentAnswerIndex) {
      return $r('app.color.c_success')
    }
    if (index === this.selectedIndex) {
      return $r('app.color.c_danger')
    }
    return $r('app.color.c_border')
  }

  private progressPercent(): number {
    if (this.stage === 'result') {
      return 100
    }
    return (this.currentIndex + (this.answered ? 1 : 0)) / PLACEMENT_ITEM_COUNT * 100
  }

  private deltaText(index: number): string {
    const delta = (this.resultAfter[index] - this.resultBefore[index]) * 100
    if (Math.round(delta) === 0) {
      return '持平'
    }
    return (delta > 0 ? '+' : '') + delta.toFixed(0) + 'pt'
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
          Text('诊断测评')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text(this.stage === 'intro'
            ? '6 道题，定位你的起点'
            : (this.stage === 'result'
              ? '诊断完成'
              : '第 ' + (this.currentIndex + 1) + ' / ' + PLACEMENT_ITEM_COUNT + ' 题'))
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 18, top: 14, bottom: 10 })

      if (this.stage !== 'intro') {
        Progress({
          value: this.progressPercent(),
          total: 100,
          type: ProgressType.Linear
        })
          .color($r('app.color.c_primary'))
          .backgroundColor($r('app.color.c_border'))
          .height(5)
          .margin({ left: 18, right: 18 })
      }

      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(48)
            .height(48)
            .color($r('app.color.c_primary'))
          Text('正在准备诊断题…')
            .fontSize(13)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 14 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.stage === 'intro') {
        this.IntroView()
      } else if (this.stage === 'result') {
        this.ResultView()
        // 诊断结束给统一出口；答题过程中隐藏底栏
        BottomNav({ active: '' })
      } else {
        this.QuizView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }

  @Builder
  IntroView() {
    Scroll() {
      Column({ space: 18 }) {
        Column({ space: 10 }) {

          Text('先认识你，再教你')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text('新用户没有答题记录，系统只能拿先验值猜。先做 6 道题，把「猜」变成「诊断」。')
            .fontSize(13)
            .fontColor($r('app.color.c_text_secondary'))
            .lineHeight(20)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Column({ space: 12 }) {
          this.IntroPoint('1', '每题都选「你最不确定」的知识点', '信息量最大，6 题就能覆盖 4~6 个知识点。')
          this.IntroPoint('2', '难度贴着你的水平走', '按最近发展区出题，不会一上来就劝退。')
          this.IntroPoint('3', '不记分，只用来定位', '结果写入本机 BKT，不上传服务器。')
        }
        .width('100%')
        .padding(16)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })

        Row() {
          Text('6 道题')
            .fontSize(12)
            .fontColor($r('app.color.c_warn'))
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .backgroundColor($r('app.color.c_warn_soft'))
            .borderRadius(8)

          Text('约 2 分钟')
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ left: 10 })
        }
        .width('100%')

        Button('开始诊断')
          .width('100%')
          .height(50)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
          .borderRadius(14)
          .onClick(() => {
            this.startPlacement()
          })

        if (this.errorText !== '') {
          Text(this.errorText)
            .fontSize(12)
            .fontColor($r('app.color.c_danger'))
            .width('100%')
        }

        Text('稍后再说，先随便看看')
          .fontSize(13)
          .fontColor($r('app.color.c_text_muted'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 6, bottom: 20 })
          .onClick(() => router.back())
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
      .padding({ left: 18, right: 18, top: 8 })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  @Builder
  IntroPoint(symbol: string, title: string, desc: string) {
    Row() {
      Text(symbol)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.c_on_primary'))
        .width(26)
        .height(26)
        .textAlign(TextAlign.Center)
        .backgroundColor($r('app.color.c_primary'))
        .borderRadius(13)

      Column({ space: 4 }) {
        Text(title)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))

        Text(desc)
          .fontSize(11)
          .fontColor($r('app.color.c_text_secondary'))
          .lineHeight(17)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 10 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  QuizView() {
    Column() {
    Scroll() {
      Column({ space: 14 }) {
        // 选题理由：让"为什么是这道题"可见
        Column({ space: 8 }) {
          Row() {
            Text('为什么是这道题')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_primary'))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor($r('app.color.c_primary_soft'))
              .borderRadius(6)

            Blank()

            Text('已覆盖 ' + this.coveredPoints + ' 个知识点')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
          }
          .width('100%')

          Text(this.reasonText)
            .fontSize(12)
            .fontColor($r('app.color.c_text_body'))
            .lineHeight(18)
            .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(14)
        .alignItems(HorizontalAlign.Start)

        // 题目卡
        Column({ space: 14 }) {
          Row() {
            Text(this.currentKpName)
              .fontSize(11)
              .fontColor($r('app.color.c_primary'))
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor($r('app.color.c_primary_soft'))
              .borderRadius(5)

            Blank()

            Text(this.difficultyText(this.currentDifficulty))
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
          }
          .width('100%')

          Text(this.currentStem)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))
            .lineHeight(29)
            .width('100%')

          Column({ space: 10 }) {
            ForEach(this.currentOptions, (option: string, index: number) => {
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

          if (this.answered) {
            Column({ space: 9 }) {
              Row() {
                Text(this.selectedIndex === this.currentAnswerIndex ? '回答正确' : '回答错误')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.selectedIndex === this.currentAnswerIndex
                    ? $r('app.color.c_success') : $r('app.color.c_danger'))

                Blank()

                Text((this.masteryBefore * 100).toFixed(0) + '% → ' +
                  (this.masteryAfter * 100).toFixed(0) + '%')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_primary'))
              }
              .width('100%')

              Text(this.evidenceText)
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
                .width('100%')

              Text(this.currentExplanation)
                .fontSize(13)
                .fontColor($r('app.color.c_text_body'))
                .lineHeight(20)
                .width('100%')
            }
            .width('100%')
            .padding(13)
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
      .padding({ left: 16, right: 16, top: 12, bottom: 24 })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)

    // 答完就出现的底部动作条，避免"答完还要滚下去找下一题"
    if (this.answered) {
      Column() {
        Button(this.currentIndex === PLACEMENT_ITEM_COUNT - 1 ? '查看诊断结果' : '下一题')
          .width('100%')
          .height(48)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .backgroundColor($r('app.color.c_primary'))
          .borderRadius(13)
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
  ResultView() {
    Scroll() {
      Column({ space: 16 }) {
        Column({ space: 8 }) {
          Text('你的起点画好了')
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text('接下来每一轮练习，都会按这份画像排题；答得越多，画像越准。')
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .lineHeight(19)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Column({ space: 12 }) {
          Text('诊断后的掌握度')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))
            .width('100%')

          ForEach(this.resultNames, (name: string, index: number) => {
            Column({ space: 6 }) {
              Row() {
                Text(name)
                  .fontSize(13)
                  .fontColor($r('app.color.c_steel'))
                  .layoutWeight(1)

                Text(this.deltaText(index))
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_success'))

                Text((this.resultAfter[index] * 100).toFixed(0) + '%')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_primary'))
                  .width(44)
                  .textAlign(TextAlign.End)
              }
              .width('100%')

              Progress({
                value: this.resultAfter[index] * 100,
                total: 100,
                type: ProgressType.Linear
              })
                .width('100%')
                .height(6)
                .color(this.resultColors[index])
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

        Row() {
          Text(this.correctCount + ' / ' + this.answers.length)
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_primary'))

          Text('  诊断正确率（仅供参考，不记分）')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
        }
        .width('100%')
        .padding(14)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(14)

        Button('开始今天的练习')
          .width('100%')
          .height(50)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
          .borderRadius(14)
          .onClick(() => {
            router.replaceUrl({ url: 'pages/Practice' })
          })

        Button('返回首页')
          .width('100%')
          .height(48)
          .fontSize(15)
          .fontColor($r('app.color.c_primary'))
          .backgroundColor($r('app.color.c_primary_soft'))
          .borderRadius(14)
          .onClick(() => router.back())

        Blank().height(20)
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10 })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }
}
