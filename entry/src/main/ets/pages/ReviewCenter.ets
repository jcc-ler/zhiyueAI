/**
 * 知跃 AI - 复习中心
 *
 * 回答"我现在该复习什么、为什么是它、隔了多久"：
 *   · 只列已到期的知识点（isReviewDue 使用该点自己的半衰期）
 *   · 显示掌握度 / 半衰期 / 当前复习间隔 / 已隔天数 / 逾期天数
 *   · 一键进入"只排到期复习"的练习（mode = review）
 *
 * 复习结果会反过来调整半衰期：答对 ×1.5，答错 ×0.6（见 BKTService）。
 */

import { promptAction, router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import {
  getAllKnowledgePointIds,
  getKnowledgePointById
} from '../models/KnowledgeCatalog'
import {
  BKTState,
  getBKTStates,
  stateHalfLifeDays
} from '../algorithms/BKTService'
import {
  isReviewDue,
  reviewIntervalDays
} from '../algorithms/AdaptiveExerciseScheduler'
import {
  compareReviewPriority,
  reviewUrgency,
  reviewUrgencyColor,
  reviewUrgencyLabel
} from '../algorithms/ReviewPriority'
import { requestPracticeMode } from '../services/PracticeService'
import { BottomNav } from '../components/BottomNav'

interface DueItem {
  knowledgePointId: string
  name: string
  mastery: number
  target: number
  halfLife: number
  intervalDays: number
  daysSince: number
  overdueDays: number
  color: string
}

@Entry
@Component
struct ReviewCenter {
  @State loading: boolean = true
  @State dueItems: DueItem[] = []
  @State avgHalfLife: number = 7
  @State trackedCount: number = 0
  @State isEmpty: boolean = false
  @State sortMode: string = 'overdue'

  aboutToAppear(): void {
    this.loadData()
  }

  onPageShow(): void {
    this.loadData()
  }

  private async loadData(): Promise<void> {
    this.loading = true
    try {
      const context = getContext(this) as common.UIAbilityContext
      const ids = getAllKnowledgePointIds()
      const states: BKTState[] = await getBKTStates(context, ids)
      const now = Date.now()

      const due: DueItem[] = []
      let tracked = 0
      let halfLifeSum = 0
      let halfLifeCount = 0

      for (let i = 0; i < states.length; i++) {
        const state = states[i]
        const point = getKnowledgePointById(state.knowledgePointId)
        if (state.attempts > 0) {
          tracked++
        }
        if (point === undefined || state.attempts <= 0) {
          continue
        }
        const halfLife = stateHalfLifeDays(state)
        halfLifeSum += halfLife
        halfLifeCount++
        if (!isReviewDue(state, now)) {
          continue
        }
        const intervalDays = reviewIntervalDays(state.masteryProbability, halfLife)
        const daysSince = Math.max(0,
          Math.floor((now - state.updatedAt) / 86400000))
        due.push({
          knowledgePointId: state.knowledgePointId,
          name: point.name,
          mastery: state.masteryProbability,
          target: point.targetMastery,
          halfLife: halfLife,
          intervalDays: intervalDays,
          daysSince: daysSince,
          overdueDays: Math.max(0, daysSince - intervalDays),
          color: point.color
        })
      }

      due.sort((a: DueItem, b: DueItem): number => {
        return compareReviewPriority(
          a.overdueDays, a.mastery, b.overdueDays, b.mastery, this.sortMode
        )
      })

      this.dueItems = due
      this.trackedCount = tracked
      this.avgHalfLife = halfLifeCount === 0 ? 7 : halfLifeSum / halfLifeCount
      this.isEmpty = due.length === 0
      this.loading = false
    } catch (err) {
      console.error('复习中心加载失败：' + JSON.stringify(err))
      this.loading = false
      this.isEmpty = true
    }
  }

  private setSortMode(mode: string): void {
    if (this.sortMode === mode) {
      return
    }
    this.sortMode = mode
    const copy: DueItem[] = this.dueItems.slice()
    copy.sort((a: DueItem, b: DueItem): number => {
      return compareReviewPriority(
        a.overdueDays, a.mastery, b.overdueDays, b.mastery, mode
      )
    })
    this.dueItems = copy
  }

  private startReview(): void {
    if (this.dueItems.length === 0) {
      promptAction.showToast({ message: '暂无到期复习' })
      return
    }
    requestPracticeMode('review')
    router.pushUrl({ url: 'pages/Practice' })
  }

  @Builder
  SortChip(label: string, mode: string) {
    Text(label)
      .fontSize(10)
      .fontColor(this.sortMode === mode ? $r('app.color.c_card') : $r('app.color.c_primary'))
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .backgroundColor(this.sortMode === mode ? $r('app.color.c_primary') : $r('app.color.c_card'))
      .borderRadius(8)
      .onClick(() => {
        this.setSortMode(mode)
      })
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
      Scroll() {
        Column({ space: 14 }) {
          Row() {
            Text('‹')
              .fontSize(32)
              .fontColor($r('app.color.c_text_primary'))
              .width(40)
              .onClick(() => router.back())

            Text('复习中心')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')

          Column({ space: 6 }) {

            Text('到期复习')
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Text('按每个知识点自己的遗忘半衰期排期；复习结果会反过来调整这个半衰期。')
              .fontSize(12)
              .fontColor($r('app.color.c_text_secondary'))
              .lineHeight(18)
              .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          // 概览
          Row({ space: 10 }) {
            Column({ space: 3 }) {
              Text(this.dueItems.length.toString())
                .fontSize(24)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.dueItems.length > 0 ? $r('app.color.c_warn') : $r('app.color.c_success'))
              Text('待复习')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
            }
            .layoutWeight(1)
            .padding({ top: 12, bottom: 12 })
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(12)
            .alignItems(HorizontalAlign.Center)

            Column({ space: 3 }) {
              Text(this.avgHalfLife.toFixed(1) + ' 天')
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))
              Text('平均半衰期')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
            }
            .layoutWeight(1)
            .padding({ top: 12, bottom: 12 })
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(12)
            .alignItems(HorizontalAlign.Center)

            Column({ space: 3 }) {
              Text(this.trackedCount.toString())
                .fontSize(24)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
              Text('已学知识点')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
            }
            .layoutWeight(1)
            .padding({ top: 12, bottom: 12 })
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(12)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')

          if (!this.isEmpty && this.dueItems.length > 0) {
            Column({ space: 5 }) {
              Row() {
                Text('最该先复习')
                  .fontSize(10)
                  .fontColor($r('app.color.c_primary'))
                  .fontWeight(FontWeight.Bold)

                Blank()

                Text(reviewUrgencyLabel(reviewUrgency(this.dueItems[0].overdueDays)))
                  .fontSize(9)
                  .fontColor($r('app.color.c_on_primary'))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor(reviewUrgencyColor(
                    reviewUrgency(this.dueItems[0].overdueDays)))
                  .borderRadius(4)
              }
              .width('100%')

              Text(this.dueItems[0].name)
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              Text('已逾期 ' + this.dueItems[0].overdueDays + ' 天 · 掌握度 ' +
                (this.dueItems[0].mastery * 100).toFixed(0) + '%')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
                .width('100%')

              Row({ space: 8 }) {
                this.SortChip('按逾期', 'overdue')
                this.SortChip('按掌握度', 'mastery')
              }
              .width('100%')
              .margin({ top: 6 })
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.c_primary_soft'))
            .borderRadius(14)
            .alignItems(HorizontalAlign.Start)
          }

          if (this.loading) {
            Column() {
              LoadingProgress()
                .width(40)
                .height(40)
                .color($r('app.color.c_primary'))
            }
            .width('100%')
            .height(160)
            .justifyContent(FlexAlign.Center)
          } else if (this.isEmpty) {
            Column({ space: 10 }) {
              Text('✓')
                .fontSize(30)
                .fontColor($r('app.color.c_on_primary'))
                .width(64)
                .height(64)
                .textAlign(TextAlign.Center)
                .backgroundColor($r('app.color.c_success'))
                .borderRadius(32)

              Text('暂无到期复习')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .margin({ top: 4 })

              Text(this.trackedCount === 0
                ? '先做几道题，系统才会知道该在什么时候提醒你复习。'
                : '所有知识点都还在记忆窗口内；掌握度越高、半衰期越长，间隔越久。')
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
                .textAlign(TextAlign.Center)
                .lineHeight(18)

              Button('去练一组')
                .margin({ top: 8 })
                .height(44)
                .fontSize(14)
                .backgroundColor($r('app.color.c_primary'))
                .onClick(() => {
                  requestPracticeMode('auto')
                  router.pushUrl({ url: 'pages/Practice' })
                })
            }
            .width('100%')
            .padding(30)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(16)
          } else {
            Button('开始复习（' + this.dueItems.length + ' 个知识点）')
              .width('100%')
              .height(48)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
              .borderRadius(14)
              .onClick(() => this.startReview())

            ForEach(this.dueItems, (item: DueItem) => {
              Column({ space: 8 }) {
                Row() {
                  Text(item.name)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_text_primary'))
                    .layoutWeight(1)

                  Text(reviewUrgencyLabel(reviewUrgency(item.overdueDays)))
                    .fontSize(9)
                    .fontColor($r('app.color.c_on_primary'))
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor(reviewUrgencyColor(
                      reviewUrgency(item.overdueDays)))
                    .borderRadius(4)
                    .margin({ right: 8 })

                  Text((item.mastery * 100).toFixed(0) + '%')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(item.mastery >= item.target ? $r('app.color.c_success') : $r('app.color.c_warn'))
                }
                .width('100%')

                Progress({
                  value: item.mastery * 100,
                  total: 100,
                  type: ProgressType.Linear
                })
                  .width('100%')
                  .height(6)
                  .color(item.color)
                  .backgroundColor($r('app.color.c_border'))

                Text('半衰期 ' + item.halfLife.toFixed(1) + ' 天 · 复习间隔 ' +
                  item.intervalDays + ' 天 · 已 ' + item.daysSince + ' 天未练')
                  .fontSize(11)
                  .fontColor($r('app.color.c_text_secondary'))
                  .width('100%')

                if (item.overdueDays > 0) {
                  Text('已逾期 ' + item.overdueDays + ' 天，建议优先复习')
                    .fontSize(10)
                    .fontColor($r('app.color.c_warn_deep'))
                    .width('100%')
                }
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.c_card'))
              .borderRadius(14)
              .alignItems(HorizontalAlign.Start)
            }, (item: DueItem) => item.knowledgePointId + '-' +
              item.overdueDays + '-' + item.halfLife.toFixed(1))
          }

          // 规则说明
          Column({ space: 6 }) {
            Text('半衰期怎么变')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            Text('复习结果会更新半衰期："隔了很久还答对"会拉长它，"很快又答错"会缩短它；' +
              '范围 3~21 天。普通练习不会调整半衰期，避免用"刚学完"的短间隔高估遗忘速度。')
              .fontSize(11)
              .fontColor($r('app.color.c_text_secondary'))
              .lineHeight(17)
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.c_surface_soft'))
          .borderRadius(12)
          .alignItems(HorizontalAlign.Start)

          Blank().height(20)
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)

      BottomNav({ active: '学习' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }
}
