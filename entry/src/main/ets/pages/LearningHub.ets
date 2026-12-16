/**
 * 学习中心
 *
 * 首页只保留「今日进度 + AI 处方 + 今日任务」三块，
 * 学习模式、错题本、复习、周计划等入口统一收进本页，避免首页越堆越长。
 */

import { promptAction, router } from '@kit.ArkUI'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import {
  VOCAB_DONE_DATE_KEY,
  VOCAB_PREFS_NAME,
  getTodayString
} from '../models/VocabularyData'
import {
  getWrongCount,
  isPracticeDoneToday,
  requestPracticeMode
} from '../services/PracticeService'
import { isPlacementDone } from '../services/PlacementService'
import { LEARNING_MODULES } from '../models/ModuleCatalog'

@Component
export struct LearningHub {
  // 与首页共用同一份今日任务状态
  @StorageLink('todayTaskDone') taskDone: boolean[] = [false, false, false]
  // 与首页、"我的"共用同一份错题数
  @StorageLink('wrongCount') wrongCount: number = 0
  @State placementDone: boolean = true

  aboutToAppear(): void {
    this.refreshStatus()
  }

  private async refreshStatus(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const store = await preferences.getPreferences(context, VOCAB_PREFS_NAME)
      const today = getTodayString()

      const vocabDate = await store.get(VOCAB_DONE_DATE_KEY, '')
      const grammarDate = await store.get('grammar_done_date', '')
      const practiceDone = await isPracticeDoneToday(context)

      this.placementDone = await isPlacementDone(context)
      this.wrongCount = await getWrongCount(context)
      this.taskDone = [
        (vocabDate as string) === today,
        (grammarDate as string) === today,
        practiceDone
      ]
    } catch (err) {
      const error = err as BusinessError
      console.error('读取学习状态失败：' + error.message)
    }
  }

  private openVocabulary(): void {
    router.pushUrl({ url: 'pages/Vocabulary' })
  }

  private openGrammar(): void {
    if (!this.placementDone) {
      router.pushUrl({ url: 'pages/Placement' })
      return
    }
    requestPracticeMode('grammar')
    router.pushUrl({ url: 'pages/Practice' })
  }

  private openPractice(): void {
    router.pushUrl({ url: 'pages/Practice' })
  }

  private openWrongBook(): void {
    if (this.wrongCount <= 0) {
      promptAction.showToast({ message: '目前没有需要重做的错题' })
      return
    }
    requestPracticeMode('wrong')
    router.pushUrl({ url: 'pages/Practice' })
  }

  private openReviewCenter(): void {
    router.pushUrl({ url: 'pages/ReviewCenter' })
  }

  private openModulePractice(): void {
    router.pushUrl({ url: 'pages/ModulePractice' })
  }

  private openKnowledgeGraph(): void {
    router.pushUrl({ url: 'pages/KnowledgeGraph' })
  }

  private openWeeklyPlan(): void {
    router.pushUrl({ url: 'pages/WeeklyPlan' })
  }

  private openLongSentence(): void {
    router.pushUrl({ url: 'pages/LongSentence' })
  }

  private openLearningReport(): void {
    AppStorage.setOrCreate('activeTab', '报告')
  }

  build() {
    Column() {
      // 顶部导航
      Row() {
        Column() {
          Text('学习中心')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text('今日任务与学习模式都在这里')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 18, top: 14, bottom: 10 })

      Scroll() {
        Column({ space: 10 }) {
          // 自由练习：模块自选
          Column({ space: 8 }) {
            Row() {
              Column({ space: 3 }) {
                Row({ space: 6 }) {
                  Text('自由练习')
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_text_primary'))

                  Text('NEW')
                    .fontSize(8)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Color.White)
                    .backgroundColor($r('app.color.c_warn'))
                    .borderRadius(4)
                    .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                }

                Text(LEARNING_MODULES.length + ' 个模块 · 语法 + 6 本词书 · 自己选题')
                  .fontSize(10)
                  .fontColor($r('app.color.c_text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('去选模块 ›')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.c_primary'))
                .padding({ left: 8, right: 2, top: 6, bottom: 6 })
                .onClick(() => {
                  this.openModulePractice()
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_warn_soft'))
          .borderRadius(18)
          .border({ width: 1, color: $r('app.color.c_warn_soft') })

          // 学习模式
          Column({ space: 12 }) {
            Row() {
              Text('学习模式')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('按需选择')
                .fontSize(11)
                .fontColor($r('app.color.c_text_secondary'))
            }
            .width('100%')

            Row() {
              this.ModeCard('词汇学习', '翻卡记单词', 'A', $r('app.color.c_primary_soft'), $r('app.color.c_primary'), 'vocab')
              this.ModeCard('语法专项', '集中突破弱项', 'G', $r('app.color.c_success_soft'), $r('app.color.c_success'), 'grammar')
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)

            Row() {
              this.ModeCard(
                '错题重做',
                this.wrongCount > 0 ? this.wrongCount + ' 道待重做' : '暂无错题',
                '错',
                $r('app.color.c_warn_tint'),
                $r('app.color.c_warn'),
                'wrong'
              )
              this.ModeCard('到期复习', '按记忆周期安排', '复', $r('app.color.c_violet_soft'), $r('app.color.c_violet'), 'review')
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)

          // 进阶工具：补一个标题，和上面的「学习模式」对齐
          Column({ space: 2 }) {
            Row() {
              Text('更多工具')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('3 个入口')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')
            .padding({ top: 16, bottom: 2 })

            this.ToolRow('知识图谱', '查看知识点掌握度与前置关联', 'graph')
            this.ToolRow('本周学习计划', '查看一周安排与目标', 'plan')
            this.ToolRow('长难句训练', '拆解复杂句式，提升阅读', 'sentence')
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 6 })
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)

          Blank().height(20)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }

  @Builder
  TaskRow(
    taskIndex: number,
    symbol: string,
    title: string,
    description: string,
    bgColor: ResourceColor,
    textColor: ResourceColor
  ) {
    Row() {
      Column() {
        Text(this.taskDone[taskIndex] ? '✓' : symbol)
          .fontSize(19)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.taskDone[taskIndex] ? $r('app.color.c_success') : textColor)
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.taskDone[taskIndex] ? $r('app.color.c_success_soft2') : bgColor)
      .borderRadius(13)

      Column({ space: 5 }) {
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

        Text(description)
          .fontSize(11)
          .fontColor($r('app.color.c_text_muted'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })

      Text(this.taskDone[taskIndex] ? '再练一次 ›' : '开始 ›')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.c_primary'))
        .padding({ left: 8, right: 2, top: 6, bottom: 6 })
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
    .padding(12)
    .backgroundColor($r('app.color.c_surface_soft'))
    .borderRadius(14)
  }

  @Builder
  ModeCard(
    title: string,
    description: string,
    symbol: string,
    bgColor: ResourceColor,
    textColor: ResourceColor,
    mode: string
  ) {
    Column({ space: 10 }) {
      Row() {
        Text(symbol)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(textColor)
          .width(34)
          .height(34)
          .textAlign(TextAlign.Center)
          .backgroundColor(bgColor)
          .borderRadius(10)

        Blank()

        Text('›')
          .fontSize(16)
          .fontColor($r('app.color.c_border_soft'))
      }
      .width('100%')

      Column({ space: 4 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_strong'))

        Text(description)
          .fontSize(10)
          .fontColor($r('app.color.c_text_muted'))
          .maxLines(1)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('47%')
    .height(104)
    .padding(12)
    .backgroundColor($r('app.color.c_surface_soft'))
    .borderRadius(14)
    .onClick(() => {
      if (mode === 'vocab') {
        this.openVocabulary()
      } else if (mode === 'grammar') {
        this.openGrammar()
      } else if (mode === 'wrong') {
        this.openWrongBook()
      } else if (mode === 'review') {
        this.openReviewCenter()
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
  }

  @Builder
  ToolRow(title: string, description: string, action: string) {
    Column({ space: 4 }) {
      Row() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.c_text_strong'))

        Blank()

        Text('›')
          .fontSize(18)
          .fontColor($r('app.color.c_border_soft'))
      }
      .width('100%')
      .padding({ top: 6, bottom: 6 })
      .onClick(() => {
        if (action === 'graph') {
          this.openKnowledgeGraph()
        } else if (action === 'plan') {
          this.openWeeklyPlan()
        } else if (action === 'sentence') {
          this.openLongSentence()
        } else if (action === 'report') {
          this.openLearningReport()
        }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

      Text(description)
        .fontSize(11)
        .fontColor($r('app.color.c_text_muted'))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 8, bottom: 8 })
  }
}
