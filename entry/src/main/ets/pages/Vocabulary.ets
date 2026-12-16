import { promptAction, router } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit'
import { answerFeedback } from '../common/Feedback';
import type { textToSpeech } from '@kit.CoreSpeechKit';
import {
  VocabResult,
  VOCAB_TOPICS,
  VocabTopic,
  WordItem,
  VOCAB_PREFS_NAME,
  VOCAB_DONE_DATE_KEY,
  VOCAB_LAST_RESULT_KEY,
  getTodayString
} from '../models/VocabularyData';
import { LearningEvent } from '../models/LearningModels';
import { saveLearningEvent } from '../services/LearningDataService';
import {
  aggregateVocabularyMastery,
  getBKTState,
  getVocabularyWordState,
  getVocabularyWordStates,
  updateVocabularyWord,
  VocabularyWordState
} from '../algorithms/BKTService';
import { VOCAB_ACADEMIC_CORE } from '../models/KnowledgeCatalog';

@Entry
@Component
struct Vocabulary {
  @State currentIndex: number = 0
  @State flipped: boolean = false
  @State flipAngle: number = 0
  private flipping: boolean = false
  @State knownCount: number = 0
  @State unknownCount: number = 0
  @State finished: boolean = false
  @State masteryProbability: number = 0.2
  @State wordMastery: number = 0.2
  @State wordAttempts: number = 0
  // 当前词书下标：词书之间共享 VOCAB_ACADEMIC_CORE 的 BKT，页面单独展示"本词书"聚合
  @State topicIndex: number = 0
  @State topicMastery: number = 0.2
  private unknownWords: string[] = []
  private ttsEngine: textToSpeech.TextToSpeechEngine | undefined = undefined
  private ttsApi: ESObject | undefined = undefined
  private ttsCreating: boolean = false
  private pageAlive: boolean = true

  aboutToAppear(): void {
    this.loadTts()
    this.loadMastery()
  }

  // 读取"词汇"知识点当前的 BKT 掌握度，并单独聚合当前词书
  private async loadMastery(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const state = await getBKTState(context, VOCAB_ACADEMIC_CORE)
      this.masteryProbability = state.masteryProbability
      await this.loadTopicMastery()
      await this.loadWordMastery()
    } catch (err) {
      console.error('读取词汇掌握度失败')
    }
  }

  // 词书聚合：只统计当前词书里已出现的词，未出现的词用先验补齐
  private async loadTopicMastery(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const states = await getVocabularyWordStates(context)
      const words = this.currentWords()
      const seen: number[] = []
      for (let i = 0; i < words.length; i++) {
        const item: VocabularyWordState | undefined = states[words[i].word]
        if (item !== undefined) {
          seen.push(item.masteryProbability)
        }
      }
      this.topicMastery = aggregateVocabularyMastery(
        seen, this.masteryProbability, words.length)
    } catch (err) {
      console.error('读取词书掌握度失败')
    }
  }

  /** 当前词书 */
  private currentTopic(): VocabTopic {
    return VOCAB_TOPICS[this.topicIndex]
  }

  /** 当前词书的单词列表 */
  private currentWords(): WordItem[] {
    return VOCAB_TOPICS[this.topicIndex].words
  }

  /** 当前词书总词数 */
  private wordTotal(): number {
    return this.currentWords().length
  }

  /** 切换词书：重置本轮学习状态，重新读取掌握度 */
  private selectTopic(index: number): void {
    if (index < 0 || index >= VOCAB_TOPICS.length || index === this.topicIndex) {
      return
    }
    this.topicIndex = index
    this.currentIndex = 0
    this.flipped = false
    this.flipAngle = 0
    this.knownCount = 0
    this.unknownCount = 0
    this.unknownWords = []
    this.finished = false
    this.loadMastery()
  }

  // 读取当前单词自己的词级掌握度（词级 BKT，不混入主题聚合）
  private async loadWordMastery(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const word = this.currentWords()[this.currentIndex].word
      const state: VocabularyWordState = await getVocabularyWordState(context, word)
      this.wordMastery = state.masteryProbability
      this.wordAttempts = state.attempts
    } catch (err) {
      console.error('读取词级掌握度失败')
    }
  }

  private loadTts(): void {
    import('@hms.ai.textToSpeech').then((module: ESObject) => {
      if (!this.pageAlive) {
        return
      }
      const tts: ESObject = module.default
      this.ttsApi = tts
      this.initTts('en-US', 8)
    }).catch((err: BusinessError) => {
      console.error('CoreSpeechKit unavailable: ' + err.message)
    })
  }

  aboutToDisappear(): void {
    this.pageAlive = false
    if (this.ttsEngine !== undefined) {
      try {
        this.ttsEngine.stop()
        this.ttsEngine.shutdown()
      } catch (err) {
        const error = err as BusinessError
        console.error('TTS release failed: ' + error.message)
      }
      this.ttsEngine = undefined
    }
  }

  private initTts(language: string, person: number): void {
    if (!this.pageAlive || this.ttsCreating) {
      return
    }
    if (this.ttsApi === undefined) {
      this.loadTts()
      return
    }
    this.ttsCreating = true
    const api: ESObject = this.ttsApi
    const extraParams: Record<string, Object> = {
      'style': 'interaction-broadcast',
      'locate': 'CN',
      'name': 'zhiyue-vocab-tts'
    }
    const createParams: textToSpeech.CreateEngineParams = {
      language: language,
      person: person,
      online: 1,
      extraParams: extraParams
    }
    try {
      api.createEngine(createParams, (err: BusinessError, engine: textToSpeech.TextToSpeechEngine) => {
        this.ttsCreating = false
        if (err) {
          // 英文音色不可用时回退到中文音色，保证仍能朗读单词
          if (language === 'en-US' && this.pageAlive) {
            this.initTts('zh-CN', 13)
          }
          return
        }
        if (!this.pageAlive) {
          engine.shutdown()
          return
        }
        const listener: textToSpeech.SpeakListener = {
          onStart: (requestId: string, response: textToSpeech.StartResponse): void => {
          },
          onComplete: (requestId: string, response: textToSpeech.CompleteResponse): void => {
          },
          onStop: (requestId: string, response: textToSpeech.StopResponse): void => {
          },
          onError: (requestId: string, errorCode: number, errorMessage: string): void => {
            console.error('TTS error: ' + errorCode + ' ' + errorMessage)
          }
        }
        engine.setListener(listener)
        this.ttsEngine = engine
      })
    } catch (err) {
      this.ttsCreating = false
      const error = err as BusinessError
      console.error('TTS create failed: ' + error.message)
    }
  }

  private speakCurrentWord(): void {
    const item: WordItem = this.currentWords()[this.currentIndex]
    if (this.ttsEngine === undefined) {
      promptAction.showToast({ message: '发音引擎初始化中，请稍后再试' })
      if (!this.ttsCreating) {
        this.initTts('en-US', 8)
      }
      return
    }
    const extraParams: Record<string, Object> = {
      'speed': 1,
      'volume': 1,
      'pitch': 1,
      'queueMode': 0
    }
    const speakParams: textToSpeech.SpeakParams = {
      requestId: 'word' + Date.now(),
      extraParams: extraParams
    }
    try {
      if (this.ttsEngine.isBusy()) {
        this.ttsEngine.stop()
      }
      this.ttsEngine.speak(item.word, speakParams)
    } catch (err) {
      const error = err as BusinessError
      console.error('TTS speak failed: ' + error.message)
      promptAction.showToast({ message: '发音播放失败，请重试' })
    }
  }

  private flipCard(): void {
    if (this.flipping) {
      return
    }
    this.flipping = true
    const target: number = this.flipped ? 0 : 180
    animateTo({
      duration: 150,
      curve: Curve.EaseIn,
      onFinish: () => {
        this.flipped = !this.flipped
        animateTo({
          duration: 150,
          curve: Curve.EaseOut,
          onFinish: () => {
            this.flipping = false
          }
        }, () => {
          this.flipAngle = target
        })
      }
    }, () => {
      this.flipAngle = 90
    })
  }


  private async answer(known: boolean): Promise<void> {
    const item: WordItem = this.currentWords()[this.currentIndex]

    // 事件流里的知识点必须与知识目录一致，否则报告与诊断会各算一套
    // eventId 同时用于事件流与词级 BKT：任一侧重试都不会重复计数（P0-01 幂等）
    const eventId: string = 'vocab_' + Date.now()
    const event: LearningEvent = {
      eventId: eventId,
      eventType: 'vocabulary',
      contentId: item.word,
      knowledgePointId: VOCAB_ACADEMIC_CORE,
      outcome: known ? 'known' : 'unknown',
      timestamp: Date.now(),
      sessionDate: getTodayString()
    }

    // 保存到统一学习数据服务（失败不阻断学习流程）
    const context = getContext(this) as common.UIAbilityContext
    try {
      await saveLearningEvent(context, event)
    } catch (err) {
      const error = err as Error
      console.error('学习记录保存失败：' + error.message)
    }

    // 单词自评同样计入"高频学术词汇"知识点的 BKT 掌握度，
    // 这样"背单词"的结果也会影响智能练习的排题。
    try {
      const state = await updateVocabularyWord(context, item.word, known, undefined, eventId)
      this.masteryProbability = state.masteryProbability
      await this.loadWordMastery()
    } catch (err) {
      const error = err as Error
      console.error('词汇 BKT 更新失败：' + error.message)
    }

    // 更新页面统计
    answerFeedback(known)
    if (known) {
      this.knownCount += 1
    } else {
      this.unknownCount += 1
      this.unknownWords.push(item.word)
    }

    // 判断是否完成
    if (this.currentIndex >= this.wordTotal() - 1) {
      this.finished = true
      this.saveResult()
    } else {
      this.currentIndex += 1
      this.flipped = false
      this.flipAngle = 0
      this.loadWordMastery()
    }
  }


  private async saveResult(): Promise<void> {
    const result: VocabResult = {
      date: getTodayString(),
      total: this.wordTotal(),
      known: this.knownCount,
      unknown: this.unknownCount,
      unknownWords: this.unknownWords
    }
    try {
      const context = getContext(this) as common.UIAbilityContext
      const store = await preferences.getPreferences(context, VOCAB_PREFS_NAME)
      await store.put(VOCAB_DONE_DATE_KEY, result.date)
      await store.put(VOCAB_LAST_RESULT_KEY, JSON.stringify(result))
      await store.flush()
    } catch (err) {
      const error = err as BusinessError
      promptAction.showToast({ message: '学习结果保存失败：' + error.message })
    }
  }

  private getCurrentWord(): WordItem {
    return this.currentWords()[this.currentIndex]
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
          .fontSize(34)
          .fontColor($r('app.color.c_text_primary'))
          .width(44)
          .height(44)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            router.back()
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

        Column() {
          Text('词汇学习')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text(this.currentTopic().name + ' · ' + (this.finished
            ? '已完成 ' + this.wordTotal() + ' 词'
            : '第 ' + (this.currentIndex + 1) + ' / ' + this.wordTotal() + ' 词'))
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column() {
          Text('认识 ' + this.knownCount + ' / ' + this.wordTotal())
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_success'))
        }
        .alignItems(HorizontalAlign.End)
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .backgroundColor($r('app.color.c_success_soft'))
        .borderRadius(10)
      }
      .width('100%')
      .padding({ left: 10, right: 20, top: 16, bottom: 12 })

      Progress({
        value: this.finished ? this.wordTotal() : this.currentIndex,
        total: this.wordTotal(),
        type: ProgressType.Linear
      })
        .color($r('app.color.c_primary'))
        .backgroundColor($r('app.color.c_border'))
        .height(6)
        .margin({ left: 20, right: 20 })

      // 词书切换：6 本词书，共享词汇知识点的 BKT，但各自聚合展示
      Scroll() {
        Row({ space: 8 }) {
          ForEach(VOCAB_TOPICS, (topic: VocabTopic, index: number) => {
            Text(topic.shortName)
              .fontSize(12)
              .fontColor(this.topicIndex === index ? Color.White : $r('app.color.c_primary'))
              .backgroundColor(this.topicIndex === index ? $r('app.color.c_primary') : $r('app.color.c_chip'))
              .borderRadius(14)
              .padding({ left: 13, right: 13, top: 6, bottom: 6 })
              .onClick(() => {
                this.selectTopic(index)
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }, (topic: VocabTopic) => topic.id)
        }
        .padding({ left: 20, right: 20 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .margin({ top: 10, bottom: 2 })

      if (this.finished) {
        this.FinishView()
      } else {
        this.StudyView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }

  @Builder
  StudyView() {
    Column() {
      // 翻卡片
      Stack() {
        if (!this.flipped) {
          Column() {
            Blank()

            Text(this.getCurrentWord().word)
              .fontSize(42)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Text(this.getCurrentWord().phonetic)
              .fontSize(16)
              .fontColor($r('app.color.c_text_secondary'))
              .margin({ top: 10 })

            Button('发音')
              .fontSize(13)
              .fontColor($r('app.color.c_primary'))
              .backgroundColor($r('app.color.c_primary_soft'))
              .height(38)
              .padding({ left: 22, right: 22 })
              .margin({ top: 26 })
              .hitTestBehavior(HitTestMode.Block)
              .onClick(() => {
                this.speakCurrentWord()
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

            Blank()

            Text(this.flipped ? '点了「认识」或「不认识」继续' : '先回忆一下，再点击卡片核对中文释义')
              .fontSize(12)
              .fontColor($r('app.color.c_text_muted'))
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .padding(24)
        } else {
          Column() {
            Text(this.getCurrentWord().word + '  ' + this.getCurrentWord().phonetic)
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Divider()
              .color($r('app.color.c_border'))
              .margin({ top: 16, bottom: 16 })

            Text(this.getCurrentWord().meaning)
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .textAlign(TextAlign.Center)

            Column() {
              Text(this.getCurrentWord().example)
                .fontSize(14)
                .fontColor($r('app.color.c_steel'))
                .lineHeight(22)

              Text(this.getCurrentWord().translation)
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
                .margin({ top: 8 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .backgroundColor($r('app.color.c_bg'))
            .borderRadius(12)
            .margin({ top: 22 })

            Blank()

            Text('点击卡片返回单词')
              .fontSize(12)
              .fontColor($r('app.color.c_text_muted'))
          }
          .width('100%')
          .height('100%')
          .padding(24)
          .justifyContent(FlexAlign.Center)
          .rotate({ y: 1, angle: 180 })
        }
      }
      .width('100%')
      .height(390)
      .backgroundColor($r('app.color.c_card'))
      .borderRadius(24)
      .shadow({ radius: 20, color: '#1A3157B7', offsetY: 8 })
      .rotate({ y: 1, angle: this.flipAngle })
      .onClick(() => {
        this.flipCard()
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

      // 撑开剩余高度，把「认识 / 不认识」压到屏幕底部，单手够得着
      Blank()

      // 认识 / 不认识
      Row() {
        Button('不认识')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_warn'))
          .backgroundColor($r('app.color.c_warn_tint'))
          .layoutWeight(1)
          .height(50)
          .borderRadius(14)
          .onClick(() => {
            this.answer(false)
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

        Button('认识')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_on_primary'))
          .backgroundColor($r('app.color.c_success'))
          .layoutWeight(1)
          .height(50)
          .borderRadius(14)
          .margin({ left: 12 })
          .onClick(() => {
            this.answer(true)
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      }
      .width('100%')
      .margin({ top: 16, bottom: 26 })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 20, right: 20, top: 20 })
  }

  @Builder
  FinishView() {
    Column() {
      Text('✓')
        .fontSize(38)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.c_on_primary'))
        .width(76)
        .height(76)
        .textAlign(TextAlign.Center)
        .backgroundColor($r('app.color.c_success'))
        .borderRadius(38)

      Text('学习完成！')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.c_text_primary'))
        .margin({ top: 20 })

      Text('本次共学习 ' + this.wordTotal() + ' 个单词，结果已保存')
        .fontSize(13)
        .fontColor($r('app.color.c_text_secondary'))
        .margin({ top: 8 })

      Row() {
        Column() {
          Text(this.knownCount.toString())
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_success'))

          Text('认识')
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 4 })
        }
        .layoutWeight(1)

        Column() {
          Text(this.unknownCount.toString())
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_warn'))

          Text('不认识')
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 4 })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ top: 18, bottom: 18 })
      .backgroundColor($r('app.color.c_card'))
      .borderRadius(16)
      .margin({ top: 26 })

      if (this.unknownWords.length > 0) {
        Column() {
          Text('建议复习')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text(this.unknownWords.join('、'))
            .fontSize(13)
            .fontColor($r('app.color.c_text_secondary'))
            .margin({ top: 8 })
            .lineHeight(20)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(16)
        .backgroundColor($r('app.color.c_card'))
        .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
        .margin({ top: 12 })
      }

      Blank()

      Button('返回首页')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.c_on_primary'))
        .backgroundColor($r('app.color.c_primary'))
        .width('100%')
        .height(50)
        .borderRadius(14)
        .margin({ bottom: 30 })
        .onClick(() => {
          router.back()
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 20, right: 20, top: 30 })
  }
}
