/**
 * 知跃 AI - 算法实验室
 *
 * 把"算法在做什么、为什么这么做、有没有效"变成可操作、可复现的页面：
 *   1. BKT 掌握度实验：手动答对/答错，实时看贝叶斯更新的轨迹
 *   2. AI 推荐决策解释：诊断排序 + 处方理由 + 每道题的入选原因
 *   3. 算法对比实验：EGS / 配额调度 / 随机基线 在同一初始状态下的模拟对比
 *   4. 实验数据报告：算法自检、题目生成报告、对比实验结论
 *   5. 算法效果速览：三组仿真实证的收敛结论（原在学习报告，属于实验内容）
 *
 * 所有实验均为离线模拟，不会修改真实学习数据。
 */

import { router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import {
  BKTState,
  getBKTStates,
  getBKTParameters,
  updateBKT
} from '../algorithms/BKTService'
import {
  ExerciseRole,
  PlanStrategy,
  PracticePlan,
  ScheduledExercise,
  WeaknessReport,
  diagnoseWeaknesses,
  planSession
} from '../algorithms/AdaptiveExerciseScheduler'
import {
  KnowledgePoint,
  KNOWLEDGE_POINTS,
  getAllKnowledgePointIds
} from '../models/KnowledgeCatalog'
import {
  EXPERIMENT_FOOTNOTE,
  EXPERIMENT_HIGHLIGHTS,
  ExperimentHighlight
} from '../models/ExperimentHighlights'
import {
  Exercise,
  getExerciseBankSize,
  getExercisesForKnowledgePoint,
  getGenerationReport
} from '../models/ExerciseBank'
import { ItemExposure } from '../models/LearningModels'
import { GenerationReport } from '../algorithms/QuestionGenerator'
import { SelfTestReport, runSelfTests } from '../algorithms/AlgorithmSelfTest'
import { buildPracticePlan } from '../services/PracticeService'
import { BottomNav } from '../components/BottomNav'

// 对比实验的规模：5 轮 × 6 题
const EXPERIMENT_ROUNDS: number = 5
const EXPERIMENT_ITEMS: number = 6
const MAX_TRAJECTORY: number = 14

interface StrategySpec {
  key: string
  name: string
  description: string
  color: ResourceColor
  planStrategy: PlanStrategy
}

interface StrategyResult {
  key: string
  name: string
  description: string
  color: ResourceColor
  before: number
  after: number
  gain: number
  accuracy: number
  questions: number
}

const STRATEGIES: StrategySpec[] = [
  {
    key: 'expected-gain',
    name: 'BKT · 期望收益调度',
    description: '按"期望掌握度增益"选题，自动补前置、控复习配额',
    color: $r('app.color.c_primary'),
    planStrategy: 'expected-gain'
  },
  {
    key: 'quota',
    name: '配额启发式',
    description: '旧策略：按优先级分配题量，不做期望收益优化',
    color: $r('app.color.c_success'),
    planStrategy: 'quota'
  },
  {
    key: 'random',
    name: '随机基线',
    description: '从全题库随机抽题，不看掌握度也不看前置',
    color: $r('app.color.c_warn'),
    planStrategy: 'quota'
  }
]

@Entry
@Component
struct AlgorithmLab {
  @State loading: boolean = true

  // 1. BKT 实验
  @State selectedKpIndex: number = 0
  @State trajectory: number[] = []
  @State kpInitialMastery: number = 0.2
  @State bktMastery: number = 0.2
  @State bktSteps: number = 0
  @State bktFeedback: string = '点击下方按钮开始模拟'

  // 2. 推荐决策解释
  @State weakReports: WeaknessReport[] = []
  @State planHeadline: string = ''
  @State planRationale: string[] = []
  @State planItems: ScheduledExercise[] = []
  @State planMinutes: number = 0

  // 3. 对比实验
  @State experimentResults: StrategyResult[] = []
  @State experimentConclusion: string = ''
  @State experimentRan: boolean = false

  // 4. 实验数据报告
  @State selfTestTotal: number = 0
  @State selfTestPassed: number = 0
  @State selfTestFailed: number = 0
  @State selfTestFailedNames: string[] = []
  @State genGenerated: number = 0
  @State genAccepted: number = 0
  @State genRejected: number = 0
  @State bankSize: number = 0
  @State reportRan: boolean = false

  private states: BKTState[] = []
  private allExercises: Exercise[] = []
  private rngSeed: number = 20261207

  aboutToAppear(): void {
    this.prepareExercises()
    this.loadLabData()
  }

  private prepareExercises(): void {
    const list: Exercise[] = []
    for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
      const pool = getExercisesForKnowledgePoint(KNOWLEDGE_POINTS[i].id)
      for (let j = 0; j < pool.length; j++) {
        list.push(pool[j])
      }
    }
    this.allExercises = list
    this.bankSize = getExerciseBankSize()
  }

  private async loadLabData(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const states = await getBKTStates(context, getAllKnowledgePointIds())
      this.states = states

      // 推荐决策：用真实的诊断与处方，解释"为什么这样排题"
      const reports = diagnoseWeaknesses(states, Date.now())
      this.weakReports = reports.slice(0, 3)

      const plan: PracticePlan = await buildPracticePlan(context)
      this.planHeadline = plan.headline
      this.planRationale = plan.rationale
      this.planItems = plan.items.slice(0, 3)
      this.planMinutes = plan.estimatedMinutes

      // BKT 实验默认选中当前最需要补的知识点
      if (reports.length > 0) {
        this.selectKnowledgePointById(reports[0].knowledgePointId)
      } else {
        this.selectKnowledgePoint(0)
      }
      this.loading = false
    } catch (err) {
      console.error('算法实验室加载失败：' + JSON.stringify(err))
      this.selectKnowledgePoint(0)
      this.loading = false
    }
  }

  private selectKnowledgePointById(id: string): void {
    for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
      if (KNOWLEDGE_POINTS[i].id === id) {
        this.selectKnowledgePoint(i)
        return
      }
    }
    this.selectKnowledgePoint(0)
  }

  private selectKnowledgePoint(index: number): void {
    this.selectedKpIndex = index
    const point = KNOWLEDGE_POINTS[index]
    let mastery = point.parameters.initialMastery
    for (let i = 0; i < this.states.length; i++) {
      if (this.states[i].knowledgePointId === point.id) {
        mastery = this.states[i].masteryProbability
      }
    }
    this.kpInitialMastery = mastery
    this.bktMastery = mastery
    this.bktSteps = 0
    this.bktFeedback = '点击下方按钮开始模拟'
    this.trajectory = [mastery]
  }

  private applyBkt(isCorrect: boolean): void {
    const point = KNOWLEDGE_POINTS[this.selectedKpIndex]
    const before = this.bktMastery
    const next = updateBKT(before, isCorrect, getBKTParameters(point.id))
    const nextTrajectory: number[] = this.trajectory.slice()
    nextTrajectory.push(next)
    if (nextTrajectory.length > MAX_TRAJECTORY) {
      nextTrajectory.shift()
    }
    this.trajectory = nextTrajectory
    this.bktMastery = next
    this.bktSteps += 1
    const delta = (next - before) * 100
    this.bktFeedback = '第 ' + this.bktSteps + ' 次模拟：' +
      (isCorrect ? '答对' : '答错') + '，掌握度 ' +
      (before * 100).toFixed(1) + '% → ' + (next * 100).toFixed(1) + '%（' +
      (delta >= 0 ? '+' : '') + delta.toFixed(1) + 'pt）'
  }

  private resetBkt(): void {
    this.bktMastery = this.kpInitialMastery
    this.bktSteps = 0
    this.bktFeedback = '已重置为初始掌握度'
    this.trajectory = [this.kpInitialMastery]
  }

  private barColor(value: number): ResourceColor {
    if (value >= 0.65) {
      return $r('app.color.c_success')
    }
    if (value >= 0.4) {
      return $r('app.color.c_warn')
    }
    return $r('app.color.c_danger')
  }

  private roleLabel(role: ExerciseRole): string {
    if (role === 'target') {
      return '针对弱项'
    }
    if (role === 'prerequisite') {
      return '补前置'
    }
    if (role === 'review') {
      return '间隔复习'
    }
    return '补充练习'
  }

  // ---------------------------------------------------------------------------
  // 对比实验：所有策略从同一份初始状态出发，使用同一套"答对概率 = 当前掌握度"
  // 的模拟作答器，只比较调度策略本身带来的差异。
  // ---------------------------------------------------------------------------
  private nextRandom(): number {
    this.rngSeed = (this.rngSeed * 1103515245 + 12345) % 2147483648
    return this.rngSeed / 2147483648
  }

  private cloneStates(source: BKTState[]): BKTState[] {
    const copy: BKTState[] = []
    for (let i = 0; i < source.length; i++) {
      const item = source[i]
      copy.push({
        knowledgePointId: item.knowledgePointId,
        masteryProbability: item.masteryProbability,
        attempts: item.attempts,
        correctCount: item.correctCount,
        updatedAt: item.updatedAt,
        halfLifeDays: item.halfLifeDays
      })
    }
    return copy
  }

  private stateMap(states: BKTState[]): Record<string, BKTState> {
    const map: Record<string, BKTState> = {}
    for (let i = 0; i < states.length; i++) {
      map[states[i].knowledgePointId] = states[i]
    }
    return map
  }

  private averageMastery(states: BKTState[]): number {
    if (states.length === 0) {
      return 0
    }
    let sum = 0
    for (let i = 0; i < states.length; i++) {
      sum += states[i].masteryProbability
    }
    return sum / states.length
  }

  private applySimulatedAnswer(
    map: Record<string, BKTState>,
    kpId: string,
    isCorrect: boolean,
    now: number
  ): void {
    const state = map[kpId]
    if (state === undefined) {
      return
    }
    state.masteryProbability = updateBKT(
      state.masteryProbability, isCorrect, getBKTParameters(kpId)
    )
    state.attempts += 1
    if (isCorrect) {
      state.correctCount += 1
    }
    state.updatedAt = now
  }

  private simulate(spec: StrategySpec, baseline: BKTState[]): StrategyResult {
    this.rngSeed = 20261207
    const states = this.cloneStates(baseline)
    const map = this.stateMap(states)
    const before = this.averageMastery(states)
    const now = Date.now()

    let questions = 0
    let correctCount = 0

    for (let round = 0; round < EXPERIMENT_ROUNDS; round++) {
      if (spec.key === 'random') {
        for (let q = 0; q < EXPERIMENT_ITEMS; q++) {
          if (this.allExercises.length === 0) {
            break
          }
          const index = Math.floor(this.nextRandom() * this.allExercises.length)
          const exercise = this.allExercises[index]
          const state = map[exercise.knowledgePointId]
          const mastery = state === undefined
            ? getBKTParameters(exercise.knowledgePointId).initialMastery
            : state.masteryProbability
          const isCorrect = this.nextRandom() < mastery
          this.applySimulatedAnswer(map, exercise.knowledgePointId, isCorrect, now)
          questions += 1
          if (isCorrect) {
            correctCount += 1
          }
        }
      } else {
        const exposures: Record<string, ItemExposure> = {}
        const plan = planSession(states, exposures, {
          itemCount: EXPERIMENT_ITEMS,
          seed: 20261207 + round,
          now: now,
          strategy: spec.planStrategy
        })
        for (let q = 0; q < plan.items.length; q++) {
          const exercise = plan.items[q].exercise
          const state = map[exercise.knowledgePointId]
          const mastery = state === undefined
            ? getBKTParameters(exercise.knowledgePointId).initialMastery
            : state.masteryProbability
          const isCorrect = this.nextRandom() < mastery
          this.applySimulatedAnswer(map, exercise.knowledgePointId, isCorrect, now)
          questions += 1
          if (isCorrect) {
            correctCount += 1
          }
        }
      }
    }

    const after = this.averageMastery(states)
    return {
      key: spec.key,
      name: spec.name,
      description: spec.description,
      color: spec.color,
      before: before,
      after: after,
      gain: after - before,
      accuracy: questions === 0 ? 0 : correctCount / questions,
      questions: questions
    }
  }

  private runExperiment(): void {
    const baseline = this.cloneStates(this.states)
    const results: StrategyResult[] = []
    for (let i = 0; i < STRATEGIES.length; i++) {
      results.push(this.simulate(STRATEGIES[i], baseline))
    }
    this.experimentResults = results
    this.experimentRan = true

    // 结论：EGS 相比随机基线的平均掌握度增益
    let egs: StrategyResult | undefined = undefined
    let random: StrategyResult | undefined = undefined
    for (let i = 0; i < results.length; i++) {
      if (results[i].key === 'expected-gain') {
        egs = results[i]
      }
      if (results[i].key === 'random') {
        random = results[i]
      }
    }
    if (egs !== undefined && random !== undefined) {
      const diff = (egs.gain - random.gain) * 100
      this.experimentConclusion = '在 ' + EXPERIMENT_ROUNDS + ' 轮 × ' +
        EXPERIMENT_ITEMS + ' 题的模拟中，期望收益调度比随机基线多提升 ' +
        (diff >= 0 ? '+' : '') + diff.toFixed(2) + 'pt 平均掌握度。'
    } else {
      this.experimentConclusion = '实验完成。'
    }
  }

  private runReport(): void {
    const report: SelfTestReport = runSelfTests()
    this.selfTestTotal = report.total
    this.selfTestPassed = report.passed
    this.selfTestFailed = report.failed
    const failedNames: string[] = []
    for (let i = 0; i < report.results.length; i++) {
      if (!report.results[i].passed) {
        failedNames.push(report.results[i].name)
      }
    }
    this.selfTestFailedNames = failedNames

    const generation: GenerationReport = getGenerationReport()
    this.genGenerated = generation.generated
    this.genAccepted = generation.accepted
    this.genRejected = generation.rejected
    this.bankSize = getExerciseBankSize()
    this.reportRan = true
  }

  private formatPercent(value: number): string {
    return (value * 100).toFixed(1) + '%'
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
      // 顶部导航
      Row() {
        Text('‹')
          .fontSize(32)
          .fontColor($r('app.color.c_text_primary'))
          .width(40)
          .onClick(() => router.back())

        Column() {
          Text('算法实验室')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text('离线实验 · 不修改真实学习数据')
            .margin({ bottom: 2 })

          Text('这一页给好奇的人：用可复现实验说明推荐确实有效，你照常用首页就行。')
            .fontSize(11)
            .fontColor($r('app.color.c_text_muted'))
            .lineHeight(16)
            .width('100%')
            .margin({ bottom: 2 })

            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 18, top: 14, bottom: 10 })

      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(44)
            .height(44)
            .color($r('app.color.c_primary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 16 }) {
            // ---------------- 1. BKT 掌握度实验 ----------------
            Column({ space: 12 }) {
              Text('① BKT 掌握度变化可视化')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              Text('选择知识点，手动模拟"答对 / 答错"，观察贝叶斯更新的轨迹。')
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
                .width('100%')

              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                ForEach(KNOWLEDGE_POINTS, (point: KnowledgePoint, index: number) => {
                  Text(point.shortName)
                    .fontSize(12)
                    .fontColor(this.selectedKpIndex === index ? $r('app.color.c_card') : $r('app.color.c_steel'))
                    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                    .backgroundColor(this.selectedKpIndex === index ? $r('app.color.c_primary') : $r('app.color.c_chip'))
                    .borderRadius(14)
                    .margin({ right: 8, bottom: 8 })
                    .onClick(() => {
                      this.selectKnowledgePoint(index)
                    })
                }, (point: KnowledgePoint, index: number) => point.id + index)
              }
              .width('100%')

              Row() {
                Text(KNOWLEDGE_POINTS[this.selectedKpIndex].name)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_steel'))

                Blank()

                Text(this.formatPercent(this.bktMastery))
                  .fontSize(22)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.barColor(this.bktMastery))
              }
              .width('100%')

              // 掌握度轨迹（纯 Compose 柱状图，避免 Canvas 依赖）
              Row({ space: 3 }) {
                ForEach(this.trajectory, (value: number, index: number) => {
                  Column() {
                    Column()
                      .width('100%')
                      .height(Math.max(6, value * 110))
                      .backgroundColor(this.barColor(value))
                      .borderRadius(4)
                  }
                  .height(120)
                  .layoutWeight(1)
                  .justifyContent(FlexAlign.End)
                }, (value: number, index: number) => index + '-' + value.toFixed(4))
              }
              .width('100%')
              .height(120)
              .alignItems(VerticalAlign.Bottom)
              .padding({ top: 8 })

              Text('初始 ' + this.formatPercent(this.kpInitialMastery) +
                ' · 已模拟 ' + this.bktSteps + ' 题')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
                .width('100%')

              Text(this.bktFeedback)
                .fontSize(11)
                .fontColor($r('app.color.c_primary'))
                .width('100%')

              Row({ space: 10 }) {
                Button('答对')
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .backgroundColor($r('app.color.c_success'))
                  .borderRadius(12)
                  .onClick(() => {
                    this.applyBkt(true)
                  })

                Button('答错')
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_danger'))
                  .backgroundColor($r('app.color.c_danger_border'))
                  .borderRadius(12)
                  .onClick(() => {
                    this.applyBkt(false)
                  })

                Button('重置')
                  .width(80)
                  .height(42)
                  .fontSize(14)
                  .fontColor($r('app.color.c_text_body'))
                  .backgroundColor($r('app.color.c_chip'))
                  .borderRadius(12)
                  .onClick(() => {
                    this.resetBkt()
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })

            // ---------------- 2. AI 推荐决策解释 ----------------
            Column({ space: 12 }) {
              Text('② AI 推荐决策解释')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              Text('诊断先算"缺口 × 置信 × 就绪度"，再由调度器给出处方与选题理由。')
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
                .width('100%')

              ForEach(this.weakReports, (report: WeaknessReport, index: number) => {
                Column({ space: 6 }) {
                  Row() {
                    Text((index + 1) + '. ' + report.name)
                      .fontSize(14)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.c_text_primary'))

                    Blank()

                    Text('优先级 ' + report.priority.toFixed(3))
                      .fontSize(11)
                      .fontColor($r('app.color.c_primary'))
                  }
                  .width('100%')

                  Row({ space: 12 }) {
                    Text('掌握度 ' + (report.mastery * 100).toFixed(0) + '%')
                      .fontSize(11)
                      .fontColor($r('app.color.c_text_secondary'))

                    Text('缺口 ' + (report.gap * 100).toFixed(0) + 'pt')
                      .fontSize(11)
                      .fontColor($r('app.color.c_warn'))

                    Text('就绪度 ' + report.readiness.toFixed(2))
                      .fontSize(11)
                      .fontColor($r('app.color.c_text_secondary'))
                  }
                  .width('100%')

                  Text(report.reason)
                    .fontSize(11)
                    .fontColor($r('app.color.c_text_secondary'))
                    .lineHeight(17)
                    .width('100%')
                }
                .width('100%')
                .padding(12)
                .backgroundColor($r('app.color.c_surface_soft'))
                .borderRadius(10)
              }, (report: WeaknessReport) => report.knowledgePointId)

              Column({ space: 6 }) {
                Text('本轮处方：' + this.planHeadline)
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_primary'))
                  .width('100%')

                Text('预计用时 ' + this.planMinutes + ' 分钟')
                  .fontSize(11)
                  .fontColor($r('app.color.c_text_muted'))
                  .width('100%')

                ForEach(this.planRationale, (line: string, index: number) => {
                  Row() {
                    Text('·')
                      .fontSize(13)
                      .fontColor($r('app.color.c_text_muted'))
                      .margin({ right: 6 })

                    Text(line)
                      .fontSize(11)
                      .fontColor($r('app.color.c_text_body'))
                      .lineHeight(17)
                      .layoutWeight(1)
                  }
                  .width('100%')
                }, (line: string, index: number) => index + '-' + line)
              }
              .width('100%')
              .padding(12)
              .backgroundColor($r('app.color.c_primary_soft'))
              .borderRadius(10)
              .alignItems(HorizontalAlign.Start)

              Text('前 3 道题的入选理由')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_steel'))
                .width('100%')

              ForEach(this.planItems, (item: ScheduledExercise, index: number) => {
                Column({ space: 4 }) {
                  Row() {
                    Text(this.roleLabel(item.role))
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.c_primary'))
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor($r('app.color.c_primary_soft'))
                      .borderRadius(4)

                    Blank()

                    Text('难度 ' + item.exercise.difficulty)
                      .fontSize(10)
                      .fontColor($r('app.color.c_text_muted'))
                  }
                  .width('100%')

                  Text(item.exercise.stem)
                    .fontSize(12)
                    .fontColor($r('app.color.c_steel'))
                    .width('100%')

                  Text(item.reason)
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_muted'))
                    .lineHeight(15)
                    .width('100%')
                }
                .width('100%')
                .padding(10)
                .backgroundColor($r('app.color.c_surface_soft'))
                .borderRadius(8)
              }, (item: ScheduledExercise) => item.exercise.id)
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })

            // ---------------- 3. 算法对比实验 ----------------
            Column({ space: 12 }) {
              Text('③ 算法对比实验')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              Text('同一初始掌握度下模拟 ' + EXPERIMENT_ROUNDS + ' 轮 × ' +
                EXPERIMENT_ITEMS + ' 题，比较不同调度策略的平均掌握度增益。')
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
                .width('100%')

              Button(this.experimentRan ? '重新运行对比实验' : '运行对比实验')
                .width('100%')
                .height(44)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .backgroundColor($r('app.color.c_primary'))
                .borderRadius(12)
                .onClick(() => {
                  this.runExperiment()
                })

              if (this.experimentRan) {
                ForEach(this.experimentResults, (result: StrategyResult) => {
                  Column({ space: 7 }) {
                    Row() {
                      Text(result.name)
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(result.color)

                      Blank()

                      Text((result.gain >= 0 ? '+' : '') +
                        (result.gain * 100).toFixed(2) + 'pt')
                        .fontSize(15)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(result.color)
                    }
                    .width('100%')

                    Text(result.description)
                      .fontSize(10)
                      .fontColor($r('app.color.c_text_muted'))
                      .width('100%')

                    Row() {
                      Progress({
                        value: result.after * 100,
                        total: 100,
                        type: ProgressType.Linear
                      })
                        .layoutWeight(1)
                        .height(7)
                        .color(result.color)
                        .backgroundColor($r('app.color.c_border'))

                      Text((result.before * 100).toFixed(0) + '% → ' +
                        (result.after * 100).toFixed(0) + '%')
                        .fontSize(11)
                        .fontColor($r('app.color.c_text_secondary'))
                        .margin({ left: 8 })
                    }
                    .width('100%')

                    Text('正确率 ' + (result.accuracy * 100).toFixed(0) +
                      '% · 作答 ' + result.questions + ' 题')
                      .fontSize(10)
                      .fontColor($r('app.color.c_text_muted'))
                      .width('100%')
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor($r('app.color.c_surface_soft'))
                  .borderRadius(10)
                  .alignItems(HorizontalAlign.Start)
                }, (result: StrategyResult) => result.key)

                Text(this.experimentConclusion)
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_success'))
                  .lineHeight(18)
                  .width('100%')
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })

            // ---------------- 4. 实验数据报告 ----------------
            Column({ space: 12 }) {
              Text('④ 实验数据报告')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              Text('算法自检覆盖 BKT 数学、诊断、调度、遗忘、题生成等断言。')
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
                .width('100%')

              Row({ space: 10 }) {
                Column() {
                  Text(this.reportRan ? this.selfTestTotal.toString() : '--')
                    .fontSize(22)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_primary'))

                  Text('自检项')
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_secondary'))
                    .margin({ top: 4 })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Center)

                Column() {
                  Text(this.reportRan ? this.selfTestPassed.toString() : '--')
                    .fontSize(22)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_success'))

                  Text('通过')
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_secondary'))
                    .margin({ top: 4 })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Center)

                Column() {
                  Text(this.reportRan ? this.selfTestFailed.toString() : '--')
                    .fontSize(22)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_danger'))

                  Text('失败')
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_secondary'))
                    .margin({ top: 4 })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Center)
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .backgroundColor($r('app.color.c_surface_soft'))
              .borderRadius(10)

              if (this.selfTestFailedNames.length > 0) {
                ForEach(this.selfTestFailedNames, (name: string, index: number) => {
                  Text('✗ ' + name)
                    .fontSize(11)
                    .fontColor($r('app.color.c_danger'))
                    .width('100%')
                }, (name: string, index: number) => index + '-' + name)
              }

              Row() {
                Text('题目生成：生成 ' + this.genGenerated + ' / 通过 ' +
                  this.genAccepted + ' / 拒绝 ' + this.genRejected +
                  ' · 题库 ' + this.bankSize + ' 道')
                  .fontSize(11)
                  .fontColor($r('app.color.c_text_body'))
                  .layoutWeight(1)
              }
              .width('100%')

              Button(this.reportRan ? '重新运行算法自检' : '运行算法自检')
                .width('100%')
                .height(44)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))
                .backgroundColor($r('app.color.c_primary_soft'))
                .borderRadius(12)
                .onClick(() => {
                  this.runReport()
                })

              Text('说明：对比实验使用"答对概率 = 当前掌握度"的模拟作答器，' +
                '随机种子固定，结果可复现；自检只读取题库与纯函数，不会写入真实数据。')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
                .lineHeight(16)
                .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })

            this.ExperimentSummaryCard()

            Blank().height(20)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }

      BottomNav({ active: '报告' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }
  /**
   * ⑤ 算法效果速览
   *
   * 数据来自 tools/sim 的可复现实验脚本（仿真实验，不是真人实验），
   * 结论只说明"算法相对基线有没有用"，不掺任何个人数据。
   */
  @Builder
  ExperimentSummaryCard() {
    Column({ space: 12 }) {
      Row() {
        Text('⑤ 算法效果速览')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))

        Blank()

        Text('可复现')
          .fontSize(10)
          .fontColor($r('app.color.c_success'))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor($r('app.color.c_success_soft'))
          .borderRadius(5)
      }
      .width('100%')

      ForEach(EXPERIMENT_HIGHLIGHTS, (item: ExperimentHighlight) => {
        Column({ space: 5 }) {
          Row() {
            Text(item.title)
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_steel'))

            Blank()

            Text(item.delta)
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_success'))
          }
          .width('100%')

          Row() {
            Text(item.baseline)
              .fontSize(12)
              .fontColor($r('app.color.c_text_secondary'))

            Text(' → ')
              .fontSize(12)
              .fontColor($r('app.color.c_text_muted'))

            Text(item.result)
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_primary'))
          }
          .width('100%')

          Text(item.detail)
            .fontSize(10)
            .fontColor($r('app.color.c_text_muted'))
            .lineHeight(15)
            .width('100%')
        }
        .width('100%')
        .padding(12)
        .backgroundColor($r('app.color.c_surface_soft'))
        .borderRadius(10)
        .alignItems(HorizontalAlign.Start)
      }, (item: ExperimentHighlight) => item.id)

      Text(EXPERIMENT_FOOTNOTE)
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
}

