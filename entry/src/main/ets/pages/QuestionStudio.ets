/**
 * 题库工坊
 *
 * 离线看题库：知识点覆盖、题量分布、生成/校验报告与样本预览。
 * 大模型出题采用"离线批量生成 -> 校验 -> 入库"的方式，
 * 本页就是这条流水线的质检台。
 */

import { router } from '@kit.ArkUI'
import {
  Exercise,
  getExerciseBankSize,
  getExercisesForKnowledgePoint,
  getGenerationReport
} from '../models/ExerciseBank'
import { GenerationRejection } from '../algorithms/QuestionGenerator'
import { KNOWLEDGE_POINTS } from '../models/KnowledgeCatalog'
import { BottomNav } from '../components/BottomNav'

interface PointStat {
  id: string
  name: string
  shortName: string
  count: number
}

const COVERAGE_TARGET: number = 5

@Entry
@Component
struct QuestionStudio {
  @State stats: PointStat[] = []
  @State bankSize: number = 0
  @State coveredCount: number = 0
  @State generated: number = 0
  @State accepted: number = 0
  @State rejected: number = 0
  @State rejectSamples: GenerationRejection[] = []
  @State rejectBreakdown: string = ''
  @State selectedIndex: number = 0
  @State samples: Exercise[] = []

  aboutToAppear(): void {
    this.loadData()
  }

  private loadData(): void {
    const list: PointStat[] = []
    let covered = 0
    for (let i = 0; i < KNOWLEDGE_POINTS.length; i++) {
      const point = KNOWLEDGE_POINTS[i]
      const count = getExercisesForKnowledgePoint(point.id).length
      list.push({
        id: point.id,
        name: point.name,
        shortName: point.shortName,
        count: count
      })
      if (count >= COVERAGE_TARGET) {
        covered += 1
      }
    }
    this.stats = list
    this.coveredCount = covered
    this.bankSize = getExerciseBankSize()

    const report = getGenerationReport()
    this.generated = report.generated
    this.accepted = report.accepted
    this.rejected = report.rejected
    // 拒绝原因分类（结构/语法/重复）：从学习报告搬过来的那一行，放在这里更对口
    const reasonCount = (key: string): number => {
      const value = report.byReason[key]
      return value === undefined ? 0 : value
    }
    this.rejectBreakdown = '结构 ' + reasonCount('structure') +
      ' · 语法 ' + reasonCount('grammar') +
      ' · 重复 ' + reasonCount('duplicate')

    const samples: GenerationRejection[] = []
    for (let i = 0; i < report.samples.length && i < 3; i++) {
      samples.push(report.samples[i])
    }
    this.rejectSamples = samples

    this.selectPoint(0)
  }

  private selectPoint(index: number): void {
    this.selectedIndex = index
    const pool = getExercisesForKnowledgePoint(KNOWLEDGE_POINTS[index].id)
    const preview: Exercise[] = []
    for (let i = 0; i < pool.length && i < 3; i++) {
      preview.push(pool[i])
    }
    this.samples = preview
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
          Text('题库工坊')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text('题量覆盖 · 生成质检 · 样本预览')
            .margin({ bottom: 2 })

          Text('题目由本地模板离线生成，再经三层规则校验；这里能看到被拒的坏题长什么样。')
            .fontSize(11)
            .fontColor($r('app.color.c_text_muted'))
            .lineHeight(16)
            .width('100%')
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
        Column({ space: 16 }) {
          // 概览
          Row({ space: 10 }) {
            Column() {
              Text(this.bankSize.toString())
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))

              Text('题库总量')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
                .margin({ top: 4 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)

            Column() {
              Text(this.coveredCount + ' / ' + this.stats.length)
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_success'))

              Text('覆盖知识点')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
                .margin({ top: 4 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)

            Column() {
              Text(this.accepted.toString())
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_warn'))

              Text('生成通过')
                .fontSize(10)
                .fontColor($r('app.color.c_text_secondary'))
                .margin({ top: 4 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)

          // 知识点覆盖
          Column({ space: 10 }) {
            Row() {
              Text('知识点覆盖')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('目标 ≥ ' + COVERAGE_TARGET + ' 题')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')

            ForEach(this.stats, (stat: PointStat, index: number) => {
              Column({ space: 6 }) {
                Row() {
                  Text(stat.name)
                    .fontSize(12)
                    .fontWeight(this.selectedIndex === index
                      ? FontWeight.Bold : FontWeight.Regular)
                    .fontColor(this.selectedIndex === index ? $r('app.color.c_primary') : $r('app.color.c_steel'))

                  Blank()

                  Text(stat.count + ' 题')
                    .fontSize(11)
                    .fontColor(stat.count >= COVERAGE_TARGET ? $r('app.color.c_success') : $r('app.color.c_warn'))
                }
                .width('100%')

                Progress({
                  value: stat.count > 10 ? 10 : stat.count,
                  total: 10,
                  type: ProgressType.Linear
                })
                  .color(stat.count >= COVERAGE_TARGET ? $r('app.color.c_success') : '#F59E0B')
                  .backgroundColor($r('app.color.c_surface_soft'))
                  .height(5)
                  .borderRadius(4)
              }
              .width('100%')
              .padding({ top: 6, bottom: 6 })
              .onClick(() => {
                this.selectPoint(index)
              })
            }, (stat: PointStat) => stat.id)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)

          // 样本预览
          Column({ space: 10 }) {
            Row() {
              Text('样本预览')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text(KNOWLEDGE_POINTS[this.selectedIndex].shortName)
                .fontSize(10)
                .fontColor($r('app.color.c_primary'))
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .backgroundColor($r('app.color.c_primary_soft'))
                .borderRadius(10)
            }
            .width('100%')

            if (this.samples.length === 0) {
              Text('该知识点暂时没有题目')
                .fontSize(12)
                .fontColor($r('app.color.c_text_muted'))
                .width('100%')
            } else {
              ForEach(this.samples, (exercise: Exercise) => {
                Column({ space: 6 }) {
                  Row() {
                    Text('难度 ' + exercise.difficulty)
                      .fontSize(9)
                      .fontColor($r('app.color.c_text_secondary'))
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor($r('app.color.c_chip'))
                      .borderRadius(4)

                    Blank()

                    Text(exercise.id)
                      .fontSize(9)
                      .fontColor($r('app.color.c_border_soft'))
                  }
                  .width('100%')

                  Text(exercise.stem)
                    .fontSize(12)
                    .fontColor($r('app.color.c_steel'))
                    .width('100%')

                  Text('答案：' + exercise.options[exercise.answerIndex])
                    .fontSize(11)
                    .fontColor($r('app.color.c_success'))
                    .width('100%')

                  Text(exercise.explanation)
                    .fontSize(10)
                    .fontColor($r('app.color.c_text_muted'))
                    .maxLines(2)
                    .width('100%')
                }
                .width('100%')
                .padding(10)
                .backgroundColor($r('app.color.c_surface_soft'))
                .borderRadius(10)
              }, (exercise: Exercise) => exercise.id)
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)

          // 生成质检
          Column({ space: 10 }) {
            Text('生成质检报告')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            Text('生成 ' + this.generated + ' 题 · 通过 ' + this.accepted +
              ' 题 · 拒绝 ' + this.rejected + ' 题')
              .fontSize(12)
              .fontColor($r('app.color.c_text_body'))
              .width('100%')

            if (this.rejected > 0) {
              Text('拒绝原因：' + this.rejectBreakdown)
                .fontSize(11)
                .fontColor($r('app.color.c_text_secondary'))
                .width('100%')
            }

            if (this.rejectSamples.length > 0) {
              ForEach(this.rejectSamples, (sample: GenerationRejection, index: number) => {
                Column({ space: 3 }) {
                  Text('✗ ' + sample.reason)
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.c_danger'))
                    .width('100%')

                  if (sample.detail !== sample.reason) {
                    Text(sample.detail)
                      .fontSize(10)
                      .fontColor($r('app.color.c_text_muted'))
                      .maxLines(2)
                      .width('100%')
                  }
                }
                .width('100%')
                .padding(9)
                .backgroundColor($r('app.color.c_danger_soft'))
                .borderRadius(8)
              }, (sample: GenerationRejection, index: number) => index + '-' + sample.id)
            } else {
              Text('当前没有校验失败样本')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
                .width('100%')
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)

          // 离线生成流程
          Column({ space: 8 }) {
            Text('大模型题库 · 离线流水线')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            Text('1. 按知识点批量生成题目与解析')
              .fontSize(11)
              .fontColor($r('app.color.c_text_body'))
              .width('100%')

            Text('2. 结构校验：选项、答案、知识点白名单')
              .fontSize(11)
              .fontColor($r('app.color.c_text_body'))
              .width('100%')

            Text('3. 去重与难度校准，拒绝不合格样本')
              .fontSize(11)
              .fontColor($r('app.color.c_text_body'))
              .width('100%')

            Text('4. 抽样复核后打包进内置题库，App 运行时零网络')
              .fontSize(11)
              .fontColor($r('app.color.c_text_body'))
              .width('100%')

            Text('当前版本使用内置题 + 规则生成；接入模型后只需向这条流水线补充生成源。')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .lineHeight(16)
              .width('100%')
              .margin({ top: 4 })
          }
          .width('100%')
          .padding(16)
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

      BottomNav({ active: '报告' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }
}
