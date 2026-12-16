import { router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { loadLlmConfig } from '../services/LlmConfigService'
import {
  LongSentenceAnalysis,
  SentencePart,
  parseLongSentence
} from '../algorithms/LongSentenceParser'
import { explainLongSentence, LlmResult } from '../services/LlmClient'
import { BottomNav } from '../components/BottomNav'

const SAMPLES: string[] = [
  'Although he was tired, he finished the report before midnight.',
  'To pass the exam, she studies every day.',
  'The book that I bought yesterday is interesting.'
]

@Entry
@Component
struct LongSentencePage {
  @State sentence: string = SAMPLES[0]
  @State hasAnalysis: boolean = false
  @State mainClause: string = ''
  @State subject: string = ''
  @State predicate: string = ''
  @State object: string = ''
  @State parts: SentencePart[] = []
  @State hints: string[] = []
  @State explanation: string = ''
  @State explanationSource: string = ''
  @State explanationMessage: string = ''
  @State explaining: boolean = false
  private lastAnalysis: LongSentenceAnalysis | undefined = undefined

  private parse(): void {
    const analysis = parseLongSentence(this.sentence)
    this.lastAnalysis = analysis
    this.hasAnalysis = true
    this.mainClause = analysis.mainClause
    this.subject = analysis.subject
    this.predicate = analysis.predicate
    this.object = analysis.object
    this.parts = analysis.parts
    this.hints = analysis.hints
    this.explanation = ''
    this.explanationSource = ''
    this.explanationMessage = ''
  }

  private async explain(): Promise<void> {
    if (this.lastAnalysis === undefined) {
      this.parse()
    }
    if (this.lastAnalysis === undefined) {
      return
    }
    this.explaining = true
    let result: LlmResult
    try {
      const context = getContext(this) as common.UIAbilityContext
      await loadLlmConfig(context)
      result = await explainLongSentence(this.lastAnalysis)
    } catch (err) {
      const error = err as Error
      result = {
        text: '生成讲解失败：' + error.message,
        source: 'error',
        message: '生成讲解失败'
      }
    }
    this.explanation = result.text
    this.explanationSource = result.source
    this.explanationMessage = result.message
    this.explaining = false
  }

  private sourceLabel(): string {
    if (this.explanationSource === 'cloud') {
      return '云端 LLM'
    }
    if (this.explanationSource === 'error') {
      return '生成失败'
    }
    return '离线规则'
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

            Text('长难句解析')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')

          Column({ space: 6 }) {

            Text('先拆骨架，再谈翻译')
              .fontSize(23)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Text('离线规则拆主干、从句与修饰；配置云端 LLM 后可切换更自然的讲解。断网也能演示。')
              .fontSize(12)
              .fontColor($r('app.color.c_text_secondary'))
              .lineHeight(18)
              .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          TextArea({
            text: this.sentence,
            placeholder: '粘贴一个英文长句…'
          })
            .width('100%')
            .height(96)
            .fontSize(13)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(12)
            .onChange((value: string) => {
              this.sentence = value
            })

          Row({ space: 8 }) {
            ForEach(SAMPLES, (sample: string, index: number) => {
              Text('例句 ' + (index + 1))
                .fontSize(10)
                .fontColor($r('app.color.c_primary'))
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .backgroundColor($r('app.color.c_primary_soft'))
                .borderRadius(8)
                .onClick(() => {
                  this.sentence = sample
                  this.parse()
                })
            }, (sample: string, index: number) => 'sample-' + index)
          }
          .width('100%')

          Row({ space: 10 }) {
            Button('解析句子')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .backgroundColor($r('app.color.c_primary'))
              .onClick(() => this.parse())

            Button(this.explaining ? '讲解中…' : 'AI 讲解')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .backgroundColor($r('app.color.c_success'))
              .enabled(!this.explaining)
              .onClick(() => {
                this.explain()
              })
          }
          .width('100%')

          if (this.hasAnalysis) {
            // 主干
            Column({ space: 8 }) {
              Row() {
                Text('句子主干')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_text_primary'))

                Blank()

                Text('离线规则')
                  .fontSize(9)
                  .fontColor($r('app.color.c_success'))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor($r('app.color.c_success_soft'))
                  .borderRadius(4)
              }
              .width('100%')

              Text('主语  ' + (this.subject === '' ? '未识别' : this.subject))
                .fontSize(13)
                .fontColor($r('app.color.c_steel'))
                .width('100%')

              Text('谓语  ' + (this.predicate === '' ? '未识别' : this.predicate))
                .fontSize(13)
                .fontColor($r('app.color.c_steel'))
                .width('100%')

              if (this.object !== '') {
                Text('宾语/补语  ' + this.object)
                  .fontSize(13)
                  .fontColor($r('app.color.c_steel'))
                  .width('100%')
              }

              Text('主句：' + this.mainClause)
                .fontSize(11)
                .fontColor($r('app.color.c_text_secondary'))
                .lineHeight(17)
                .width('100%')
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(14)
            .alignItems(HorizontalAlign.Start)

            // 从句/修饰
            if (this.parts.length > 0) {
              Column({ space: 10 }) {
                Text('从句与修饰（' + this.parts.length + '）')
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_text_primary'))
                  .width('100%')

                ForEach(this.parts, (part: SentencePart) => {
                  Column({ space: 4 }) {
                    Row() {
                      Text(part.role)
                        .fontSize(10)
                        .fontColor($r('app.color.c_primary'))
                        .fontWeight(FontWeight.Bold)

                      Blank()
                    }
                    .width('100%')

                    Text(part.text)
                      .fontSize(12)
                      .fontColor($r('app.color.c_text_primary'))
                      .width('100%')

                    Text(part.explanation)
                      .fontSize(10)
                      .fontColor($r('app.color.c_text_secondary'))
                      .lineHeight(16)
                      .width('100%')
                  }
                  .width('100%')
                  .padding(10)
                  .backgroundColor($r('app.color.c_surface_soft'))
                  .borderRadius(8)
                }, (part: SentencePart) => part.role + '-' + part.text)
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.c_card'))
              .borderRadius(14)
              .alignItems(HorizontalAlign.Start)
            }

            // 翻译提示
            Column({ space: 6 }) {
              Text('翻译顺序')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              ForEach(this.hints, (hint: string, index: number) => {
                Text((index + 1) + '. ' + hint)
                  .fontSize(11)
                  .fontColor($r('app.color.c_text_body'))
                  .lineHeight(17)
                  .width('100%')
              }, (hint: string, index: number) => 'hint-' + index)
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.c_warn_soft'))
            .borderRadius(14)
            .alignItems(HorizontalAlign.Start)

            // AI 讲解
            if (this.explanation !== '') {
              Column({ space: 6 }) {
                Row() {
                  Text('AI 讲解')
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_text_primary'))

                  Blank()

                  Text(this.sourceLabel())
                    .fontSize(9)
                    .fontColor(this.explanationSource === 'cloud'
                      ? $r('app.color.c_success') : $r('app.color.c_text_secondary'))
                }
                .width('100%')

                Text(this.explanation)
                  .fontSize(12)
                  .fontColor($r('app.color.c_steel'))
                  .lineHeight(19)
                  .width('100%')

                Text(this.explanationMessage)
                  .fontSize(9)
                  .fontColor($r('app.color.c_text_muted'))
                  .width('100%')
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.c_card'))
              .borderRadius(14)
              .alignItems(HorizontalAlign.Start)
            }
          }

          Text('云端 LLM 为可选项：在 LlmClient 配置 endpoint/key 后自动切换；失败会自动回退离线规则。')
            .fontSize(9)
            .fontColor($r('app.color.c_text_muted'))
            .lineHeight(15)
            .width('100%')

          Blank().height(20)
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 16 })
        .constraintSize({ minHeight: '100%' })
        .justifyContent(FlexAlign.Start)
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
