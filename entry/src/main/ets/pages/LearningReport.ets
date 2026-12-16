/**
 * 知跃 AI - 学习报告
 *
 * 报告不只是"数字罗列"，而是回答三个问题：
 *   1. 我练了多少、对不对？
 *   2. 算法认为我最该补什么，为什么？
 *   3. 最近一轮练习，掌握度真的变了吗？
 */

import { router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { sidePaddingForWidth } from '../common/Breakpoints'
import { LearningStatistics, PracticeRecord } from '../models/LearningModels'
import { getAllKnowledgePointIds, getKnowledgePointName } from '../models/KnowledgeCatalog'
import { getLearningStatistics, getLastDataReadFailure, getLearningEventsByDate, getSessionCountFromEvents } from '../services/LearningDataService'
import { loadRawAnswerEvents } from '../services/AnswerSubmissionService'
import { getTodayString } from '../models/VocabularyData'
import {
  getLatestPracticeRecord,
  getPracticeSessionCount,
  getWrongCount,
  loadPracticeHistory
} from '../services/PracticeService'
import { BKTState, getBKTStates, stateHalfLifeDays } from '../algorithms/BKTService'
import {
  WeaknessReport,
  diagnoseWeaknesses,
  isReviewDue
} from '../algorithms/AdaptiveExerciseScheduler'
import { errorCauseLabel } from '../algorithms/ErrorDiagnosis'

// 统计卡片的标题与单位（固定不变，只有数值随数据刷新）
const STAT_LABELS: string[] = ['学习单词', '练习轮次', '答题正确率', '平均掌握度', '学习时长', '今日答题']
const STAT_UNITS: string[] = ['个', '轮', '%', '%', '分', '题']

@Component
export struct LearningReport {
  @State loading: boolean = true
  // P1-06：窗口宽度（平板/横屏收敛内容宽度）
  @State windowWidth: number = 360
  // P2-04：数据读取异常（与"新用户空数据"区分开）
  @State dataReadIssue: string = ''
  @State vocabularyTotal: number = 0
  @State vocabularyKnown: number = 0
  @State grammarTotal: number = 0
  @State grammarCorrect: number = 0
  @State practiceTotal: number = 0
  @State practiceCorrect: number = 0
  @State sessionCount: number = 0

  @State weakReports: WeaknessReport[] = []
  @State masteryValues: number[] = []
  // 数据变更通知：练习回来重算，避免常驻页面显示旧数字
  @StorageLink('dataDirty') @Watch('reloadOnDirty') dataDirty: number = 0
  @State masteryAttempts: number[] = []
  @State unpracticedCount: number = 0
  @State masteryNames: string[] = []
  @State averageMastery: number = 0

  @State lastPracticeTotal: number = 0
  @State lastPracticeCorrect: number = 0
  @State lastDeltaNames: string[] = []
  @State lastDeltaBefore: number[] = []
  @State lastDeltaAfter: number[] = []
  @State hasLastPractice: boolean = false
  @State dueCount: number = 0
  @State avgHalfLife: number = 7
  @State wrongCount: number = 0
  @State errorLabels: string[] = []
  @State errorCounts: number[] = []
  @State errorMaxCount: number = 1
  @State hasErrorData: boolean = false
  @State retentionText: string = '--'
  @State reviewSampleCount: number = 0
  // P1-07：本周小结
  @State weekSessions: number = 0
  @State weekAnswers: number = 0
  @State weekCorrect: number = 0
  @State weekDeltaPt: number = 0
  @State weekDeltaCount: number = 0
  @State nextSteps: string[] = []
  // 统计数值单独放在数组里：@Builder 的参数是按值传递的，
  // 直接传 this.loading 这样的状态不会触发刷新，必须让 Builder 内部读 @State。
  @State statValues: string[] = ['--', '--', '--', '--', '--', '--']
  @State studyMinutes: number = 0
  @State todayAnswered: number = 0
  @State testedCount: number = 0

  aboutToAppear(): void {
    this.loadLearningData()
  }

  private reloadOnDirty(): void {
    this.loadLearningData()
  }

  private async loadLearningData(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext

      const stats: LearningStatistics = await getLearningStatistics(context)
      this.vocabularyTotal = stats.vocabularyTotal
      this.vocabularyKnown = stats.vocabularyKnown
      this.grammarTotal = stats.grammarTotal
      this.grammarCorrect = stats.grammarCorrect
      this.practiceTotal = stats.practiceTotal
      this.practiceCorrect = stats.practiceCorrect
      const rawSessions = await getPracticeSessionCount(context)
      this.sessionCount = rawSessions > 0 ? rawSessions : await getSessionCountFromEvents(context)

      const ids = getAllKnowledgePointIds()
      const states: BKTState[] = await getBKTStates(context, ids)

      // 知识掌握条：按掌握度从低到高，最需要补的排前面
      const reports = diagnoseWeaknesses(states, Date.now())
      this.weakReports = reports.slice(0, 3)

      // 排序：练过的按掌握度从低到高排最前（最该补的在最上面），
      // 没练过的沉到后面——它们身上是先验估计，和实测值不是一回事，不该混在一起比
      const order: number[] = []
      for (let i = 0; i < states.length; i++) {
        order.push(i)
      }
      order.sort((x: number, y: number): number => {
        const px = states[x].attempts > 0 ? 0 : 1
        const py = states[y].attempts > 0 ? 0 : 1
        if (px !== py) {
          return px - py
        }
        return states[x].masteryProbability - states[y].masteryProbability
      })

      const names: string[] = []
      const values: number[] = []
      const attempts: number[] = []
      let sum = 0
      let practiced = 0
      let unpracticed = 0
      for (let i = 0; i < order.length; i++) {
        const state = states[order[i]]
        names.push(getKnowledgePointName(state.knowledgePointId))
        values.push(state.masteryProbability)
        attempts.push(state.attempts)
        // 只把真正练过的知识点算进平均值：没练过的点显示的是模型先验，
        // 不是这个人的成绩，混进均值会和"累计答题 0"自相矛盾
        if (state.attempts > 0) {
          sum += state.masteryProbability
          practiced++
        } else {
          unpracticed++
        }
      }
      this.masteryNames = names
      this.masteryValues = values
      this.masteryAttempts = attempts
      this.unpracticedCount = unpracticed
      this.averageMastery = practiced === 0 ? -1 : sum / practiced
      this.testedCount = practiced

      // 最近一次练习的掌握度变化
      const latest: PracticeRecord | undefined = await getLatestPracticeRecord(context)
      if (latest !== undefined) {
        this.hasLastPractice = true
        this.lastPracticeTotal = latest.total
        this.lastPracticeCorrect = latest.correct

        const deltaNames: string[] = []
        const before: number[] = []
        const after: number[] = []
        for (let i = 0; i < latest.masteryChanges.length; i++) {
          const change = latest.masteryChanges[i]
          let name = change.knowledgePointId
          for (let r = 0; r < reports.length; r++) {
            if (reports[r].knowledgePointId === change.knowledgePointId) {
              name = reports[r].name
            }
          }
          deltaNames.push(name)
          before.push(change.before)
          after.push(change.after)
        }
        this.lastDeltaNames = deltaNames
        this.lastDeltaBefore = before
        this.lastDeltaAfter = after
      }

      // 到期复习：有多少知识点已经进入复习窗口
      let due = 0
      let halfLifeSum = 0
      const now = Date.now()
      for (let i = 0; i < states.length; i++) {
        if (isReviewDue(states[i], now)) {
          due++
        }
        halfLifeSum += stateHalfLifeDays(states[i])
      }
      this.dueCount = due
      this.avgHalfLife = states.length === 0 ? 7 : halfLifeSum / states.length
      this.wrongCount = await getWrongCount(context)

      // 记忆保持率：历史"到期复习题"的正确率，衡量隔了几天还记得多少
      const history = await loadPracticeHistory(context)
      let reviewTotal = 0
      let reviewCorrect = 0
      for (let r = 0; r < history.length; r++) {
        const answers = history[r].answers
        for (let a = 0; a < answers.length; a++) {
          if (answers[a].isReview === true) {
            reviewTotal++
            if (answers[a].isCorrect) {
              reviewCorrect++
            }
          }
        }
      }
      this.reviewSampleCount = reviewTotal
      this.retentionText = reviewTotal === 0
        ? '--'
        : Math.round(reviewCorrect / reviewTotal * 100) + '%'

      // P1-07：本周小结（近 7 天练习量 + 掌握度平均变化）
      const weekStart = Date.now() - 7 * 86400000
      let weekSessions = 0
      let weekAnswers = 0
      let weekCorrect = 0
      let deltaSum = 0
      let deltaCount = 0
      for (let r = 0; r < history.length; r++) {
        const record = history[r]
        const stamp = Date.parse(record.date)
        if (!Number.isFinite(stamp) || stamp < weekStart) {
          continue
        }
        weekSessions++
        weekAnswers += record.answers.length
        weekCorrect += record.correct
        for (let c = 0; c < record.masteryChanges.length; c++) {
          deltaSum += record.masteryChanges[c].after - record.masteryChanges[c].before
          deltaCount++
        }
      }
      this.weekSessions = weekSessions
      this.weekAnswers = weekAnswers
      this.weekCorrect = weekCorrect
      this.weekDeltaCount = deltaCount
      this.weekDeltaPt = deltaCount === 0 ? 0 : deltaSum / deltaCount * 100

      // 下一步建议：每条都能追溯到知识点 / 复习状态 / 错题本
      const steps: string[] = []
      if (due > 0) {
        steps.push('有 ' + due + ' 个知识点进入复习窗口，建议先用 5 分钟做一轮到期复习。')
      }
      if (this.wrongCount > 0) {
        steps.push('错题本还有 ' + this.wrongCount + ' 道题，建议做一次错题重做。')
      }
      if (steps.length === 0) {
        steps.push('当前节奏不错：做一轮维护练习，防止已掌握知识点遗忘。')
      }
      this.nextSteps = steps

      // 错因分布：只统计带 errorCause 的错题（旧记录没有该字段，自动跳过）
      const causeCounts: Record<string, number> = {}
      for (let r = 0; r < history.length; r++) {
        const answers = history[r].answers
        for (let a = 0; a < answers.length; a++) {
          const answer = answers[a]
          if (!answer.isCorrect && answer.errorCause !== undefined &&
            answer.errorCause !== '') {
            causeCounts[answer.errorCause] = causeCounts[answer.errorCause] === undefined
              ? 1
              : causeCounts[answer.errorCause] + 1
          }
        }
      }
      const causeOrder: string[] = ['tense', 'agreement', 'form', 'meaning', 'rule']
      const labels: string[] = []
      const counts: number[] = []
      let maxCount = 1
      for (let i = 0; i < causeOrder.length; i++) {
        const key = causeOrder[i]
        if (causeCounts[key] !== undefined && causeCounts[key] > 0) {
          labels.push(errorCauseLabel(key))
          counts.push(causeCounts[key])
          if (causeCounts[key] > maxCount) {
            maxCount = causeCounts[key]
          }
        }
      }
      this.errorLabels = labels
      this.errorCounts = counts
      this.errorMaxCount = maxCount
      this.hasErrorData = labels.length > 0
      // P2-04：读取失败时明确提示，而不是显示成"新用户零记录"
      this.dataReadIssue = getLastDataReadFailure()
      // 学习时长与今日答题数（单题最多计 2 分钟）
      const statsContext = getContext(this) as common.UIAbilityContext
      const rawEvents = await loadRawAnswerEvents(statsContext)
      let minutes = 0
      for (let i = 0; i < rawEvents.length; i++) {
        minutes += Math.min(rawEvents[i].durationMs, 120000)
      }
      this.studyMinutes = Math.round(minutes / 60) / 1000
      const todayEvents = await getLearningEventsByDate(statsContext, getTodayString())
      let answeredToday = 0
      for (let i = 0; i < todayEvents.length; i++) {
        const t = todayEvents[i].eventType
        if (t === 'grammar' || t === 'exercise') {
          answeredToday++
        }
      }
      this.todayAnswered = answeredToday
    } catch (err) {
      console.error('读取学习报告失败：' + JSON.stringify(err))
    } finally {
      this.loading = false
      this.statValues = [
        this.vocabularyTotal.toString(),
        this.sessionCount.toString(),
        this.accuracyValue(),
        this.averageMastery < 0 ? '--' : (this.averageMastery * 100).toFixed(0),
        // 没有记录到时长（老事件没有 durationMs）时显示「—」，不要假装是 0 分钟
        this.studyMinutes <= 0
          ? '—'
          : (this.studyMinutes < 1 ? this.studyMinutes.toFixed(1) : this.studyMinutes.toFixed(0)),
        this.todayAnswered.toString()
      ]
    }
  }

  private totalAnswered(): number {
    return this.grammarTotal + this.practiceTotal
  }

  private totalCorrect(): number {
    return this.grammarCorrect + this.practiceCorrect
  }

  private sidePadding(): number {
    return sidePaddingForWidth(this.windowWidth, 18)
  }

  // P1-07：本周小结文案
  private weekSummaryText(): string {
    if (this.weekSessions === 0) {
      return '近 7 天还没有练习记录。完成一轮 6 题练习后，这里会给出本周变化与下一步建议。'
    }
    const rate = this.weekAnswers === 0
      ? 0
      : Math.round(this.weekCorrect / this.weekAnswers * 100)
    let text = '近 7 天完成 ' + this.weekSessions + ' 轮练习，共 ' +
      this.weekAnswers + ' 题，答对 ' + this.weekCorrect + ' 题（正确率 ' + rate + '%）。'
    if (this.weekDeltaCount > 0) {
      const sign = this.weekDeltaPt >= 0 ? '+' : ''
      text += '涉及知识点的掌握度平均变化 ' + sign + this.weekDeltaPt.toFixed(1) + 'pt。'
    }
    if (this.weekDeltaPt < 0) {
      text += '出现下降时不必担心：这是模型根据新证据修正估计，不等于能力退步。'
    }
    return text
  }

  private accuracyValue(): string {
    if (this.totalAnswered() === 0) {
      return '--'
    }
    return Math.round(this.totalCorrect() / this.totalAnswered() * 100).toString()
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 16 }) {
          Row() {
            Text('学习报告')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')

          Text('数据来自你的真实作答，掌握度由 BKT 模型实时计算')
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .width('100%')
            .padding({ left: 12 })

          // P2-04：读取异常与"没有记录"是两件事，必须分开提示
          if (this.dataReadIssue.length > 0) {
            Row({ space: 6 }) {
              Text('⚠')
                .fontSize(12)
                .fontColor($r('app.color.c_danger_deep'))

              Text('数据读取异常：' + this.dataReadIssue + '。可尝试在「个人主页 → 从备份恢复」。')
                .fontSize(11)
                .fontColor($r('app.color.c_danger_deep'))
                .lineHeight(17)
                .layoutWeight(1)
            }
            .width('100%')
            .padding(10)
            .backgroundColor($r('app.color.c_danger_soft'))
            .borderRadius(10)
          }

          Row() {
            Text('学习数据')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Blank()

            Text('累计至今')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
          }
          .width('100%')
          .padding({ left: 2 })

          Row({ space: 12 }) {
            this.StatCard(0)
            this.StatCard(1)
          }
          .width('100%')
          .margin({ bottom: 12 })

          Row({ space: 12 }) {
            this.StatCard(2)
            this.StatCard(3)
          }
          .width('100%')
          .margin({ bottom: 12 })

          Row({ space: 12 }) {
            this.StatCard(4)
            this.StatCard(5)
          }
          .width('100%')

          // 掌握度要带分母：只有练过的知识点才计入平均
          Text('已测 ' + this.testedCount + ' / ' + getAllKnowledgePointIds().length +
            ' 个知识点 · 未练不计入平均掌握度')
            .fontSize(10)
            .fontColor($r('app.color.c_text_muted'))
            .width('100%')
            .margin({ top: 8 })

          // 最近一轮练习的掌握度变化
          if (this.hasLastPractice) {
            Column({ space: 12 }) {
              Row() {
                Text('最近一轮练习')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_text_primary'))

                Blank()

                Text(this.lastPracticeCorrect + ' / ' + this.lastPracticeTotal)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_primary'))
              }
              .width('100%')

              ForEach(this.lastDeltaNames, (name: string, index: number) => {
                Row() {
                  Text(name)
                    .fontSize(13)
                    .fontColor($r('app.color.c_steel'))
                    .layoutWeight(1)

                  Text((this.lastDeltaBefore[index] * 100).toFixed(0) + '% → ' +
                    (this.lastDeltaAfter[index] * 100).toFixed(0) + '%')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_primary'))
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
          }

          // P1-07：本周小结与下一步。回答"本周进步 / 仍薄弱 / 可能遗忘 / 下一步做什么"，
          // 每条建议都能追溯到知识点、错题或复习状态。
          Column({ space: 10 }) {
            Row() {
              Text('本周小结与下一步')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('近 7 天')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')

            Text(this.weekSummaryText())
              .fontSize(12)
              .fontColor($r('app.color.c_text_body'))
              .lineHeight(19)
              .width('100%')

            ForEach(this.nextSteps, (step: string, index: number) => {
              Row({ space: 6 }) {
                Text('·')
                  .fontSize(13)
                  .fontColor($r('app.color.c_primary'))

                Text(step)
                  .fontSize(12)
                  .fontColor($r('app.color.c_steel'))
                  .lineHeight(18)
                  .layoutWeight(1)
              }
              .width('100%')
            }, (step: string, index: number) => 'step-' + index)

            Text('说明：答题正确率是事实统计；掌握度是 BKT 模型估计，不等于考试分数。掌握度下降通常表示模型根据新证据修正了之前的估计，不代表能力退步。')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .lineHeight(16)
              .width('100%')
              .padding(9)
              .backgroundColor($r('app.color.c_surface_soft'))
              .borderRadius(8)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 需要加强的知识点（算法真实诊断结果）
          Column({ space: 12 }) {
            Text('算法诊断：最该补的 3 个知识点')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            ForEach(this.weakReports, (report: WeaknessReport, index: number) => {
              Column({ space: 5 }) {
                Row() {
                  Text((index + 1) + '. ' + report.name)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_danger'))

                  Blank()

                  Text((report.mastery * 100).toFixed(0) + '%')
                    .fontSize(13)
                    .fontColor($r('app.color.c_warn'))
                }
                .width('100%')

                Text(report.reason)
                  .fontSize(12)
                  .fontColor($r('app.color.c_text_secondary'))
                  .lineHeight(18)
                  .width('100%')
              }
              .width('100%')
              .padding(12)
              .backgroundColor($r('app.color.c_danger_soft'))
              .borderRadius(10)
            }, (report: WeaknessReport) => report.knowledgePointId)

            Button('去练这些知识点')
              .width('100%')
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .backgroundColor($r('app.color.c_primary'))
              .borderRadius(12)
              .margin({ top: 4 })
              .onClick(() => {
                router.pushUrl({ url: 'pages/Practice' })
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 知识掌握情况
          Column({ space: 12 }) {
            Text('知识掌握情况')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            ForEach(this.masteryNames, (name: string, index: number) => {
              Column({ space: 6 }) {
                Row() {
                  Text(name)
                    .fontSize(13)
                    .fontColor($r('app.color.c_steel'))

                  Blank()

                  Text(this.masteryAttempts[index] === 0
                    ? '未练'
                    : (this.masteryValues[index] * 100).toFixed(0) + '%')
                    .fontSize(13)
                    .fontColor(this.masteryAttempts[index] === 0 ? $r('app.color.c_text_muted') : $r('app.color.c_primary'))
                }
                .width('100%')

                Progress({
                  value: this.masteryAttempts[index] === 0 ? 0 : this.masteryValues[index] * 100,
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

            if (this.unpracticedCount > 0) {
              Text('未练 = 还没有作答记录。模型对每个知识点有 8%~30% 的初始估计，' +
                '练一轮就会换成你的实测值，所以它们排在练过的点后面，也不计入平均掌握度。')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
                .lineHeight(17)
                .width('100%')
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 记忆保持
          Column({ space: 10 }) {
            Row() {
              Text('记忆保持')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('间隔复习')
                .fontSize(10)
                .fontColor($r('app.color.c_success'))
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .backgroundColor($r('app.color.c_success_soft'))
                .borderRadius(5)
            }
            .width('100%')

            Row() {
              Text('待复习知识点')
                .fontSize(13)
                .fontColor($r('app.color.c_steel'))

              Blank()

              Text(this.dueCount + ' 个')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.dueCount > 0 ? $r('app.color.c_warn') : $r('app.color.c_success'))
            }
            .width('100%')

            Row() {
              Text('复习保持率')
                .fontSize(13)
                .fontColor($r('app.color.c_steel'))

              Blank()

              Text(this.retentionText)
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))
            }
            .width('100%')

            Row() {
              Text('平均半衰期')
                .fontSize(13)
                .fontColor($r('app.color.c_steel'))

              Blank()

              Text(this.avgHalfLife.toFixed(1) + ' 天')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))
            }
            .width('100%')

            Text(this.dueCount > 0
              ? '有知识点已到复习期，会优先占用每日处方的 1~2 题。'
              : '暂无到期知识点；掌握度越高、半衰期越长，复习间隔越久。')
              .fontSize(11)
              .fontColor($r('app.color.c_text_muted'))
              .lineHeight(17)
              .width('100%')

            Text('查看复习队列 →')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_primary'))
              .width('100%')
              .padding({ top: 4, bottom: 2 })
              .onClick(() => {
                router.pushUrl({ url: 'pages/ReviewCenter' })
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 错因分布：把"错了"变成"错在哪一类"
          Column({ space: 10 }) {
            Text('错因分布')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            if (this.hasErrorData) {
              ForEach(this.errorLabels, (label: string, index: number) => {
                Column({ space: 5 }) {
                  Row() {
                    Text(label)
                      .fontSize(12)
                      .fontColor($r('app.color.c_steel'))

                    Blank()

                    Text(this.errorCounts[index] + ' 次')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.c_danger'))
                  }
                  .width('100%')

                  Progress({
                    value: this.errorCounts[index] / this.errorMaxCount * 100,
                    total: 100,
                    type: ProgressType.Linear
                  })
                    .width('100%')
                    .height(6)
                    .color($r('app.color.c_danger'))
                    .backgroundColor($r('app.color.c_danger_border'))
                }
                .width('100%')
              }, (label: string, index: number) => label + index)
            } else {
              Text('完成几轮练习后，这里会统计你的主要错因（时态混淆 / 主谓一致 / 词形变化 / 词义混淆）。')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
                .lineHeight(17)
                .width('100%')
            }

            Row() {
              Text('错题本')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))
                .padding({ top: 4 })
                .onClick(() => {
                  router.pushUrl({ url: 'pages/WrongBook' })
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

              Blank()

              Text(this.wrongCount === 0 ? '暂无错题' : this.wrongCount + ' 道待重做')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
                .padding({ top: 4 })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          Button('进入算法实验室')
            .width('100%')
            .height(46)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_primary'))
            .backgroundColor($r('app.color.c_primary_soft'))
            .borderRadius(12)
            .margin({ top: 12 })
            .onClick(() => {
              router.pushUrl({ url: 'pages/AlgorithmLab' })
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

          Button('进入题库工坊')
            .width('100%')
            .height(46)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_success'))
            .backgroundColor($r('app.color.c_success_soft'))
            .borderRadius(12)
            .margin({ top: 10 })
            .onClick(() => {
              router.pushUrl({ url: 'pages/QuestionStudio' })
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

          Blank()
            .height(20)
        }
        .width('100%')
        .padding({ left: this.sidePadding(), right: this.sidePadding(), top: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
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
  StatCard(index: number) {
    Column({ space: 6 }) {
      Text(STAT_LABELS[index])
        .fontSize(12)
        .fontColor($r('app.color.c_text_secondary'))

      Row() {
        Text(this.statValues[index])
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_primary'))

        Text(STAT_UNITS[index])
          .fontSize(12)
          .fontColor($r('app.color.c_text_secondary'))
          .margin({ left: 3, bottom: 2 })
      }
      .alignItems(VerticalAlign.Bottom)
    }
    .layoutWeight(1)
    .height(92)
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.c_card'))
    .borderRadius(14)
  }
}
