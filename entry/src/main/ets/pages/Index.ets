import { promptAction, router } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { VOCAB_PREFS_NAME, VOCAB_DONE_DATE_KEY, getTodayString } from '../models/VocabularyData';
import {
  getAllKnowledgePointIds,
  getKnowledgePointIdsByGoal,
  getKnowledgePointName,
  LEARNING_GOALS,
  LearningGoalOption
} from '../models/KnowledgeCatalog';
import { loadLearningGoal, saveLearningGoal } from '../services/GoalService';
import { BKTState, getBKTStates } from '../algorithms/BKTService';
import { WeaknessReport, diagnoseWeaknesses } from '../algorithms/AdaptiveExerciseScheduler';
import { buildWeeklyPlan, WeeklyDayPlan } from '../algorithms/WeeklyPlanner';
import {buildPracticePlan,isPracticeDoneToday,requestPracticeMode, getWrongCount } from '../services/PracticeService';
import { isPlacementDone } from '../services/PlacementService';
import { ScheduledExercise } from '../algorithms/AdaptiveExerciseScheduler';
import { WidgetSync } from '../services/WidgetSync';
import {
  getStartupResult,
  startDataInitialization,
  StartupResult,
  waitForDataReady
} from '../services/StartupCoordinator';
import { sidePaddingForWidth } from '../common/Breakpoints';
import { BottomNav } from '../components/BottomNav'
import { OnboardingGuide } from '../components/Onboarding'
import { buildReviewPlan } from '../services/PracticeService'
import { notifyDueReview } from '../common/ReviewNotifier'
import { loadRawAnswerEvents } from '../services/AnswerSubmissionService'
import { getLearningEventsByDate } from '../services/LearningDataService'
import { isOnboardingDoneSync, markOnboardingDone } from '../services/OnboardingService'
import { LearningReport } from './LearningReport'
import { LearningHub } from './LearningHub'
import { Tutor } from './Tutor'
import { Profile } from './Profile'
import { getLearningStreak } from '../services/LearningDataService'

// 打开后会在控制台打印算法自检结果，正式演示可关闭
const DEBUG_SELF_TEST: boolean = false;

@Entry
@Component
struct Index {
  // 今日三个任务的完成状态：与学习中心共用同一份，练习回来两边一起变
  @StorageLink('todayTaskDone') taskDone: boolean[] = [false, false, false]

  // 五个主模块共用同一页面：Tab 状态放在 AppStorage，二级页面也能直接切回来
  @StorageLink('activeTab') currentTab: string = '首页'

  @State streakDays: number = 0
  @State weakestKnowledge: string = '计算中…'
  @State weakestMastery: number = 0.2
  @State weakestAdvice: string = '正在读取你的知识画像'
  @State planHeadline: string = ''
  @State planItemCount: number = 0
  // 错题数：与"我的"、学习中心共用同一份
  @StorageLink('wrongCount') wrongCount: number = 0
  // P1-02 学习目标：直接决定处方怎么排题，所以提到首页处方卡上
  // 与"我的"页共用的学习目标：一处改动，另一处立即同步
  @StorageLink('learningGoal') learningGoal: string = 'cet4'
  // 在"我的"页换目标时，靠这个计数把首页的诊断入口拉回来
  @StorageLink('goalChanged') @Watch('onGoalChanged') goalChanged: number = 0
  // 首次进入的新手引导；设置页可以重新打开
  @StorageLink('showOnboarding') showOnboarding: boolean = false
  // 每日目标（题数）与今日进度：项数看“做没做”，题数看“做了多少”
  @StorageLink('dailyGoal') dailyGoal: number = 20
  private dailyGoalLoaded: boolean = false
  @State todayAnswered: number = 0
  @State studyMinutes: number = 0
  @State dueReviewCount: number = 0
  @State planKp1Name: string = ''
  @State planKp2Name: string = ''
  @State planKp1Id: string = ''
  @State planKp2Id: string = ''
  private onboardingChecked: boolean = false
  @State showGoalSheet: boolean = false
  @State planMinutes: number = 0
  // 首页展示 AI 实际选出的前两道推荐题
  @State recommendedItems: ScheduledExercise[] = []
  @State practiceDoneToday: boolean = false
  @State placementDone: boolean = true
  // P1-02：启动数据屏障的提示（迁移失败/降级/待恢复）
  @State startupNotice: string = ''
  @State startupFailed: boolean = false
  // P1-06：窗口宽度（平板/横屏时收敛内容宽度，避免把手机布局拉宽）
  @State windowWidth: number = 360

  async aboutToAppear(): Promise<void> {
    this.streakDays = await getLearningStreak(getContext(this) as common.UIAbilityContext)
    this.checkOnboarding()
    if (DEBUG_SELF_TEST) {
      import('../algorithms/AlgorithmSelfTest').then((module: ESObject) => {
        const run: () => void = module.runSelfTests as () => void
        run()
      }).catch((err: BusinessError) => {
        console.error('自检模块加载失败：' + err.message)
      })
    }
  }

  // Tab 视图内按返回：先回首页，在首页再按才退到桌面
  onBackPress(): boolean {
    if (this.currentTab !== '首页') {
      this.currentTab = '首页'
      return true
    }
    return false
  }

  onPageShow(): void {
    this.refreshAll()
    // 服务卡片：回前台时刷新一次，保证桌面与 App 看到同一份处方
    WidgetSync.refresh(getContext(this) as common.UIAbilityContext).catch((err: Error) => {
      console.error('刷新服务卡片失败：' + err.message)
    })
  }

  /**
   * P1-02：先等启动数据屏障（迁移/续传/体检）完成，再读首页数据。
   * 失败或降级时给出明确提示，绝不让页面把"还没初始化"显示成"零进度"。
   */
  private async refreshAll(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      if (getStartupResult().status === 'idle') {
        startDataInitialization(context)
      }
      const startup: StartupResult = await waitForDataReady()
      if (startup.status === 'failed') {
        this.startupNotice = startup.message
        this.startupFailed = true
      } else if (startup.status === 'degraded') {
        this.startupNotice = startup.message
        this.startupFailed = false
      } else {
        this.startupNotice = ''
        this.startupFailed = false
      }
    } catch (err) {
      console.error('等待数据初始化失败：' + JSON.stringify(err))
    }
    await this.loadDailyProgress()
    // 顺序有讲究：目标必须先读，今日计划与处方都按"当前目标范围"算，
    // 否则首屏会拿上一次的目标出结论（切目标后不刷新也是这个原因）
    await this.loadLearningGoalState()
    await this.loadTodayPlan()
    await this.refreshTaskStatus()
    this.streakDays = await getLearningStreak(getContext(this) as common.UIAbilityContext)
    await this.loadRecommendation()
    await this.loadWrongCount()
    // 通知常驻的报告页/我的页：数据变了，该重算了
    AppStorage.setOrCreate('dataDirty', Date.now())
  }

  // 今日任务由“本周计划”驱动：取今天排到的知识点，最多两个，剩下的位置留给 AI 综合练习
  // 到期复习提醒：一天一条，用户可在设置里关掉
  private async maybeNotifyDueReview(): Promise<void> {
    if (this.dueReviewCount <= 0) {
      return
    }
    try {
      const context = getContext(this) as common.UIAbilityContext
      const sent = await notifyDueReview(context, this.dueReviewCount)
      if (sent) {
        console.info('到期复习通知已发送：' + this.dueReviewCount)
      }
    } catch (err) {
      console.error('到期复习通知失败：' + JSON.stringify(err))
    }
  }

  private async loadTodayPlan(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      // 处方只在当前目标范围内挑最弱：否则会推荐一个目标外、练题时根本排不到的点
      const ids: string[] = getKnowledgePointIdsByGoal(this.learningGoal)
      const states: BKTState[] = await getBKTStates(context, ids)
      const allReports = diagnoseWeaknesses(states, Date.now())
      // diagnoseWeaknesses 内部会遍历全部知识点、缺的用先验补位，
      // 所以即使只传目标内的 states，结果仍含目标外条目——这里按范围再收一次
      const reports: WeaknessReport[] = []
      for (let i = 0; i < allReports.length; i++) {
        if (ids.indexOf(allReports[i].knowledgePointId) >= 0) {
          reports.push(allReports[i])
        }
      }
      const plan = buildWeeklyPlan(reports, (new Date().getDay() + 6) % 7)
      let today: WeeklyDayPlan | null = null
      for (let i = 0; i < plan.days.length; i++) {
        if (plan.days[i].isToday) {
          today = plan.days[i]
        }
      }
      if (today !== null && today.knowledgePointIds.length > 0) {
        this.planKp1Id = today.knowledgePointIds[0]
        this.planKp1Name = today.names[0]
        if (today.knowledgePointIds.length > 1) {
          this.planKp2Id = today.knowledgePointIds[1]
          this.planKp2Name = today.names[1]
        }
      }
    } catch (err) {
      console.error('读取今日计划失败：' + JSON.stringify(err))
    }
  }

  private startPlannedPoint(kpId: string): void {
    if (kpId.length === 0) {
      this.openGrammar()
      return
    }
    requestPracticeMode('target:' + kpId)
    router.pushUrl({ url: 'pages/Practice' })
  }

  private async loadDailyProgress(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const todayEvents = await getLearningEventsByDate(context, getTodayString())
      let answeredToday = 0
      for (let i = 0; i < todayEvents.length; i++) {
        const t = todayEvents[i].eventType
        if (t === 'grammar' || t === 'exercise') {
          answeredToday++
        }
      }
      this.todayAnswered = answeredToday
      const rawEvents = await loadRawAnswerEvents(context)
      let minutes = 0
      for (let i = 0; i < rawEvents.length; i++) {
        // 单题最多计 2 分钟，避免挂机把学习时长算爆
        minutes += Math.min(rawEvents[i].durationMs, 120000)
      }
      this.studyMinutes = Math.round(minutes / 60000)
      if (!this.dailyGoalLoaded) {
        const store = await preferences.getPreferences(context, 'learning_prefs')
        const savedGoal = await store.get('daily_goal', 20)
        this.dailyGoal = savedGoal as number
        this.dailyGoalLoaded = true
      }
      // 到期复习提醒：只读排计划，不改任何状态
      const reviewPlan = await buildReviewPlan(context, 6)
      this.dueReviewCount = reviewPlan.items.length
    await this.maybeNotifyDueReview()
    } catch (err) {
      console.error('计算每日进度失败：' + JSON.stringify(err))
    }
  }

  private async loadLearningGoalState(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      this.learningGoal = await loadLearningGoal(context)
    } catch (err) {
      console.error('读取学习目标失败：' + JSON.stringify(err))
    }
  }

  private weakestLabel(): string {
    const name = this.weakestKnowledge
    if (name === '' || name === '计算中…' || name === '尚未诊断') {
      return '薄弱点'
    }
    return name
  }

  private goalLabel(): string {
    for (let i = 0; i < LEARNING_GOALS.length; i++) {
      if (LEARNING_GOALS[i].id === this.learningGoal) {
        return LEARNING_GOALS[i].label
      }
    }
    return '不限'
  }

  private goalDescription(): string {
    for (let i = 0; i < LEARNING_GOALS.length; i++) {
      if (LEARNING_GOALS[i].id === this.learningGoal) {
        return LEARNING_GOALS[i].description
      }
    }
    return ''
  }

  // 切换目标：只影响之后练什么，不改动已有掌握度
  private async applyGoal(goal: string): Promise<void> {
    if (this.learningGoal === goal) {
      this.showGoalSheet = false
      return
    }
    try {
      const context = getContext(this) as common.UIAbilityContext
      await saveLearningGoal(context, goal)
      this.learningGoal = goal
      this.showGoalSheet = false
      // 目标只改"练什么"，不废掉已测出来的掌握度：诊断结果跨目标依然有效。
      // 想重测起点，走 设置 → 重新做诊断。
      promptAction.showToast({ message: '已切换到「' + this.goalLabel() + '」，之后按新范围排题' })
      await this.refreshAll()
    } catch (err) {
      promptAction.showToast({ message: '保存学习目标失败' })
    }
  }

  // 目标在"我的"页被改：这里统一重算，避免两处入口给出不同结论
  private onGoalChanged(): void {
    this.refreshAll()
  }

  private async loadWrongCount(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      this.wrongCount = await getWrongCount(context)
    } catch (err) {
      console.error('读取错题数量失败：' + JSON.stringify(err))
      this.wrongCount = 0
    }
  }

  private async refreshTaskStatus(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const store = await preferences.getPreferences(context, VOCAB_PREFS_NAME)
      const today = getTodayString()

      const vocabDate = await store.get(VOCAB_DONE_DATE_KEY, '')
      const grammarDate = await store.get('grammar_done_date', '')
      const practiceDone = await isPracticeDoneToday(context)

      this.practiceDoneToday = practiceDone
      this.taskDone = [
        (vocabDate as string) === today,
        (grammarDate as string) === today,
        practiceDone
      ]
    } catch (err) {
      const error = err as BusinessError
      console.error('读取今日任务状态失败: ' + error.message)
    }
  }

  /**
   * 首页推荐 = 调度器的诊断结果 + 已排好的题单摘要。
   * 这样首页说的和练习页排的是同一份东西，不会"首页推荐A、练习却是B"。
   */
  private async loadRecommendation(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const placed = await isPlacementDone(context)
      this.placementDone = placed

      // 没做过诊断：不要拿先验值冒充"你最薄弱"
      if (!placed) {
        this.planHeadline = '先做 6 题诊断，生成你的起点'
        this.planItemCount = 6
        this.planMinutes = 2
        this.weakestKnowledge = '尚未诊断'
        this.weakestMastery = 0
        this.weakestAdvice = '6 道自适应题定位起点，之后每一轮都按你的真实掌握度排题（BKT 智能调度）。'
        this.recommendedItems = []
        return
      }

      // 处方只在当前目标范围内挑最弱：否则会推荐一个目标外、练题时根本排不到的点
      const ids: string[] = getKnowledgePointIdsByGoal(this.learningGoal)
      const states: BKTState[] = await getBKTStates(context, ids)
      const allReports: WeaknessReport[] = diagnoseWeaknesses(states, Date.now())
      const reports: WeaknessReport[] = []
      for (let i = 0; i < allReports.length; i++) {
        if (ids.indexOf(allReports[i].knowledgePointId) >= 0) {
          reports.push(allReports[i])
        }
      }

      if (reports.length > 0) {
        this.weakestKnowledge = reports[0].name
        this.weakestMastery = reports[0].mastery
        this.weakestAdvice = reports[0].reason
      }

      const plan = await buildPracticePlan(context)
      this.planHeadline = plan.headline
      this.planItemCount = plan.items.length
      this.planMinutes = plan.estimatedMinutes

      // 提取算法真正选出的前两道题
      const previewItems: ScheduledExercise[] = []

      for (let i = 0; i < plan.items.length && i < 2; i++) {
        previewItems.push(plan.items[i])
      }

      this.recommendedItems = previewItems
    } catch (err) {
      console.error('首页推荐计算失败：' + JSON.stringify(err))
    }
  }

  private openVocabulary(): void {
    router.pushUrl({ url: 'pages/Vocabulary' }, (err: BusinessError) => {
      if (err) {
        console.error('Open vocabulary page failed: ' + err.code + ' ' + err.message)
        promptAction.showToast({ message: '打开词汇页面失败：' + err.message })
      }
    })
  }

  // 语法专项不再单独维护一套答题页：复用 AI 练习的处方/证据/错题闭环，
  // 只是把排题范围收窄到语法知识点。未做诊断时先去诊断，否则高阶语法点
  // 会被前置卡住，题单会退化成"只补动词基础"。
  private openGrammar(): void {
    if (!this.placementDone) {
      this.openPlacement()
      return
    }
    requestPracticeMode('grammar')
    router.pushUrl({ url: 'pages/Practice' })
  }

  private openPlacement(): void {
    router.pushUrl({ url: 'pages/Placement' })
  }

  private openPractice(): void {
    router.pushUrl({ url: 'pages/Practice' })
  }

  private openTutor(): void {
    AppStorage.setOrCreate('activeTab', '导师')
  }


  private openLearningHub(): void {
    AppStorage.setOrCreate('activeTab', '学习')
  }

  // 状态卡「开始」：直接进入今天第一个未完成的任务
  private startTodayLearning(): void {
    if (!this.taskDone[0]) {
      this.openVocabulary()
      return
    }
    if (!this.taskDone[1]) {
      this.openGrammar()
      return
    }
    this.openPractice()
  }

  private openLearningReport(): void {
    AppStorage.setOrCreate('activeTab', '报告')
  }

  private openProfile(): void {
    AppStorage.setOrCreate('activeTab', '我的')
  }

  getCompletedCount(): number {
    let count = 0
    for (let i = 0; i < this.taskDone.length; i++) {
      if (this.taskDone[i]) {
        count++
      }
    }
    return count
  }

  // AI 练习的任务描述必须在这里读状态：
  // @Builder 的参数按值传递，直接传拼接好的字符串不会随题单变化刷新。
  private aiTaskDescription(): string {
    if (!this.placementDone) {
      return '6 道诊断题 · 先认识你'
    }
    if (this.planItemCount <= 0) {
      return '正在生成今日题单…'
    }
    return this.planItemCount + ' 道定制题 · 按弱项排题'
  }

  private sidePadding(): number {
    return sidePaddingForWidth(this.windowWidth, 18)
  }

  // 首次进入才弹引导；设置页把 showOnboarding 置 true 时也复用这里
  private checkOnboarding(): void {
    if (this.onboardingChecked) {
      return
    }
    this.onboardingChecked = true
    const context = getContext(this) as common.UIAbilityContext
    this.showOnboarding = !isOnboardingDoneSync(context)
  }

  private async finishOnboarding(): Promise<void> {
    this.showOnboarding = false
    try {
      await markOnboardingDone(getContext(this) as common.UIAbilityContext)
    } catch (err) {
      console.error('记录引导状态失败：' + JSON.stringify(err))
    }
  }

  build() {
    Stack() {
    Column() {
      if (this.currentTab === '首页') {

      // 顶部：品牌 + 连续天数。首屏优先给任务，不再用两行品牌占位
      Row() {
        Text('知跃学习')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))

        Blank()

        Row({ space: 4 }) {
          Text(this.streakDays > 0 ? '🔥' : '○')
            .fontSize(11)

          Text(this.streakDays > 0 ? '连续 ' + this.streakDays + ' 天' : '今天还没练')
            .fontSize(11)
            .fontColor(this.streakDays > 0 ? $r('app.color.c_warn_deep') : $r('app.color.c_text_secondary'))
        }
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .backgroundColor(this.streakDays > 0 ? $r('app.color.c_warn_tint') : $r('app.color.c_chip'))
        .borderRadius(12)
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 10, bottom: 6 })
      .linearGradient({
        angle: 180,
        colors: [[$r('app.color.c_hero_from'), 0], [$r('app.color.c_hero_to'), 1]]
      })

      // P1-02：启动数据屏障提示。失败必须显式提示，不能显示成"零进度"
      if (this.startupNotice.length > 0) {
        Row({ space: 6 }) {
          Text(this.startupFailed ? '⚠' : 'ⓘ')
            .fontSize(12)
            .fontColor(this.startupFailed ? $r('app.color.c_danger_deep') : $r('app.color.c_warn_deep'))

          Text(this.startupNotice)
            .fontSize(11)
            .fontColor(this.startupFailed ? $r('app.color.c_danger_deep') : $r('app.color.c_warn_deep'))
            .lineHeight(16)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 6, bottom: 6 })
        .backgroundColor(this.startupFailed ? $r('app.color.c_danger_soft') : $r('app.color.c_warn_soft'))
      }


      // 可滚动内容
      Scroll() {
        Column() {

          // 今日进度与今日任务合成一张卡：上面看进度，下面直接进任务
          Column() {
            Row() {
              Column() {
                Text('今日任务完成')
                  .fontSize(11)
                  .fontColor($r('app.color.c_text_secondary'))

                Row({ space: 8 }) {
                  Text(this.getCompletedCount() + ' / 3')
                    .fontSize(22)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_text_strong'))

                  Text(this.getCompletedCount() === 3
                    ? '全部完成'
                    : '还差 ' + (3 - this.getCompletedCount()) + ' 项')
                    .fontSize(11)
                    .fontColor(this.getCompletedCount() === 3
                      ? $r('app.color.c_success') : $r('app.color.c_text_muted'))
                }
                .margin({ top: 2 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text(this.getCompletedCount() === 3 ? '再练一组' : '开始')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_on_primary'))
                .padding({ left: 18, right: 18, top: 8, bottom: 8 })
                .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
                .borderRadius(16)
                .onClick(() => {
                  this.startTodayLearning()
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            }
            .width('100%')

            Row() {
              Row()
                .height(6)
                .borderRadius(8)
                .width((this.getCompletedCount() / 3 * 100) + '%')
                .linearGradient({
                  angle: 90,
                  colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]]
                })
                .animation({ duration: 480, curve: Curve.EaseOut })
            }
            .width('100%')
            .height(6)
            .borderRadius(8)
            .backgroundColor($r('app.color.c_progress_bg'))
            .margin({ top: 12 })

            // 每日目标：与“完成 3 项”互补，项数看任务，题数看投入
            Row() {
              Text('今日已答 ' + this.todayAnswered + ' 题')
                .fontSize(11)
                .fontColor($r('app.color.c_text_secondary'))

              Blank()

              Text(this.todayAnswered >= this.dailyGoal
                ? '已达成今日目标 ' + this.dailyGoal + ' 题'
                : '目标 ' + this.dailyGoal + ' 题 · 还差 ' + (this.dailyGoal - this.todayAnswered) + ' 题')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.todayAnswered >= this.dailyGoal ? $r('app.color.c_success') : $r('app.color.c_text_muted'))
            }
            .width('100%')
            .margin({ top: 10 })

            Divider()
              .color($r('app.color.c_divider'))
              .margin({ top: 10, bottom: 2 })

            this.PlannedTaskRow(0, 'A', '词汇学习', '6 本词书可选 · 每本 20~30 词',
              $r('app.color.c_primary_soft'), $r('app.color.c_primary'))
            this.PlannedTaskRow(1, 'G', '语法专项训练', '练最弱的「' + this.weakestLabel() + '」· 5 题含解析',
              $r('app.color.c_success_soft'), $r('app.color.c_success'))
            this.TodayTaskRow('AI', 'AI 智能练习', this.planItemCount + ' 道定制题 · 按弱项排题',
              $r('app.color.c_warn_tint'), $r('app.color.c_warn'), 2)

            Row() {
              Text('共 3 项')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))

              Blank()

              Text('本周计划 ›')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.c_primary'))
                .padding({ top: 8, bottom: 2 })
                .onClick(() => {
                  router.pushUrl({ url: 'pages/WeeklyPlan' })
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            }
            .width('100%')
            .margin({ top: 6 })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 10 })
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)
          .shadow({ radius: 16, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 6 })
          .margin({ bottom: 2 })

          // 到期复习提醒：到期才有，点一下直接进复习中心
          if (this.dueReviewCount > 0) {
            Row({ space: 8 }) {
              Text('⏰')
                .fontSize(14)

              Text('有 ' + this.dueReviewCount + ' 个知识点到期了')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.c_warn_deep'))
                .layoutWeight(1)

              Text('去复习 ›')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.c_warn'))
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .backgroundColor($r('app.color.c_warn_soft'))
            .borderRadius(12)
            .margin({ top: 8 })
            .onClick(() => {
              router.pushUrl({ url: 'pages/ReviewCenter' })
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          }



          // AI 智能学习处方
          Column() {
            // 卡片标题
            Row() {
              Row({ space: 7 }) {
                Text('✦')
                  .fontSize(18)
                  .fontColor($r('app.color.c_primary'))

                Text('AI 学习处方')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_text_primary'))
              }

              Blank()

              // 学习目标：点开可切换，目标直接决定这张处方怎么排题
              Row({ space: 4 }) {
                Text('目标')
                  .fontSize(9)
                  .fontColor($r('app.color.c_text_secondary'))

                Text(this.goalLabel())
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.c_primary'))

                Text('⌄')
                  .fontSize(10)
                  .fontColor($r('app.color.c_primary'))
              }
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor($r('app.color.c_primary_soft'))
              .borderRadius(12)
              .onClick(() => {
                this.showGoalSheet = true
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .bindSheet(this.showGoalSheet, this.GoalSheet(), {
                height: 250,
                dragBar: true,
                showClose: false,
                backgroundColor: $r('app.color.c_card'),
                onDisappear: () => {
                  this.showGoalSheet = false
                }
              })
            }
            .width('100%')

            // 推荐知识点
            Column() {
              Text(this.placementDone
                ? this.weakestKnowledge
                : '建立你的专属知识画像')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))

              Text(this.placementDone
                ? '当前掌握度'
                : '6 道自适应诊断题')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
                .margin({ top: 6 })

              if (this.placementDone) {
                Row() {
                  Progress({
                    value: this.weakestMastery * 100,
                    total: 100,
                    type: ProgressType.Linear
                  })
                    .color($r('app.color.c_primary'))
                    .backgroundColor($r('app.color.c_progress_bg'))
                    .height(8)
                    .layoutWeight(1)

                  Text((this.weakestMastery * 100).toFixed(0) + '%')
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_primary'))
                    .margin({ left: 10 })
                }
                .width('100%')
                .margin({ top: 8 })
              } else {
                Row({ space: 6 }) {
                  Text('① 诊断')
                    .fontSize(10)
                    .fontColor($r('app.color.c_primary'))
                  Text('›')
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_muted'))
                  Text('② 出题单')
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_muted'))
                  Text('›')
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_muted'))
                  Text('③ 开练')
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_muted'))
                }
                .width('100%')
                .margin({ top: 8 })
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor($r('app.color.c_inner_soft'))
            .borderRadius(14)
            .margin({ top: 12 })

            // 推荐原因
            Row({ space: 8 }) {
              Text('✦')
                .fontSize(13)
                .fontColor($r('app.color.c_primary'))

              Text(this.weakestAdvice)
                .fontSize(11)
                .fontColor($r('app.color.c_text_secondary'))
                .lineHeight(17)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .margin({ top: 10 })

            // 题单信息
            Row() {
              Column() {
                Text('本轮练习')
                  .fontSize(9)
                  .fontColor($r('app.color.c_text_muted'))

                Text(this.placementDone
                  ? this.planItemCount + ' 道定制题'
                  : '6 道诊断题')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_steel'))
                  .margin({ top: 3 })
              }
              .alignItems(HorizontalAlign.Start)

              Blank()

              Column() {
                Text('预计用时')
                  .fontSize(9)
                  .fontColor($r('app.color.c_text_muted'))

                Text(this.placementDone
                  ? this.planMinutes + ' 分钟'
                  : '约 2 分钟')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_steel'))
                  .margin({ top: 3 })
              }
              .alignItems(HorizontalAlign.Start)

              Blank()

              Column() {
                Text('学习状态')
                  .fontSize(9)
                  .fontColor($r('app.color.c_text_muted'))

                Text(this.practiceDoneToday
                  ? '已完成'
                  : '待挑战')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.practiceDoneToday
                    ? $r('app.color.c_success') : $r('app.color.c_primary'))
                  .margin({ top: 3 })
              }
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10 })

            // 开始按钮
            Row() {
              Text(!this.placementDone
                ? '开始学习诊断'
                : (this.practiceDoneToday
                  ? '再挑战一组'
                  : '开始针对性训练'))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_on_primary'))

              Blank()

              Text('→')
                .fontSize(18)
                .fontColor($r('app.color.c_on_primary'))
            }
            .width('100%')
            .padding({ left: 15, right: 15, top: 11, bottom: 11 })
            .backgroundColor($r('app.color.c_primary'))
            .borderRadius(12)
            .onClick(() => {
              if (this.placementDone) {
                this.openPractice()
              } else {
                this.openPlacement()
              }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(20)
          .border({ width: 1, color: $r('app.color.c_border') })
          .margin({ top: 12 })

          // 两个并排入口：都是单一目的卡片，整块可点（与「学习模式」瓦片一致）
          Row({ space: 10 }) {
            Column() {
              Row({ space: 8 }) {
                Column() {
                  Text('选')
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_warn'))
                }
                .width(26)
                .height(26)
                .justifyContent(FlexAlign.Center)
                .backgroundColor($r('app.color.c_warn_tint'))
                .borderRadius(9)

                Text('自选练习')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_text_primary'))
              }
              .width('100%')

              Text('11 个模块 · 6 本词书')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
                .margin({ top: 6 })

              Blank()

              Text('去选题 ›')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_warn'))
                .width('100%')
                .textAlign(TextAlign.End)
            }
            .layoutWeight(1)
            .height(98)
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .backgroundColor($r('app.color.c_warn_soft'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.c_warn_soft') })
            .onClick(() => {
              router.pushUrl({ url: 'pages/ModulePractice' })
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            // 右卡：错题重做，带真实待重做数量
            Column() {
              Row({ space: 8 }) {
                Column() {
                  Text('错')
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_danger'))
                }
                .width(26)
                .height(26)
                .justifyContent(FlexAlign.Center)
                .backgroundColor($r('app.color.c_danger_soft'))
                .borderRadius(9)

                Text('错题重做')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_text_primary'))
              }
              .width('100%')

              Text(this.wrongCount > 0
                ? this.wrongCount + ' 道待重做'
                : '暂无错题，保持住')
                .fontSize(10)
                .fontColor(this.wrongCount > 0 ? $r('app.color.c_danger') : $r('app.color.c_text_muted'))
                .margin({ top: 6 })

              Blank()

              Text('去重做 ›')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_danger'))
                .width('100%')
                .textAlign(TextAlign.End)
            }
            .layoutWeight(1)
            .height(98)
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(16)
            .border({ width: 1, color: $r('app.color.c_danger_border') })
            .onClick(() => {
              router.pushUrl({ url: 'pages/WrongBook' })
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }
          .width('100%')
          .margin({ top: 8 })

        }
        .width('100%')
        .padding({ left: this.sidePadding(), right: this.sidePadding() })
      }
      .layoutWeight(1)
      }

      // 其余四个主模块是同一个页面里的视图：切换只改状态，没有任何页面栈变化
      if (this.currentTab === '报告') {
        Column() {
          LearningReport()
        }
        .width('100%')
        .layoutWeight(1)
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 14 })))
      } else if (this.currentTab === '学习') {
        Column() {
          LearningHub()
        }
        .width('100%')
        .layoutWeight(1)
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 14 })))
      } else if (this.currentTab === '导师') {
        Column() {
          Tutor()
        }
        .width('100%')
        .layoutWeight(1)
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 14 })))
      } else if (this.currentTab === '我的') {
        Column() {
          Profile()
        }
        .width('100%')
        .layoutWeight(1)
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 14 })))
      }

      BottomNav({ active: this.currentTab, embedded: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
    // P1-06：跟踪窗口宽度，平板/横屏时收敛内容宽度
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const width = newValue.width as number
      if (width > 0) {
        this.windowWidth = width
      }
    })

    if (this.showOnboarding) {
      OnboardingGuide({
        onDone: () => {
          this.finishOnboarding()
        }
      })
    }
    }
    .width('100%')
    .height('100%')
  }


  // 合并卡内的任务行：只有右侧「开始 ›」可点
  // 学习目标选择弹层：与「我的」页里那张卡共用同一套持久化
  @Builder
  GoalSheet() {
    Column({ space: 12 }) {
      Row() {
        Text('学习目标')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))

        Blank()

        Text('影响排题范围')
          .fontSize(10)
          .fontColor($r('app.color.c_text_muted'))
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(LEARNING_GOALS, (option: LearningGoalOption) => {
          Text(option.label)
            .fontSize(13)
            .fontColor(this.learningGoal === option.id ? $r('app.color.c_card') : $r('app.color.c_primary'))
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(this.learningGoal === option.id ? $r('app.color.c_primary') : $r('app.color.c_primary_soft'))
            .borderRadius(14)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              this.applyGoal(option.id)
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        }, (option: LearningGoalOption) => option.id)
      }
      .width('100%')

      Text(this.goalDescription() + '。只影响之后练什么，不改动已有掌握度。')
        .fontSize(11)
        .fontColor($r('app.color.c_text_secondary'))
        .lineHeight(17)
        .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 16, bottom: 20 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  // 今日任务行：本周计划里有今天的知识点就用它当标题/动作，否则退回原来的词汇/语法入口
  @Builder PlannedTaskRow(taskIndex: number, symbol: string, fallbackTitle: string, fallbackDesc: string,
    bgColor: ResourceColor, textColor: ResourceColor) {
    Column() {
      Row() {
        Text(this.taskDone[taskIndex] ? '✓' : symbol)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.taskDone[taskIndex] ? $r('app.color.c_success') : textColor)
          .width(40)
          .height(40)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.taskDone[taskIndex] ? $r('app.color.c_success_soft2') : bgColor)
          .borderRadius(12)

        Column({ space: 3 }) {
          Text(taskIndex === 0 && this.planKp1Name.length > 0 ? this.planKp1Name : (taskIndex === 1 && this.planKp2Name.length > 0 ? this.planKp2Name : fallbackTitle))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))
          Text(taskIndex === 0 && this.planKp1Name.length > 0
            ? '今日计划 · 先补这个 · 约 5 题'
            : (taskIndex === 1 && this.planKp2Name.length > 0 ? '今日计划 · 接着补 · 约 5 题' : fallbackDesc))
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 10 })

        Text(this.taskDone[taskIndex] ? '再练一次 ›' : '开始 ›')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.taskDone[taskIndex] ? $r('app.color.c_success') : $r('app.color.c_primary'))
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .backgroundColor(this.taskDone[taskIndex] ? $r('app.color.c_success_soft2') : $r('app.color.c_primary_soft'))
          .borderRadius(16)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            if (taskIndex === 0 && this.planKp1Id.length > 0) {
              this.startPlannedPoint(this.planKp1Id)
            } else if (taskIndex === 1 && this.planKp2Id.length > 0) {
              this.startPlannedPoint(this.planKp2Id)
            } else if (taskIndex === 0) {
              this.openVocabulary()
            } else {
              this.openGrammar()
            }
          })
      }
      .width('100%')
      .padding({ top: 6, bottom: 6 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  @Builder
  TodayTaskRow(
    symbol: string,
    title: string,
    description: string,
    bgColor: ResourceColor,
    textColor: ResourceColor,
    taskIndex: number
  ) {
    Row() {
      Column() {
        Text(this.taskDone[taskIndex] ? '✓' : symbol)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.taskDone[taskIndex] ? $r('app.color.c_success') : textColor)
      }
      .width(40)
      .height(40)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.taskDone[taskIndex] ? $r('app.color.c_success_soft2') : bgColor)
      .borderRadius(12)

      Column() {
        Row({ space: 6 }) {
          Text(title)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_strong'))

          if (this.taskDone[taskIndex]) {
            Text('已完成')
              .fontSize(9)
              .fontColor($r('app.color.c_success'))
              .padding({ left: 6, right: 6, top: 3, bottom: 3 })
              .backgroundColor($r('app.color.c_success_soft2'))
              .borderRadius(6)
          }
        }

        Text(taskIndex === 2 ? this.aiTaskDescription() : description)
          .fontSize(11)
          .fontColor($r('app.color.c_text_muted'))
          .margin({ top: 4 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })

      Text(this.taskDone[taskIndex] ? '再练一次 ›' : '开始 ›')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.taskDone[taskIndex] ? $r('app.color.c_success') : $r('app.color.c_primary'))
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .backgroundColor(this.taskDone[taskIndex] ? $r('app.color.c_success_soft2') : $r('app.color.c_primary_soft'))
        .borderRadius(16)
        .onClick(() => {
          if (taskIndex === 0) {
            this.openVocabulary()
          } else if (taskIndex === 1) {
            this.openGrammar()
          } else {
            this.openPractice()
          }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    }
    .width('100%')
    .padding({ top: 12, bottom: 6 })
  }
}
