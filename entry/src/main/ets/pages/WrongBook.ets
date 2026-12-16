/**
 * 知跃 AI - 错题本
 *
 * 答错的题会被自动收录，答对后自动移出。列表按"错误次数 → 最近出错时间"排序，
 * 顶部可以一键进入"错题重做"——复用练习页，只是处方来源换成错题本。
 */

import { promptAction, router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { WrongRecord } from '../models/LearningModels'
import { getExerciseById } from '../models/ExerciseBank'
import { getKnowledgePointName } from '../models/KnowledgeCatalog'
import { rankWrongCandidates } from '../algorithms/AdaptiveExerciseScheduler'
import { loadWrongBook, requestPracticeMode } from '../services/PracticeService'
import { BottomNav } from '../components/BottomNav'

interface KpGroup {
  id: string
  name: string
  count: number
}

interface WrongItem {
  exerciseId: string
  knowledgePointId: string
  kpName: string
  stem: string
  answer: string
  wrongCount: number
  lastWrongText: string
}

@Entry
@Component
struct WrongBook {
  @State items: WrongItem[] = []
  @State loading: boolean = true
  @State knowledgePointCount: number = 0
  @State kpGroups: KpGroup[] = []
  // 空串代表「全部」
  @State filterKpId: string = ''

  aboutToAppear(): void {
    this.loadData()
  }

  onPageShow(): void {
    this.loadData()
  }

  private async loadData(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const records: WrongRecord[] = await loadWrongBook(context)
      const ranked: WrongRecord[] = rankWrongCandidates(records, 50)

      const items: WrongItem[] = []
      const kpIds: string[] = []
      for (let i = 0; i < ranked.length; i++) {
        const record = ranked[i]
        const exercise = getExerciseById(record.exerciseId)
        if (exercise === undefined) {
          continue
        }
        items.push({
          exerciseId: record.exerciseId,
          knowledgePointId: record.knowledgePointId,
          kpName: getKnowledgePointName(record.knowledgePointId),
          stem: exercise.stem,
          answer: exercise.options[exercise.answerIndex],
          wrongCount: record.wrongCount,
          lastWrongText: this.formatTime(record.lastWrongAt)
        })
        if (kpIds.indexOf(record.knowledgePointId) < 0) {
          kpIds.push(record.knowledgePointId)
        }
      }

      const groups: KpGroup[] = []
      for (let i = 0; i < items.length; i++) {
        let found = -1
        for (let g = 0; g < groups.length; g++) {
          if (groups[g].id === items[i].knowledgePointId) {
            found = g
            break
          }
        }
        if (found >= 0) {
          groups[found].count++
        } else {
          groups.push({ id: items[i].knowledgePointId, name: items[i].kpName, count: 1 })
        }
      }
      groups.sort((a: KpGroup, b: KpGroup) => b.count - a.count)

      this.items = items
      this.kpGroups = groups
      this.knowledgePointCount = kpIds.length
      this.loading = false
    } catch (err) {
      console.error('加载错题本失败：' + JSON.stringify(err))
      this.loading = false
    }
  }

  private filteredItems(): WrongItem[] {
    if (this.filterKpId === '') {
      return this.items
    }
    return this.items.filter((item: WrongItem) => item.knowledgePointId === this.filterKpId)
  }

  private formatTime(timestamp: number): string {
    if (timestamp <= 0) {
      return ''
    }
    const date = new Date(timestamp)
    const month = date.getMonth() + 1
    const day = date.getDate()
    const hour = date.getHours()
    const minute = date.getMinutes()
    const mm = month < 10 ? '0' + month : '' + month
    const dd = day < 10 ? '0' + day : '' + day
    const hh = hour < 10 ? '0' + hour : '' + hour
    const mi = minute < 10 ? '0' + minute : '' + minute
    return mm + '-' + dd + ' ' + hh + ':' + mi
  }

  private startRedo(): void {
    if (this.filteredItems().length === 0) {
      promptAction.showToast({ message: '还没有错题' })
      return
    }
    AppStorage.setOrCreate('wrong_filter_kp', this.filterKpId)
    requestPracticeMode('wrong')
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

            Text('错题本')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')

          Column({ space: 6 }) {

            Text(this.items.length + ' 道错题')
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Text(this.items.length === 0
              ? '答错的题会自动收录到这里'
              : '涉及 ' + this.knowledgePointCount + ' 个知识点 · 按错误次数从多到少排列')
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
            .height(160)
            .justifyContent(FlexAlign.Center)
          } else if (this.filteredItems().length === 0) {
            Column({ space: 10 }) {
              Text('✓')
                .fontSize(30)
                .fontColor($r('app.color.c_on_primary'))
                .width(64)
                .height(64)
                .textAlign(TextAlign.Center)
                .backgroundColor($r('app.color.c_success'))
                .borderRadius(32)

              Text('暂时没有错题')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .margin({ top: 4 })

              Text('答错的题会自动进入这里，答对后自动移出')
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))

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
            Button(this.filterKpId === '' ? '开始重做（' + this.items.length + ' 题）' : '重做筛选出的 ' + this.filteredItems().length + ' 题')
              .width('100%')
              .height(48)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
              .borderRadius(14)
              .onClick(() => this.startRedo())

            // 按知识点筛选：错题本最常用的问题是"我在哪个点上一错再错"
            if (this.kpGroups.length > 1) {
              Scroll() {
                Row({ space: 8 }) {
                  Text('全部 ' + this.items.length)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.filterKpId === '' ? $r('app.color.c_card') : $r('app.color.c_primary'))
                    .backgroundColor(this.filterKpId === '' ? $r('app.color.c_primary') : $r('app.color.c_primary_soft'))
                    .borderRadius(14)
                    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                    .onClick(() => {
                      this.filterKpId = ''
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

                  ForEach(this.kpGroups, (group: KpGroup) => {
                    Text(group.name + ' ' + group.count)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.filterKpId === group.id ? $r('app.color.c_card') : $r('app.color.c_primary'))
                      .backgroundColor(this.filterKpId === group.id ? $r('app.color.c_primary') : $r('app.color.c_primary_soft'))
                      .borderRadius(14)
                      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                      .onClick(() => {
                        this.filterKpId = group.id
                      })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  }, (group: KpGroup) => group.id)
                }
                .padding({ left: 2, right: 2 })
              }
              .width('100%')
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
            }

            ForEach(this.filteredItems(), (item: WrongItem) => {
              Column({ space: 8 }) {
                Row() {
                  Text(item.kpName)
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_secondary'))
                    .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                    .backgroundColor($r('app.color.c_chip'))
                    .borderRadius(5)

                  Blank()

                  Text('错 ' + item.wrongCount + ' 次')
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_danger'))

                  Text(item.lastWrongText)
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_muted'))
                    .margin({ left: 8 })
                }
                .width('100%')

                Text(item.stem)
                  .fontSize(15)
                  .fontColor($r('app.color.c_text_strong'))
                  .lineHeight(22)
                  .width('100%')

                Text('正确答案：' + item.answer)
                  .fontSize(12)
                  .fontColor($r('app.color.c_success'))
                  .width('100%')
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.c_card'))
              .borderRadius(14)
              .alignItems(HorizontalAlign.Start)
            }, (item: WrongItem) => item.exerciseId + '-' + item.wrongCount)

            Text('答对后该题会从错题本移出；再次答错会累加错误次数。')
              .fontSize(11)
              .fontColor($r('app.color.c_text_muted'))
              .width('100%')
          }

          Blank().height(20)
        }
        .width('100%')
        .constraintSize({ minHeight: '100%' })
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
