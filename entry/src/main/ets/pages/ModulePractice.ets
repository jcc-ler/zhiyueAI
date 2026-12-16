/**
 * 知跃 AI - 自由练习（模块自选）
 *
 * 解决"题库只有固定 6 道题"的演示感：
 *   · 11 个模块：4 个语法模块 + 6 本词书 + 我的题库；
 *   · 用户自己勾选模块、题量（6/10/15）与难度（自适应/基础/进阶/挑战）；
 *   · 题单由 PracticeService.buildFreePracticePlan 生成，
 *     不替用户做前置替换，但仍写回 BKT / 曝光 / 错题本。
 */

import { promptAction, router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import {
  LEARNING_MODULES,
  LearningModule,
  getModuleExerciseCount
} from '../models/ModuleCatalog'
import {
  FreePracticeRequest,
  requestFreePractice,
  requestPracticeMode
} from '../services/PracticeService'
import {
  clearImported,
  ensureImportedLoaded,
  importPack,
  approveImportedPack,
  samplePack
} from '../services/ContentPackService'
import { getPendingReviewCount } from '../models/ExerciseBank'
import { BottomNav } from '../components/BottomNav'

const ITEM_COUNTS: number[] = [6, 10, 15]
const DIFFICULTY_LEVELS: number[] = [0, 1, 2, 3]

@Entry
@Component
struct ModulePractice {
  @State selected: string[] = []
  @State moduleCounts: number[] = []
  @State itemCount: number = 10
  @State difficulty: number = 0
  @State totalQuestions: number = 0
  @State showImport: boolean = false
  @State importText: string = ''
  @State importMessage: string = ''
  @State importOk: boolean = false
  @State importing: boolean = false
  // P1-03：待审核题量。未审核的导入题不进练习池，审核通过后才计入模块题量
  @State pendingReview: number = 0

  aboutToAppear(): void {
    this.refreshCounts()
    const context = getContext(this) as common.UIAbilityContext
    ensureImportedLoaded(context).then(() => {
      this.refreshCounts()
    }).catch((err: Error) => {
      console.error('加载导入题库失败：' + err.message)
    })
  }

  private refreshCounts(): void {
    const counts: number[] = []
    let total = 0
    for (let i = 0; i < LEARNING_MODULES.length; i++) {
      const count = getModuleExerciseCount(LEARNING_MODULES[i].id)
      counts.push(count)
      total += count
    }
    this.moduleCounts = counts
    this.totalQuestions = total
    this.pendingReview = getPendingReviewCount()
  }

  private openImport(): void {
    this.showImport = true
    this.importMessage = ''
    this.importOk = false
  }

  private fillSample(): void {
    this.importText = samplePack()
    this.importMessage = '已填入 3 道示例题，点「校验并导入」试试'
    this.importOk = false
  }

  private async doImport(): Promise<void> {
    if (this.importing) {
      return
    }
    this.importing = true
    try {
      const context = getContext(this) as common.UIAbilityContext
      const result = await importPack(context, this.importText)
      this.importOk = result.ok
      this.importMessage = result.message
      if (result.errors.length > 0) {
        this.importMessage = this.importMessage + '；' + result.errors.slice(0, 2).join('；')
      }
      this.refreshCounts()
    } catch (err) {
      this.importOk = false
      this.importMessage = '导入失败：' + (err as Error).message
    }
    this.importing = false
  }

  private async clearMyBank(): Promise<void> {
    const context = getContext(this) as common.UIAbilityContext
    await clearImported(context)
    this.importMessage = '已清空「我的题库」'
    this.importOk = false
    this.refreshCounts()
  }

  /**
   * P1-03：审核通过。
   * 导入题默认是 pending，只有人工确认"题干/选项/答案/解析没问题"后才进入正式练习池。
   */
  private async approveBank(): Promise<void> {
    const context = getContext(this) as common.UIAbilityContext
    try {
      const count = await approveImportedPack(context)
      this.importMessage = count > 0
        ? '已审核通过 ' + count + ' 题，现在可以在自由练习和智能处方中取到'
        : '没有待审核的题目'
      this.importOk = true
      this.refreshCounts()
    } catch (err) {
      this.importMessage = '审核失败：' + (err as Error).message
      this.importOk = false
    }
  }

  private countOf(index: number): number {
    if (index < 0 || index >= this.moduleCounts.length) {
      return 0
    }
    return this.moduleCounts[index]
  }

  private isSelected(moduleId: string): boolean {
    return this.selected.indexOf(moduleId) >= 0
  }

  private toggle(moduleId: string): void {
    const index = this.selected.indexOf(moduleId)
    if (index >= 0) {
      this.selected = this.selected.slice(0, index)
        .concat(this.selected.slice(index + 1))
    } else {
      this.selected = this.selected.concat([moduleId])
    }
  }

  private selectDomain(domain: string): void {
    const next: string[] = []
    for (let i = 0; i < LEARNING_MODULES.length; i++) {
      const module = LEARNING_MODULES[i]
      if (module.domain === domain) {
        next.push(module.id)
      }
    }
    this.selected = next
  }

  private clearSelection(): void {
    this.selected = []
  }

  private selectedQuestionCount(): number {
    let count = 0
    for (let i = 0; i < this.selected.length; i++) {
      const moduleId = this.selected[i]
      for (let j = 0; j < LEARNING_MODULES.length; j++) {
        if (LEARNING_MODULES[j].id === moduleId) {
          count += this.countOf(j)
        }
      }
    }
    return count
  }

  private selectedSummary(): string {
    if (this.selected.length === 0) {
      return '还没有选择模块'
    }
    let count = 0
    for (let i = 0; i < this.selected.length; i++) {
      const moduleId = this.selected[i]
      for (let j = 0; j < LEARNING_MODULES.length; j++) {
        if (LEARNING_MODULES[j].id === moduleId) {
          count += this.countOf(j)
        }
      }
    }
    return '已选 ' + this.selected.length + ' 个模块 · 题库 ' + count + ' 题可选'
  }

  private startPractice(): void {
    if (this.selected.length === 0) {
      promptAction.showToast({ message: '先选至少一个模块' })
      return
    }
    if (this.selectedQuestionCount() === 0) {
      promptAction.showToast({ message: '选中的模块还没有题，先导入或换一个模块' })
      return
    }
    const request: FreePracticeRequest = {
      moduleIds: this.selected,
      itemCount: this.itemCount,
      difficulty: this.difficulty
    }
    requestFreePractice(request)
    requestPracticeMode('free')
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

        Column({ space: 3 }) {
          Text('自由练习')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_primary'))

          Text('选模块 · 选题量 · 选难度，今天练什么由你定')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 18, top: 14, bottom: 10 })

      Scroll() {
        Column({ space: 12 }) {
          // 题库摘要
          Column({ space: 6 }) {
            Row() {
              Text('可练题库')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_primary'))

              Blank()

              Text(this.totalQuestions + ' 道题')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_success'))
                .margin({ right: 10 })

              Text('导入题库 ›')
                .fontSize(11)
                .fontColor($r('app.color.c_primary'))
                .onClick(() => {
                  this.openImport()
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            }
            .width('100%')

            Text('4 个语法模块 + 6 本词书 + 我的题库 · 题库与智能处方共用')
              .fontSize(10)
              .fontColor($r('app.color.c_text_secondary'))
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.c_primary_soft'))
          .borderRadius(14)

          if (this.showImport) {
            this.ImportPanel()
          }

          // 快捷选择
          Row({ space: 8 }) {
            this.QuickChip('全选语法', () => {
              this.selectDomain('grammar')
            })
            this.QuickChip('全选词汇', () => {
              this.selectDomain('vocabulary')
            })
            this.QuickChip('清空', () => {
              this.clearSelection()
            })
          }
          .width('100%')

          // 模块卡片
          Column({ space: 10 }) {
            ForEach(LEARNING_MODULES, (module: LearningModule, index: number) => {
              this.ModuleCard(module, index)
            }, (module: LearningModule) => module.id)
          }
          .width('100%')

          Text('提示：自由练习不会因为前置未达标就替换你的选择；如果想让算法替你排题，请回首页用「AI 智能练习」。')
            .fontSize(10)
            .fontColor($r('app.color.c_text_muted'))
            .lineHeight(16)
            .width('100%')
            .padding({ left: 4, right: 4, bottom: 8 })
        }
        .width('100%')
        .padding({ left: 18, right: 18 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)

      // 底部操作栏
      Column({ space: 10 }) {
        Row() {
          Text(this.selectedSummary())
            .fontSize(11)
            .fontColor(this.selected.length === 0 ? $r('app.color.c_text_muted') : $r('app.color.c_primary'))
            .layoutWeight(1)

          Text(this.itemCount + ' 题 · ' + this.difficultyLabel())
            .fontSize(10)
            .fontColor($r('app.color.c_text_secondary'))
        }
        .width('100%')

        Row({ space: 8 }) {
          Text('题量')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
            .width(30)

          ForEach(ITEM_COUNTS, (count: number) => {
            Text(count + ' 题')
              .fontSize(11)
              .fontColor(this.itemCount === count ? Color.White : $r('app.color.c_primary'))
              .backgroundColor(this.itemCount === count ? $r('app.color.c_primary') : $r('app.color.c_chip'))
              .borderRadius(13)
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .onClick(() => {
                this.itemCount = count
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }, (count: number) => count.toString())
        }
        .width('100%')

        Row({ space: 8 }) {
          Text('难度')
            .fontSize(11)
            .fontColor($r('app.color.c_text_secondary'))
            .width(30)

          ForEach(DIFFICULTY_LEVELS, (level: number) => {
            Text(this.difficultyName(level))
              .fontSize(11)
              .fontColor(this.difficulty === level ? Color.White : $r('app.color.c_primary'))
              .backgroundColor(this.difficulty === level ? $r('app.color.c_primary') : $r('app.color.c_chip'))
              .borderRadius(13)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .onClick(() => {
                this.difficulty = level
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          }, (level: number) => level.toString())
        }
        .width('100%')

        Button('开始练习')
          .width('100%')
          .height(44)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .backgroundColor(this.selected.length === 0 ? $r('app.color.c_border_soft') : $r('app.color.c_primary'))
          .borderRadius(12)
          .onClick(() => {
            this.startPractice()
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 12, bottom: 16 })
      .backgroundColor($r('app.color.c_card'))

      BottomNav({ active: '学习' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }

  private difficultyName(level: number): string {
    if (level === 1) {
      return '基础'
    }
    if (level === 2) {
      return '进阶'
    }
    if (level === 3) {
      return '挑战'
    }
    return '自适应'
  }

  private difficultyLabel(): string {
    if (this.difficulty === 1) {
      return '基础'
    }
    if (this.difficulty === 2) {
      return '进阶'
    }
    if (this.difficulty === 3) {
      return '挑战'
    }
    return '自适应'
  }

  @Builder
  ImportPanel() {
    Column({ space: 8 }) {
      Row() {
        Text('导入我的题库')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))

        Blank()

        Text('收起')
          .fontSize(11)
          .fontColor($r('app.color.c_text_secondary'))
          .onClick(() => {
            this.showImport = false
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      }
      .width('100%')

      Text('把符合格式的 JSON 粘进来：校验通过后加入「我的题库」，自由练习与智能处方都能取到。')
        .fontSize(10)
        .fontColor($r('app.color.c_text_secondary'))
        .lineHeight(15)
        .width('100%')

      TextArea({
        text: this.importText,
        placeholder: '{"name":"我的题库","questions":[{"knowledgePointId":"grammar-past-simple", ...}]}'
      })
        .width('100%')
        .height(132)
        .fontSize(10)
        .fontColor($r('app.color.c_text_strong'))
        .backgroundColor($r('app.color.c_surface_soft'))
        .borderRadius(10)
        .padding(8)
        .onChange((value: string) => {
          this.importText = value
        })

      Row({ space: 8 }) {
        Text('填入示例')
          .fontSize(11)
          .fontColor($r('app.color.c_primary'))
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor($r('app.color.c_primary_soft'))
          .borderRadius(8)
          .onClick(() => {
            this.fillSample()
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

        Text('清空我的题库')
          .fontSize(11)
          .fontColor($r('app.color.c_danger'))
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor($r('app.color.c_danger_soft'))
          .borderRadius(8)
          .onClick(() => {
            this.clearMyBank()
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

        Blank()

        Button(this.importing ? '校验中…' : '校验并导入')
          .height(30)
          .fontSize(11)
          .fontColor(Color.White)
          .backgroundColor($r('app.color.c_primary'))
          .borderRadius(8)
          .onClick(() => {
            this.doImport()
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      }
      .width('100%')

      if (this.importMessage.length > 0) {
        Text(this.importMessage)
          .fontSize(10)
          .fontColor(this.importOk ? $r('app.color.c_success') : $r('app.color.c_danger'))
          .lineHeight(15)
          .width('100%')
      }

      // P1-03：导入题默认待审核。审核通过前不会进入练习池，避免未核对答案的题误导学生。
      if (this.pendingReview > 0) {
        Row({ space: 8 }) {
          Text(this.pendingReview + ' 题待审核')
            .fontSize(10)
            .fontColor($r('app.color.c_warn_deep'))
            .layoutWeight(1)

          Text('审核通过并启用')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_on_primary'))
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor($r('app.color.c_warn'))
            .borderRadius(8)
            .onClick(() => {
              this.approveBank()
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        }
        .width('100%')
        .padding(8)
        .backgroundColor($r('app.color.c_warn_soft'))
        .borderRadius(8)
      }

      Text('知识点 ID 示例：grammar-past-simple / grammar-present-perfect / grammar-relative-clause；词汇题用 vocab-academic-core。')
        .fontSize(9)
        .fontColor($r('app.color.c_text_muted'))
        .lineHeight(14)
        .width('100%')
    }
    .width('100%')
    .padding(12)
    .backgroundColor($r('app.color.c_card'))
    .borderRadius(14)
    .border({ width: 1, color: $r('app.color.c_border') })
  }

  @Builder
  QuickChip(text: string, action: () => void) {
    Text(text)
      .fontSize(11)
      .fontColor($r('app.color.c_primary'))
      .backgroundColor($r('app.color.c_card'))
      .borderRadius(12)
      .border({ width: 1, color: $r('app.color.c_border') })
      .padding({ left: 12, right: 12, top: 5, bottom: 5 })
      .onClick(() => {
        action()
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
  }

  @Builder
  ModuleCard(module: LearningModule, index: number) {
    Row({ space: 12 }) {
      // 图标
      Column() {
        Text(module.icon)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
      .width(42)
      .height(42)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(module.color)
      .borderRadius(12)

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(module.name)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_text_strong'))

          Text(module.tag)
            .fontSize(9)
            .fontColor(module.color)
            .backgroundColor($r('app.color.c_chip'))
            .borderRadius(4)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
        }
        .width('100%')

        Text(module.description)
          .fontSize(10)
          .fontColor($r('app.color.c_text_secondary'))
          .maxLines(2)
          .lineHeight(15)
          .width('100%')

        Text((module.external === true
          ? '导入题'
          : (module.domain === 'vocabulary'
            ? '1 本词书'
            : module.knowledgePointIds.length + ' 个知识点')) +
          ' · ' + this.countOf(index) + ' 道题')
          .fontSize(9)
          .fontColor($r('app.color.c_text_muted'))
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      // 勾选框
      Text(this.isSelected(module.id) ? '✓' : '')
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .width(22)
        .height(22)
        .textAlign(TextAlign.Center)
        .backgroundColor(this.isSelected(module.id) ? $r('app.color.c_primary') : $r('app.color.c_card'))
        .borderRadius(11)
        .border({ width: 1, color: this.isSelected(module.id) ? $r('app.color.c_primary') : $r('app.color.c_border_soft') })
    }
    .width('100%')
    .padding(12)
    .backgroundColor($r('app.color.c_card'))
    .borderRadius(14)
    .border({ width: this.isSelected(module.id) ? 1.5 : 1,
      color: this.isSelected(module.id) ? $r('app.color.c_primary') : $r('app.color.c_border') })
    .onClick(() => {
      this.toggle(module.id)
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
  }
}
