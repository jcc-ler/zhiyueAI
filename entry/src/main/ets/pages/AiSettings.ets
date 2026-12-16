/**
 * 知跃 AI - 模型连接设置
 *
 * 导师、Agent、长难句共用同一份配置。
 * API Key 不写进源码；保存时写入系统安全存储（AssetStoreKit）。
 */

import { promptAction, router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { MODEL_CONFIG } from '../config/ModelConfig'
import {
  getLlmConfig,
  isLlmConfigured,
  LlmConfigSaveResult,
  LlmTestResult,
  loadLlmConfig,
  saveLlmConfig,
  testLlmConnection
} from '../services/LlmConfigService'

@Entry
@Component
struct AiSettingsPage {
  @State apiBase: string = MODEL_CONFIG.apiBase
  @State model: string = MODEL_CONFIG.model
  @State apiKeyInput: string = ''
  @State hasSavedKey: boolean = false
  @State showKey: boolean = false
  @State working: boolean = false
  @State statusMessage: string = ''
  @State statusOk: boolean = false
  @State connectionText: string = ''

  aboutToAppear(): void {
    this.load()
  }

  onPageShow(): void {
    this.load()
  }

  private async load(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const config = await loadLlmConfig(context)
      this.apiBase = config.apiBase
      this.model = config.model
      this.hasSavedKey = config.apiKey.trim().length > 0
      this.apiKeyInput = ''
      this.connectionText = isLlmConfigured() ? '云端模型已配置' : '当前为本地工具模式'
    } catch (err) {
      this.connectionText = '读取配置失败'
    }
  }

  private effectiveApiKey(): string {
    const typed = this.apiKeyInput.trim()
    if (typed.length > 0) {
      return typed
    }
    return getLlmConfig().apiKey
  }

  private async testConnection(): Promise<void> {
    if (this.working) {
      return
    }
    this.working = true
    this.statusMessage = '正在测试连接…'
    this.statusOk = false
    try {
      const result: LlmTestResult = await testLlmConnection(
        this.apiBase, this.effectiveApiKey(), this.model)
      this.statusMessage = result.message
      this.statusOk = result.ok
      if (result.ok) {
        this.connectionText = '连接成功 · ' + result.latencyMs + ' ms'
      }
    } catch (err) {
      const error = err as Error
      this.statusMessage = '测试失败：' + error.message
      this.statusOk = false
    }
    this.working = false
  }

  private async save(): Promise<void> {
    if (this.working) {
      return
    }
    this.working = true
    this.statusMessage = '正在保存…'
    this.statusOk = false
    try {
      const context = getContext(this) as common.UIAbilityContext
      const keyToSave = this.effectiveApiKey()
      const result: LlmConfigSaveResult = await saveLlmConfig(
        context, this.apiBase, keyToSave, this.model)
      this.statusMessage = result.message
      this.statusOk = result.ok
      if (result.ok) {
        await this.load()
        this.hasSavedKey = keyToSave.length > 0
        this.connectionText = keyToSave.length > 0 ? '云端模型已保存' : '当前为本地工具模式'
        AppStorage.setOrCreate('llmConfigVersion', Date.now())
        promptAction.showToast({ message: 'AI 配置已保存' })
      }
    } catch (err) {
      const error = err as Error
      this.statusMessage = '保存失败：' + error.message
      this.statusOk = false
    }
    this.working = false
  }

  private async clearKey(): Promise<void> {
    if (this.working) {
      return
    }
    this.working = true
    try {
      const context = getContext(this) as common.UIAbilityContext
      const config = getLlmConfig()
      const result: LlmConfigSaveResult = await saveLlmConfig(
        context, config.apiBase, '', config.model)
      this.statusMessage = result.message
      this.statusOk = result.ok
      this.apiKeyInput = ''
      this.hasSavedKey = false
      this.connectionText = '当前为本地工具模式'
      AppStorage.setOrCreate('llmConfigVersion', Date.now())
      promptAction.showToast({ message: '已清除 API Key' })
    } catch (err) {
      this.statusMessage = '清除失败，请重试'
      this.statusOk = false
    }
    this.working = false
  }

  private fillOllamaExample(): void {
    this.apiBase = 'http://127.0.0.1:11434/v1'
    this.model = 'qwen2.5:1.5b'
    if (!this.hasSavedKey) {
      this.apiKeyInput = 'ollama'
    }
    this.statusMessage = '已填入本机 Ollama 示例。真机/模拟器需先执行 hdc rport tcp:11434 tcp:11434。'
    this.statusOk = false
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(32)
          .fontColor($r('app.color.c_text_primary'))
          .width(40)
          .onClick(() => router.back())

        Column({ space: 2 }) {
          Text('AI 模型设置')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))
          Text('导师 / Agent / 长难句共用这一份配置')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 8 })
      }
      .width('100%')
      .padding({ left: 14, right: 18, top: 14, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text('●')
                .fontSize(9)
                .fontColor(this.hasSavedKey ? $r('app.color.c_success') : $r('app.color.c_warn'))
              Text(this.connectionText)
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
              Blank()
              Text('本机 Ollama 示例')
                .fontSize(10)
                .fontColor($r('app.color.c_primary'))
                .onClick(() => this.fillOllamaExample())
            }
            .width('100%')

            Text('启用云端后，当前提问和必要的题库/学习资料摘要会发送给模型提供方；BKT、作答记录、错题本仍保存在本机。API Key 不进入源码、Git 或 HAP。')
              .fontSize(11)
              .lineHeight(17)
              .fontColor($r('app.color.c_text_secondary'))
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(14)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 6 }) {
            Text('API 地址（Base URL）')
              .fontSize(12)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')
            TextInput({ text: this.apiBase, placeholder: 'https://api.deepseek.com/v1' })
              .width('100%')
              .height(44)
              .fontSize(13)
              .backgroundColor($r('app.color.c_surface_soft'))
              .borderRadius(10)
              .onChange((value: string) => {
                this.apiBase = value
              })
            Text('需包含 /v1；云端必须是 https。仅本地调试允许 http://127.0.0.1 / localhost。')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(14)

          Column({ space: 6 }) {
            Text('模型名称')
              .fontSize(12)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')
            TextInput({ text: this.model, placeholder: 'deepseek-chat' })
              .width('100%')
              .height(44)
              .fontSize(13)
              .backgroundColor($r('app.color.c_surface_soft'))
              .borderRadius(10)
              .onChange((value: string) => {
                this.model = value
              })
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(14)

          Column({ space: 6 }) {
            Row() {
              Text('API Key')
                .fontSize(12)
                .fontColor($r('app.color.c_text_primary'))
              if (this.hasSavedKey) {
                Text('已保存')
                  .fontSize(10)
                  .fontColor($r('app.color.c_success'))
                  .margin({ left: 8 })
              }
              Blank()
              Text(this.showKey ? '隐藏' : '显示')
                .fontSize(11)
                .fontColor($r('app.color.c_primary'))
                .onClick(() => {
                  this.showKey = !this.showKey
                })
            }
            .width('100%')

            TextInput({
              text: this.apiKeyInput,
              placeholder: this.hasSavedKey ? '已保存，留空表示继续使用原 Key' : '填入 API Key'
            })
              .width('100%')
              .height(44)
              .fontSize(13)
              .type(this.showKey ? InputType.Normal : InputType.Password)
              .backgroundColor($r('app.color.c_surface_soft'))
              .borderRadius(10)
              .onChange((value: string) => {
                this.apiKeyInput = value
              })
            Text('Key 写入系统安全存储；如需更换，填入新 Key 后保存。')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(14)

          if (this.statusMessage.length > 0) {
            Text(this.statusMessage)
              .fontSize(11)
              .lineHeight(17)
              .fontColor(this.statusOk ? $r('app.color.c_success') : $r('app.color.c_warn'))
              .width('100%')
              .padding(12)
              .backgroundColor(this.statusOk ? $r('app.color.c_success_soft') : $r('app.color.c_warn_soft'))
              .borderRadius(10)
          }

          Row({ space: 10 }) {
            Button(this.working ? '处理中…' : '测试连接')
              .layoutWeight(1)
              .height(44)
              .fontSize(13)
              .backgroundColor($r('app.color.c_primary_soft'))
              .fontColor($r('app.color.c_primary'))
              .enabled(!this.working)
              .onClick(() => {
                this.testConnection()
              })

            Button(this.working ? '处理中…' : '保存')
              .layoutWeight(1)
              .height(44)
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .backgroundColor($r('app.color.c_primary'))
              .fontColor($r('app.color.c_on_primary'))
              .enabled(!this.working)
              .onClick(() => {
                this.save()
              })
          }
          .width('100%')

          if (this.hasSavedKey) {
            Text('清除已保存的 API Key')
              .fontSize(12)
              .fontColor($r('app.color.c_danger'))
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 10, bottom: 10 })
              .onClick(() => {
                this.clearKey()
              })
          }

          Text('本地 Ollama 演示：电脑运行 Ollama 后，执行 hdc rport tcp:11434 tcp:11434，再使用上方“本机 Ollama 示例”。模型名以 ollama list 为准。')
            .fontSize(10)
            .lineHeight(16)
            .fontColor($r('app.color.c_text_muted'))
            .width('100%')
            .margin({ bottom: 20 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }
}
