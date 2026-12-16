import { router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import {
  BKTState,
  getBKTStates
} from '../algorithms/BKTService'
import {
  diagnoseWeaknesses,
  WeaknessReport
} from '../algorithms/AdaptiveExerciseScheduler'
import {
  buildWeeklyPlan,
  WeeklyDayPlan,
  WeeklyPlan
} from '../algorithms/WeeklyPlanner'
import {
  getAllKnowledgePointIds
} from '../models/KnowledgeCatalog'
import { BottomNav } from '../components/BottomNav'

function currentWeekdayIndex(): number {
  // JS: 0=周日；计划里 0=周一
  return (new Date().getDay() + 6) % 7
}

@Entry
@Component
struct WeeklyPlanPage {
  @State days: WeeklyDayPlan[] = []
  @State summary: string = ''
  @State todayLabel: string = ''
  @State todayNames: string = ''
  @State todayReason: string = ''
  @State loading: boolean = true

  aboutToAppear(): void {
    this.loadPlan()
  }

  onPageShow(): void {
    this.loadPlan()
  }

  private async loadPlan(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const states: BKTState[] = await getBKTStates(
        context, getAllKnowledgePointIds()
      )
      const reports: WeaknessReport[] = diagnoseWeaknesses(states, Date.now())
      const plan: WeeklyPlan = buildWeeklyPlan(reports, currentWeekdayIndex())
      this.days = plan.days
      this.summary = plan.summary
      const today = plan.days[currentWeekdayIndex()]
      this.todayLabel = today === undefined ? '' : today.label
      this.todayNames = today === undefined ? '' : today.names.join('  ·  ')
      this.todayReason = today === undefined ? '' : today.reason
      this.loading = false
    } catch (err) {
      console.error('周计划加载失败：' + JSON.stringify(err))
      this.loading = false
    }
  }

  private todayPlan(): WeeklyDayPlan | undefined {
    for (let i = 0; i < this.days.length; i++) {
      if (this.days[i].isToday) {
        return this.days[i]
      }
    }
    return undefined
  }

  private todayDescription(): string {
    const today = this.todayPlan()
    if (today === undefined || today.names.length === 0) {
      return '今天没有安排，先做一组诊断'
    }
    return '今天：' + today.names.join(' · ')
  }

  private startToday(): void {
    router.pushUrl({ url: 'pages/Practice' })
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
              .onClick(() => router.back())

            Text('本周计划')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')

          Column({ space: 6 }) {

            Text('按弱项与前置，自动排 7 天')
              .fontSize(23)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Text(this.summary)
              .fontSize(12)
              .fontColor($r('app.color.c_text_secondary'))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          if (this.loading) {
            Column() {
              LoadingProgress()
                .width(40)
                .height(40)
                .color($r('app.color.c_primary'))
            }
            .width('100%')
            .height(200)
            .justifyContent(FlexAlign.Center)
          } else {
            // 今天单独置顶：一周列表从周一开始，但今天必须在第一屏看到
            Column({ space: 6 }) {
              Row() {
                Text('今天 · ' + this.todayLabel)
                  .fontSize(11)
                  .fontColor($r('app.color.c_on_primary'))
                  .fontWeight(FontWeight.Bold)

                Blank()

                Text('2 个点 · 12 题')
                  .fontSize(10)
                  .fontColor($r('app.color.c_on_primary'))
              }
              .width('100%')

              Text(this.todayNames === '' ? '暂无安排' : this.todayNames)
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_on_primary'))
                .width('100%')

              Text(this.todayReason)
                .fontSize(10)
                .fontColor($r('app.color.c_on_primary'))
                .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
            .borderRadius(14)

            // 读完今天练什么，动作就在旁边，不用滚到底才找到按钮
            Button('开始今天这轮')
              .width('100%')
              .height(48)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .backgroundColor($r('app.color.c_primary'))
              .margin({ top: 10 })
              .onClick(() => this.startToday())

            Column({ space: 10 }) {
              ForEach(this.days, (day: WeeklyDayPlan) => {
                Column({ space: 7 }) {
                  Row() {
                    Text(day.label)
                      .fontSize(14)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(day.isToday ? $r('app.color.c_primary') : $r('app.color.c_steel'))

                    if (day.isToday) {
                      Text('今天')
                        .fontSize(9)
                        .fontColor($r('app.color.c_on_primary'))
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .backgroundColor($r('app.color.c_primary'))
                        .borderRadius(4)
                        .margin({ left: 6 })
                    }

                    Blank()

                    Text(day.knowledgePointIds.length + ' 个点 · ' +
                      (day.knowledgePointIds.length * 6) + ' 题')
                      .fontSize(10)
                      .fontColor($r('app.color.c_text_muted'))
                  }
                  .width('100%')

                  Text(day.names.length > 0 ? day.names.join('  ·  ') : '暂无安排')
                    .fontSize(13)
                    .fontColor($r('app.color.c_text_primary'))
                    .width('100%')

                }
                .width('100%')
                .padding(13)
                .backgroundColor(day.isToday ? $r('app.color.c_primary_soft') : $r('app.color.c_card'))
                .borderRadius(12)
                .border({
                  width: 1,
                  color: day.isToday ? $r('app.color.c_progress_bg') : $r('app.color.c_border')
                })
              }, (day: WeeklyDayPlan) => 'day-' + day.dayIndex + '-' +
                day.knowledgePointIds.join(','))
            }
            .width('100%')

            Column({ space: 8 }) {
              Text('为什么这样排？')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              Text('优先级 = 缺口 × 置信系数 × 就绪系数。前置未达标时，' +
                '计划会先把前置排进来；掌握度变化后，下周自动重排。')
                .fontSize(11)
                .fontColor($r('app.color.c_text_secondary'))
                .lineHeight(18)
                .width('100%')
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(12)

            Text(this.todayDescription())
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .width('100%')
              .textAlign(TextAlign.Center)

            Blank().height(20)
          }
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
