/**
 * AI 导师 / 答疑
 *
 * 当前是"本地知识库模式"：从题库与知识点中检索并讲解，可离线演示。
 * 接入大模型后，只需替换 services/TutorService.askTutor 的实现。
 */

import { promptAction, router } from '@kit.ArkUI'
import {
  askTutor,
  isRemoteTutorEnabled,
  TutorEvidence,
  TutorReference
} from '../services/TutorService'

interface ChatMessage {
  role: string
  text: string
  // P1-08：这条回答的依据（题目/知识点），空数组表示没有检索到
  refs: TutorReference[]
  // P1-04：完整证据，点开可核验题干、选项、答案与解析
  evidences: TutorEvidence[]
}

@Component
export struct Tutor {
  @State messages: ChatMessage[] = [
    {
      role: 'assistant',
      text: '我是你的 AI 导师。可以发原题、问语法点，也可以说「我的错题」，我来告诉你下一步练什么。',
      refs: [],
      evidences: []
    }
  ]
  @State inputText: string = ''
  @State thinking: boolean = false
  @State modeLabel: string = '本地知识库模式'

  private scroller: Scroller = new Scroller()

  private quickQuestions: string[] = [
    '现在完成时怎么判断',
    '这道题为什么错',
    '我的错题该怎么办',
    '怎么安排复习'
  ]

  aboutToAppear(): void {
    this.modeLabel = isRemoteTutorEnabled()
      ? '大模型已接入 · 失败自动回退'
      : '离线问答 · 已就绪'
  }

  private async send(): Promise<void> {
    await this.sendText(this.inputText)
  }

  private async sendText(raw: string): Promise<void> {
    const question = raw.trim()
    if (question.length === 0 || this.thinking) {
      return
    }

    const withUser: ChatMessage[] = this.messages.slice()
    withUser.push({ role: 'user', text: question, refs: [], evidences: [] })
    this.messages = withUser
    this.inputText = ''
    this.thinking = true
    this.scrollToBottom()

    // 兜底：问答链路异常时也要把 thinking 复位，否则输入框会永久卡住
    try {
      const reply = await askTutor(question)
      const withReply: ChatMessage[] = this.messages.slice()
      withReply.push({
        role: 'assistant',
        text: reply.text,
        refs: reply.references,
        evidences: reply.evidences
      })
      this.messages = withReply
    } catch (err) {
      const failed: ChatMessage[] = this.messages.slice()
      failed.push({
        role: 'assistant',
        text: '这次没答上来（' + (err instanceof Error ? err.message : '未知错误') + '）。可以换个问法，或点下面「我的错题」我按错题给你排下一步。',
        refs: [],
        evidences: []
      })
      this.messages = failed
    } finally {
      this.thinking = false
      this.scrollToBottom()
    }
  }

  private scrollToBottom(): void {
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom)
    }, 80)
  }

  /**
   * P1-04：点开依据可以核验原始材料（题干、选项、标准答案、解析、内容版本）。
   * 找不到对应证据时不编造，直接提示。
   */
  private showEvidence(message: ChatMessage, ref: TutorReference): void {
    let found: TutorEvidence | undefined = undefined
    for (let i = 0; i < message.evidences.length; i++) {
      const item = message.evidences[i]
      if (item.id === ref.id && item.kind === ref.kind) {
        found = item
      }
    }
    if (found === undefined) {
      promptAction.showToast({ message: '这条引用没有可展开的原文' })
      return
    }
    let text = ''
    if (found.kind === 'exercise') {
      text = '知识点：' + found.knowledgePointName + '\n\n' + found.stem +
        '\n\n选项：' + found.options.join(' / ') +
        '\n标准答案：' + found.answerText +
        '\n解析：' + found.explanation
    } else {
      text = '知识点：' + found.knowledgePointName + '\n\n' + found.explanation
    }
    text = text + '\n\n内容版本：' + found.contentVersion
    AlertDialog.show({
      title: '回答依据',
      message: text,
      autoCancel: true,
      primaryButton: {
        value: '关闭',
        action: () => {
        }
      }
    })
  }

  build() {
    Column() {
      // 顶部导航
      Row() {
        Column() {
          Text('AI 导师')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text('讲解题目、定位考点、给出下一步')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 18, top: 14, bottom: 10 })

      // 模式提示
      Row({ space: 6 }) {
        Text('●')
          .fontSize(8)
          .fontColor($r('app.color.c_success'))

        Text(this.modeLabel)
          .fontSize(10)
          .fontColor($r('app.color.c_text_secondary'))
      }
      .width('100%')
      .padding({ left: 18, right: 18, bottom: 8 })

      // 对话区
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          ForEach(this.messages, (message: ChatMessage, index: number) => {
            Row() {
              if (message.role === 'user') {
                Blank()
              }

              Column({ space: 6 }) {
                Text(message.text)
                  .fontSize(13)
                  .lineHeight(20)
                  .fontColor(message.role === 'user' ? $r('app.color.c_card') : $r('app.color.c_steel'))

                // P1-08：把回答依据摊开给用户看，没有依据时不显示任何"伪引用"
                if (message.role !== 'user' && message.refs.length > 0) {
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text('依据')
                        .fontSize(9)
                        .fontColor($r('app.color.c_text_secondary'))

                      ForEach(message.refs, (ref: TutorReference, refIndex: number) => {
                        Text(ref.kind === 'exercise' ? '题目 ' + (refIndex + 1) : '知识点')
                          .fontSize(9)
                          .fontColor($r('app.color.c_primary'))
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .backgroundColor($r('app.color.c_primary_soft'))
                          .borderRadius(4)
                          .onClick(() => {
                            this.showEvidence(message, ref)
                          })
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      }, (ref: TutorReference, refIndex: number) => ref.id + refIndex)

                      Text('点击核验')
                        .fontSize(9)
                        .fontColor($r('app.color.c_text_muted'))
                    }
                    .width('100%')
                  }
                  .width('100%')
                }
              }
              .alignItems(HorizontalAlign.Start)
              .padding(12)
              .backgroundColor(message.role === 'user' ? $r('app.color.c_primary') : $r('app.color.c_card'))
              .borderRadius(14)
              .constraintSize({ maxWidth: '82%' })

              if (message.role !== 'user') {
                Blank()
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (message: ChatMessage, index: number) => index + '-' + message.role)

          // 空态：别让用户面对一整屏空白，直接给能点的问题
          if (this.messages.length <= 1) {
            Column({ space: 8 }) {
              Text('可以这样问')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
                .width('100%')

              ForEach(this.quickQuestions, (question: string, index: number) => {
                Row() {
                  Text(question)
                    .fontSize(13)
                    .fontColor($r('app.color.c_primary'))
                    .layoutWeight(1)

                  Text('›')
                    .fontSize(14)
                    .fontColor($r('app.color.c_border_soft'))
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .backgroundColor($r('app.color.c_card'))
                .borderRadius(12)
                .onClick(() => {
                  this.sendText(question)
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              }, (question: string, index: number) => 'empty-' + index)
            }
            .width('100%')
            .margin({ top: 2 })
          }

          if (this.thinking) {
            Row() {
              Text('正在思考…')
                .fontSize(12)
                .fontColor($r('app.color.c_text_muted'))
                .padding(12)
                .backgroundColor($r('app.color.c_card'))
                .borderRadius(14)
              Blank()
            }
            .width('100%')
          }

          Blank().height(8)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)

      // 快捷提问：对话开始后才出现，空态已用上方引导卡
      if (this.messages.length > 1) {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.quickQuestions, (question: string, index: number) => {
          Text(question)
            .fontSize(11)
            .fontColor($r('app.color.c_primary'))
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor($r('app.color.c_primary_soft'))
            .borderRadius(14)
            .margin({ right: 8, top: 6 })
            .onClick(() => {
              this.sendText(question)
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        }, (question: string, index: number) => question + index)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      }

      // 输入区
      Row({ space: 10 }) {
        TextInput({ text: this.inputText, placeholder: '输入题目或问题…' })
          .layoutWeight(1)
          .height(44)
          .fontSize(13)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(12)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.inputText = value
          })
          .onSubmit(() => {
            this.send()
          })

        Button('发送')
          .width(64)
          .height(44)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .backgroundColor($r('app.color.c_primary'))
          .borderRadius(12)
          .enabled(!this.thinking)
          .onClick(() => {
            this.send()
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 14 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }
}
