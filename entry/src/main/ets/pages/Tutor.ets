/**
 * 知跃 AI - AI 学习 Agent
 *
 * 界面显式呈现：意图 → 工具计划 → 工具执行 → 结果 → 可执行动作。
 * 没有云端模型时走本地工具模式；接口失败时由服务层自动降级。
 */

import { promptAction, router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import {
  AgentAction,
  AgentReply,
  AgentStep,
  runAgentTurn
} from '../services/AgentService'
import {
  AgentChatMessage,
  AGENT_DEFAULT_ITEM_COUNT,
  AGENT_MAX_HISTORY_MESSAGES
} from '../services/AgentPlanner'
import { isLlmConfigured, loadLlmConfig } from '../services/LlmConfigService'
import { TutorEvidence, TutorReference } from '../services/TutorService'
import { requestAgentPractice, requestPracticeMode } from '../services/PracticeService'

interface ChatMessage {
  id: string
  role: string
  text: string
  refs: TutorReference[]
  evidences: TutorEvidence[]
  steps: AgentStep[]
  source: string
  action?: AgentAction
}

@Component
export struct Tutor {
  @State messages: ChatMessage[] = [
    {
      id: 'welcome',
      role: 'assistant',
      text: '我是知跃 AI 学习 Agent。我会先理解你的目标，再调用学习画像、错题、到期复习和题库工具，最后给出今天能直接执行的下一步。',
      refs: [],
      evidences: [],
      steps: [],
      source: ''
    }
  ]
  @State inputText: string = ''
  @State thinking: boolean = false
  @State modeLabel: string = '本地工具模式 · 可离线'
  @State configured: boolean = false
  @State expandedId: string = ''
  @StorageLink('llmConfigVersion') @Watch('onLlmConfigChanged') llmConfigVersion: number = 0

  private scroller: Scroller = new Scroller()
  private messageSeq: number = 0

  private quickQuestions: string[] = [
    '我下周考四级，今天只有20分钟，错题有点多，先练什么？',
    '我的错题怎么办',
    '先补语法，再给我3题',
    '现在完成时怎么判断'
  ]

  aboutToAppear(): void {
    this.refreshMode()
  }

  onLlmConfigChanged(): void {
    this.refreshMode()
  }

  private async refreshMode(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      await loadLlmConfig(context)
    } catch (err) {
      // 读取失败时维持当前模式
    }
    this.configured = isLlmConfigured()
    this.modeLabel = this.configured
      ? '云端模型已配置 · 可按需降级'
      : '本地工具模式 · 可离线'
  }

  private sourceLabel(source: string): string {
    if (source === 'cloud') {
      return '云端 Agent · 模型规划并回答'
    }
    if (source === 'hybrid') {
      return '云端模型规划 · 本地工具回答'
    }
    return '本地工具 · 可离线'
  }

  private nextId(): string {
    this.messageSeq++
    return Date.now().toString() + '-' + this.messageSeq
  }

  private historyForAgent(): AgentChatMessage[] {
    const history: AgentChatMessage[] = []
    let count = 0
    for (let i = this.messages.length - 1; i >= 0 && count < AGENT_MAX_HISTORY_MESSAGES; i--) {
      const item = this.messages[i]
      if (item.role === 'user' || item.role === 'assistant') {
        history.unshift({ role: item.role, text: item.text })
        count++
      }
    }
    return history
  }

  private async send(): Promise<void> {
    await this.sendText(this.inputText)
  }

  private async sendText(raw: string): Promise<void> {
    const question = raw.trim()
    if (question.length === 0 || this.thinking) {
      return
    }

    const history = this.historyForAgent()
    const withUser: ChatMessage[] = this.messages.slice()
    withUser.push({
      id: this.nextId(),
      role: 'user',
      text: question,
      refs: [],
      evidences: [],
      steps: [],
      source: ''
    })
    this.messages = withUser
    this.inputText = ''
    this.thinking = true
    this.scrollToBottom()

    try {
      const context = getContext(this) as common.UIAbilityContext
      await loadLlmConfig(context)
      this.configured = isLlmConfigured()
      const reply: AgentReply = await runAgentTurn(context, question, history)
      const replyId = this.nextId()
      const withReply: ChatMessage[] = this.messages.slice()
      withReply.push({
        id: replyId,
        role: 'assistant',
        text: reply.text,
        refs: reply.references,
        evidences: reply.evidences,
        steps: reply.steps,
        source: reply.source,
        action: reply.action
      })
      this.messages = withReply
      this.expandedId = replyId
      this.modeLabel = this.sourceLabel(reply.source)
      this.configured = isLlmConfigured()
    } catch (err) {
      const error = err as Error
      const failed: ChatMessage[] = this.messages.slice()
      failed.push({
        id: this.nextId(),
        role: 'assistant',
        text: '这次 Agent 执行失败（' + error.message + '）。可以换个说法，或点右上角「配置」检查模型连接；本地工具仍可使用。',
        refs: [],
        evidences: [],
        steps: [],
        source: 'local'
      })
      this.messages = failed
      this.modeLabel = '本地工具模式 · 可离线'
    } finally {
      this.thinking = false
      this.scrollToBottom()
    }
  }

  private runAction(action: AgentAction): void {
    if (action.kind === 'practice') {
      requestAgentPractice({
        itemCount: action.itemCount > 0 ? action.itemCount : AGENT_DEFAULT_ITEM_COUNT,
        domain: action.domain
      })
      requestPracticeMode('agent')
      router.pushUrl({ url: 'pages/Practice' }).catch((err: Error) => {
        promptAction.showToast({ message: '打开练习失败：' + err.message })
      })
      return
    }
    if (action.kind === 'wrong') {
      AppStorage.setOrCreate('wrong_filter_kp', '')
      requestPracticeMode('wrong')
      router.pushUrl({ url: 'pages/Practice' }).catch((err: Error) => {
        promptAction.showToast({ message: '打开错题重做失败：' + err.message })
      })
      return
    }
    if (action.kind === 'review') {
      router.pushUrl({ url: 'pages/ReviewCenter' }).catch((err: Error) => {
        promptAction.showToast({ message: '打开复习中心失败：' + err.message })
      })
    }
  }

  private scrollToBottom(): void {
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom)
    }, 80)
  }

  private toggleSteps(messageId: string): void {
    this.expandedId = this.expandedId === messageId ? '' : messageId
  }

  private resetConversation(): void {
    if (this.thinking) {
      return
    }
    this.messages = [
      {
        id: 'welcome-' + Date.now().toString(),
        role: 'assistant',
        text: '我是知跃 AI 学习 Agent。我会先理解你的目标，再调用学习画像、错题、到期复习和题库工具，最后给出今天能直接执行的下一步。',
        refs: [],
        evidences: [],
        steps: [],
        source: ''
      }
    ]
    this.expandedId = ''
    this.inputText = ''
    this.scrollToBottom()
  }

  /**
   * 点开依据可以核验原始材料（题干、选项、标准答案、解析、内容版本）。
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

  @Builder
  StepRow(step: AgentStep) {
    Row({ space: 7 }) {
      Text(step.ok ? '✓' : '!')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(step.ok ? $r('app.color.c_success') : $r('app.color.c_danger'))
        .width(16)
        .textAlign(TextAlign.Center)

      Column({ space: 2 }) {
        Text(step.title)
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.c_text_primary'))
          .width('100%')

        Text(step.detail)
          .fontSize(10)
          .lineHeight(14)
          .fontColor($r('app.color.c_text_secondary'))
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (step.durationMs > 0) {
        Text(step.durationMs + 'ms')
          .fontSize(9)
          .fontColor($r('app.color.c_text_muted'))
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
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

          Text('理解目标 → 调用学习工具 → 给出可执行下一步')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 6 }) {
          Text('新对话')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor($r('app.color.c_surface_soft'))
            .borderRadius(12)
            .onClick(() => {
              this.resetConversation()
            })

          Text('配置')
            .fontSize(11)
            .fontColor($r('app.color.c_primary'))
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor($r('app.color.c_primary_soft'))
            .borderRadius(12)
            .onClick(() => {
              router.pushUrl({ url: 'pages/AiSettings' }).catch((err: Error) => {
                promptAction.showToast({ message: '打开设置失败：' + err.message })
              })
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })

      // 模式提示
      Row({ space: 6 }) {
        Text('●')
          .fontSize(8)
          .fontColor(this.modeLabel.indexOf('云端') === 0
            ? $r('app.color.c_success')
            : $r('app.color.c_warn'))

        Text(this.modeLabel)
          .fontSize(10)
          .fontColor($r('app.color.c_text_secondary'))

        Blank()

        Text('点击消息中的「执行轨迹」查看工具调用')
          .fontSize(9)
          .fontColor($r('app.color.c_text_muted'))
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

              Column({ space: 7 }) {
                if (message.role !== 'user' && message.source.length > 0) {
                  Text(this.sourceLabel(message.source))
                    .fontSize(9)
                    .fontColor($r('app.color.c_text_muted'))
                    .width('100%')
                }

                if (message.role !== 'user' && message.steps.length > 0) {
                  Column({ space: 4 }) {
                    Row() {
                      Text('Agent 执行轨迹 · ' + message.steps.length + ' 步')
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(
                          this.expandedId === message.id
                            ? $r('app.color.c_primary')
                            : $r('app.color.c_text_secondary'))
                      Blank()
                      Text(this.expandedId === message.id ? '收起 ⌃' : '展开 ⌄')
                        .fontSize(9)
                        .fontColor($r('app.color.c_text_muted'))
                    }
                    .width('100%')

                    if (this.expandedId === message.id) {
                      ForEach(message.steps, (step: AgentStep, stepIndex: number) => {
                        this.StepRow(step)
                      }, (step: AgentStep, stepIndex: number) => message.id + '-step-' + stepIndex)
                    }
                  }
                  .width('100%')
                  .padding(9)
                  .backgroundColor($r('app.color.c_surface_soft'))
                  .borderRadius(10)
                  .onClick(() => {
                    this.toggleSteps(message.id)
                  })
                }

                Text(message.text)
                  .fontSize(13)
                  .lineHeight(20)
                  .fontColor(message.role === 'user' ? $r('app.color.c_card') : $r('app.color.c_steel'))

                if (message.role !== 'user' && message.action !== undefined) {
                  Button(message.action.label)
                    .height(38)
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_on_primary'))
                    .backgroundColor($r('app.color.c_primary'))
                    .borderRadius(10)
                    .onClick(() => {
                      this.runAction(message.action as AgentAction)
                    })
                }

                // 把回答依据摊开给用户看，没有依据时不显示任何“伪引用”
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
              .constraintSize({ maxWidth: '86%' })

              if (message.role !== 'user') {
                Blank()
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (message: ChatMessage, index: number) => message.id)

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
              Text('正在理解目标、调用学习工具…')
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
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
            Text(index === 0 ? '20 分钟先练什么' :
              (index === 1 ? '我的错题怎么办' :
                (index === 2 ? '补语法 · 3 题' : '现在完成时怎么判断')))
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
        TextInput({ text: this.inputText, placeholder: '说出你的目标、时间或问题…' })
          .layoutWeight(1)
          .height(44)
          .fontSize(13)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(12)
          .padding({ left: 12, right: 12 })
          .enabled(!this.thinking)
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
