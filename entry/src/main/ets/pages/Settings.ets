/**
 * 知跃 AI - 设置
 *
 * 入口：个人主页底部的「设置」。
 * 内容：数据备份/恢复/导出/清除、演示工具、本机信息。
 *
 * 设计原则：这里只放低频操作与本机只读信息；学习入口不放在这里。
 */

import { promptAction, router } from '@kit.ArkUI'
import { bundleManager, common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import {
  ensureNotificationPermission,
  isReviewNotifyEnabled,
  sendReviewNotificationNow,
  setReviewNotifyEnabled
} from '../common/ReviewNotifier'
import { fileIo, picker } from '@kit.CoreFileKit'
import { clearLearningData } from '../services/LearningDataService'
import { resetPlacement } from '../services/PlacementService'
import {
  createBackup,
  DataHealthReport,
  getDataHealth,
  restoreLatestBackup
} from '../services/DataMigrationService'
import { exportAnswersCsv, ExportResult } from '../services/DataExportService'
import { backdateAllBKTStates } from '../algorithms/BKTService'
import { BottomNav } from '../components/BottomNav'

@Entry
@Component
struct SettingsPage {
  @State dataVersion: number = 0
  // 每日目标：和首页「今日已答 N 题」联动
  @StorageLink('dailyGoal') dailyGoal: number = 20
  @State notifyEnabled: boolean = true
  @State showGoalSheet: boolean = false
  @State backupAt: number = 0
  @State dataIssues: number = 0
  // 版本号读取自安装包，避免与 app.json5 中的 versionName 不一致
  @State appVersion: string = '1.2.0'

  aboutToAppear(): void {
    this.refreshHealth()
    this.loadNotifySetting()
    this.loadAppVersion()
  }

  private loadAppVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
      if (info.versionName !== '') {
        this.appVersion = info.versionName
      }
    } catch (err) {
      console.error('读取版本号失败：' + JSON.stringify(err))
    }
  }

  private async loadNotifySetting(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      this.notifyEnabled = await isReviewNotifyEnabled(context)
    } catch (err) {
      console.error('读取通知开关失败：' + JSON.stringify(err))
    }
  }

  private async sendTestNotification(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const ok = await sendReviewNotificationNow(context, 0)
      promptAction.showToast({ message: ok ? '已发送，下拉通知栏看看' : '没发出去，检查通知权限' })
    } catch (err) {
      console.error('测试通知失败：' + JSON.stringify(err))
    }
  }

  private async toggleNotify(): Promise<void> {
    const context = getContext(this) as common.UIAbilityContext
    const next = !this.notifyEnabled
    try {
      if (next) {
        const granted = await ensureNotificationPermission(context)
        if (!granted) {
          promptAction.showToast({ message: '没有通知权限，可以到系统设置里打开' })
          return
        }
      }
      await setReviewNotifyEnabled(context, next)
      this.notifyEnabled = next
      promptAction.showToast({ message: next ? '到期复习会提醒你' : '已关闭到期复习提醒' })
    } catch (err) {
      console.error('切换通知开关失败：' + JSON.stringify(err))
    }
  }

  private async refreshHealth(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      await this.loadDataHealth(context)
    } catch (err) {
      console.error('设置页数据体检失败：' + JSON.stringify(err))
    }
  }

  // 数据管理行的统一分发：只有行首标题可点，行尾说明文字仅作展示
  private onDataAction(tag: string): void {
    if (tag === 'guide') {
      AppStorage.setOrCreate('showOnboarding', true)
      router.back()
      return
    }
    if (tag === 'notify') {
      this.toggleNotify()
      return
    }
    if (tag === 'notifytest') {
      this.sendTestNotification()
      return
    }
    if (tag === 'ai') {
      router.pushUrl({ url: 'pages/AiSettings' })
      return
    }
    if (tag === 'replaceplacement') {
      this.restartPlacement()
      return
    }
    if (tag === 'dailygoal') {
      this.showGoalSheet = true
      return
    }
    if (tag === 'demo') {
      this.confirmBackdate()
    } else if (tag === 'backup') {
      this.backupNow()
    } else if (tag === 'restore') {
      this.confirmRestore()
    } else if (tag === 'export') {
      this.exportData()
    } else if (tag === 'clear') {
      this.confirmClear()
    } else if (tag === 'clearAll') {
      this.confirmClearEverything()
    }
  }

  // 重新做诊断：清掉「已诊断」标记并跳到诊断页；掌握度不清空，只重走一遍定位
  private async restartPlacement(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      await resetPlacement(context)
      promptAction.showToast({ message: '可以做一轮新的诊断了' })
      AppStorage.setOrCreate('dataDirty', Date.now())
      router.pushUrl({ url: 'pages/Placement' })
    } catch (err) {
      promptAction.showToast({ message: '重置诊断状态失败' })
    }
  }

  // P1-04：数据体检信息（版本、最近备份、问题数）
  private async loadDataHealth(context: common.UIAbilityContext): Promise<void> {
    try {
      const health: DataHealthReport = await getDataHealth(context)
      this.dataVersion = health.version
      this.backupAt = health.latestBackupAt
      this.dataIssues = health.issues.length
    } catch (err) {
      console.error('数据体检失败：' + JSON.stringify(err))
    }
  }

  private backupText(): string {
    if (this.backupAt <= 0) {
      return '尚无备份'
    }
    const date = new Date(this.backupAt)
    const month = date.getMonth() + 1
    const day = date.getDate()
    return month + '月' + day + '日 ' +
      (date.getHours() < 10 ? '0' : '') + date.getHours() + ':' +
      (date.getMinutes() < 10 ? '0' : '') + date.getMinutes()
  }

  // P0-03：导出匿名作答数据，供真人实验分析脚本使用
  private async exportData(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const result: ExportResult = await exportAnswersCsv(context, 'C')
      if (!result.ok) {
        promptAction.showToast({ message: result.message })
        return
      }
      AlertDialog.show({
        title: '导出完成',
        message: result.message +
          '\n\n只含有预测值的练习题（诊断/练习），单词卡不计入，所以条数会少于「累计答题」。' +
          '\n文件只含匿名编号、题目/知识点、对错与耗时，不含姓名等个人信息。' +
          '\n点「保存到文件」可存到你自己的目录（如「下载」）。',
        autoCancel: true,
        primaryButton: {
          value: '保存到文件',
          action: () => {
            this.saveExportToUserLocation(context, result.path)
          }
        },
        secondaryButton: {
          value: '稍后',
          action: () => {
          }
        }
      })
    } catch (err) {
      promptAction.showToast({ message: '导出失败，请重试' })
    }
  }

  // 把沙箱里的导出文件另存到用户自己选的位置（系统文件保存对话框）
  private async saveExportToUserLocation(context: common.UIAbilityContext, sourcePath: string): Promise<void> {
    try {
      const size = fileIo.statSync(sourcePath).size
      const buffer = new ArrayBuffer(size)
      const source = fileIo.openSync(sourcePath, fileIo.OpenMode.READ_ONLY)
      try {
        fileIo.readSync(source.fd, buffer)
      } finally {
        fileIo.closeSync(source)
      }

      const documentPicker = new picker.DocumentViewPicker(context)
      const options = new picker.DocumentSaveOptions()
      options.newFileNames = ['zhiyue-answers.csv']
      const uris = await documentPicker.save(options)
      if (uris.length === 0) {
        return
      }

      const target = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC)
      try {
        fileIo.writeSync(target.fd, buffer)
        fileIo.fsyncSync(target.fd)
      } finally {
        fileIo.closeSync(target)
      }
      promptAction.showToast({ message: '已保存到你选择的位置' })
    } catch (err) {
      promptAction.showToast({ message: '保存失败，可稍后重试' })
    }
  }

  private async backupNow(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      await createBackup(context, 'manual')
      promptAction.showToast({ message: '已生成本地备份' })
      await this.loadDataHealth(context)
    } catch (err) {
      promptAction.showToast({ message: '备份失败，请重试' })
    }
  }

  private confirmRestore(): void {
    AlertDialog.show({
      title: '从备份恢复',
      message: '将用最近一次备份覆盖当前学习数据。恢复前会自动把当前状态再备份一份。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '恢复',
        fontColor: $r('app.color.c_warn'),
        action: () => {
          this.doRestore()
        }
      }
    })
  }

  private async doRestore(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const ok = await restoreLatestBackup(context)
      promptAction.showToast({ message: ok ? '已恢复到最近备份' : '没有可用备份' })
      AppStorage.setOrCreate('dataDirty', Date.now())
      await this.refreshHealth()
    } catch (err) {
      promptAction.showToast({ message: '恢复失败，请重试' })
    }
  }

  private confirmBackdate(): void {
    AlertDialog.show({
      title: '演示工具',
      message: '把所有已学知识点的“最后复习时间”回拨 7 天，用来演示到期复习。只影响本机演示数据。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '回拨 7 天',
        fontColor: $r('app.color.c_warn'),
        action: () => {
          this.backdate()
        }
      }
    })
  }

  private async backdate(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const changed = await backdateAllBKTStates(context, 7)
      promptAction.showToast({ message: '已回拨 ' + changed + ' 个知识点，去复习中心看看' })
      AppStorage.setOrCreate('dataDirty', Date.now())
      await this.refreshHealth()
    } catch (err) {
      promptAction.showToast({ message: '回拨失败，请重试' })
    }
  }

  private confirmClear(): void {
    AlertDialog.show({
      title: '清除学习记录',
      message: '将删除：答题事件、待恢复队列、阶段检查点、掌握度（BKT）、曝光、错题本、练习历史、会话进度与今日完成标记。\n\n保留：我的题库内容包、本地备份。\n\n删除后无法恢复，确定继续？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '下一步',
        fontColor: $r('app.color.c_danger'),
        action: () => {
          this.confirmClearAgain()
        }
      }
    })
  }

  private confirmClearEverything(): void {
    AlertDialog.show({
      title: '删除题库与备份',
      message: '在"清除学习记录"的基础上，再删除：我的题库内容包、全部本地备份快照。\n\n删除后无法恢复，确定继续？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '下一步',
        fontColor: $r('app.color.c_danger'),
        action: () => {
          this.confirmClearEverythingAgain()
        }
      }
    })
  }

  // 破坏性操作的第二步：明确不可撤销，并给出"先备份"的出口
  private confirmClearAgain(): void {
    AlertDialog.show({
      title: '再确认一次',
      message: '清除后无法撤销。建议先在"数据管理"里点「立即备份」，再回来清理。',
      autoCancel: true,
      primaryButton: {
        value: '先备份',
        action: () => {
          this.backupNow()
        }
      },
      secondaryButton: {
        value: '确认清除',
        fontColor: $r('app.color.c_danger'),
        action: () => {
          this.doClear(false)
        }
      }
    })
  }

  private confirmClearEverythingAgain(): void {
    AlertDialog.show({
      title: '再确认一次',
      message: '题库内容包和全部备份都会一起删掉，删完无法恢复，也没有"撤销"。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认全部删除',
        fontColor: $r('app.color.c_danger'),
        action: () => {
          this.doClear(true)
        }
      }
    })
  }

  private applyDailyGoal(value: number): void {
    this.dailyGoal = value
    this.showGoalSheet = false
    AppStorage.setOrCreate('dataDirty', Date.now())
    // 目标要跨进程/跨重启保留：卡片进程也要读
    this.persistDailyGoal(value)
    promptAction.showToast({ message: '每日目标已设为 ' + value + ' 题' })
  }

  private persistDailyGoal(value: number): void {
    try {
      const context = getContext(this) as common.UIAbilityContext
      preferences.getPreferences(context, 'learning_prefs').then((store: preferences.Preferences) => {
        return store.put('daily_goal', value).then(() => store.flush())
      }).catch((err: Error) => {
        console.error('保存每日目标失败：' + err.message)
      })
    } catch (err) {
      console.error('保存每日目标失败：' + JSON.stringify(err))
    }
  }

  private async doClear(everything: boolean): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const result = await clearLearningData(context, {
        clearContentPacks: everything,
        clearBackups: everything
      })
      promptAction.showToast({
        message: '已清除 ' + result.deleted + ' 项数据' +
          (result.keptContentPacks ? '（题库与备份保留）' : '（含题库与备份）')
      })
      AppStorage.setOrCreate('dataDirty', Date.now())
      await this.refreshHealth()
    } catch (err) {
      promptAction.showToast({ message: '清除失败，请重试' })
    }
  }

  // 可点行：仅左侧「标题 + ›」响应点击，右侧说明文字不可点
  @Builder
  ActionRow(tag: string, label: string, hint: string, tone: string) {
    Row() {
      Row() {
        Text(label)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(tone === 'danger' ? $r('app.color.c_danger') : $r('app.color.c_text_primary'))

        Text('›')
          .fontSize(18)
          .fontColor(tone === 'danger' ? $r('app.color.c_danger') : $r('app.color.c_primary'))
          .margin({ left: 4 })
      }
      .padding({ left: 0, right: 12, top: 13, bottom: 13 })
      .onClick(() => {
        this.onDataAction(tag)
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

      Blank()

      Text(hint)
        .fontSize(11)
        .fontColor(tone === 'warn' ? $r('app.color.c_warn') : $r('app.color.c_text_muted'))
    }
    .width('100%')
  }

  // 值会随状态变化的两行：不能走带值参数的 @Builder（参数不会重算），这里直接读 this 状态
  @Builder
  ActionRowLive(tag: string, label: string, kind: number) {
    Row() {
      Row() {
        Text(label)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.c_text_primary'))

        Text('›')
          .fontSize(18)
          .fontColor($r('app.color.c_primary'))
          .margin({ left: 4 })
      }
      .padding({ right: 12, top: 13, bottom: 13 })
      .onClick(() => {
        this.onDataAction(tag)
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

      Blank()

      if (kind === 0) {
        Text(this.dailyGoal + ' 题 / 天')
          .fontSize(11)
          .fontColor($r('app.color.c_text_muted'))
      } else {
        Text(this.notifyEnabled ? '每天最多一条' : '已关闭')
          .fontSize(11)
          .fontColor(this.notifyEnabled ? $r('app.color.c_text_muted') : $r('app.color.c_warn'))
      }
    }
    .width('100%')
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
        Column({ space: 12 }) {
          Row() {
            Text('‹')
              .fontSize(32)
              .fontColor($r('app.color.c_text_primary'))
              .onClick(() => router.back())

            Text('设置')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')
          .padding({ top: 4 })

          Text('数据只在本机：这里决定怎么备份、导出与清除')
            .fontSize(12)
            .fontColor($r('app.color.c_text_secondary'))
            .width('100%')
            .margin({ bottom: 2 })

          // 学习设置
          Column({ space: 12 }) {
            Row() {
              Text('学习设置')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('按你的节奏')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')
            .padding({ bottom: 2 })

            this.ActionRowLive('dailygoal', '每日目标', 0)
            this.ActionRowLive('notify', '到期复习提醒', 1)
            this.ActionRow('notifytest', '发一条测试通知', '确认通知能到你手上', '')
            this.ActionRow('ai', 'AI 模型与连接', '配置 Agent 的模型 / API Key / 本地 Ollama', '')
            this.ActionRow('replaceplacement', '重新做诊断', '重测起点，不影响已练记录', '')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 数据管理
          Column() {
            Row() {
              Text('数据管理')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('本机数据')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')
            .padding({ bottom: 2 })

            this.ActionRow('backup', '立即备份', '生成整库快照', 'normal')
            Divider().color($r('app.color.c_chip'))
            this.ActionRow('restore', '从备份恢复', '覆盖当前数据', 'normal')
            Divider().color($r('app.color.c_chip'))
            this.ActionRow('export', '导出匿名作答数据', 'CSV · 无个人信息', 'normal')
            Divider().color($r('app.color.c_chip'))
            this.ActionRow('clear', '清除学习数据', '保留题库与备份', 'danger')
            Divider().color($r('app.color.c_chip'))
            this.ActionRow('clearAll', '删除题库与备份', '不可恢复', 'danger')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 演示工具
          Column() {
            Row() {
              Text('演示与诊断')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('仅演示')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')
            .padding({ bottom: 2 })

            this.ActionRow('demo', '模拟 7 天前复习', '回拨最后复习时间', 'warn')

            this.ActionRow('guide', '重看新手引导', '四步了解怎么用', '')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 本机信息
          Column() {
            Text('本机信息 · 只读')
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .width('100%')
              .padding({ bottom: 2 })

            Row() {
              Text('数据版本')
                .fontSize(14)
                .fontColor($r('app.color.c_text_secondary'))

              Blank()

              Text('v' + this.dataVersion +
                (this.dataIssues > 0 ? ' · ' + this.dataIssues + ' 项待处理' : ' · 正常'))
                .fontSize(11)
                .fontColor(this.dataIssues > 0 ? $r('app.color.c_warn') : $r('app.color.c_text_muted'))
            }
            .width('100%')
            .padding({ top: 12, bottom: 12 })

            Divider().color($r('app.color.c_chip'))

            Row() {
              Text('最近可用备份')
                .fontSize(14)
                .fontColor($r('app.color.c_text_secondary'))

              Blank()

              Text(this.backupText())
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')
            .padding({ top: 12, bottom: 12 })

            Divider().color($r('app.color.c_chip'))

            Row() {
              Text('关于知跃 AI')
                .fontSize(14)
                .fontColor($r('app.color.c_text_secondary'))

              Blank()

              Text('v' + this.appVersion + ' · 端侧计算')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')
            .padding({ top: 12, bottom: 12 })
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
          .alignItems(HorizontalAlign.Start)

          Text('所有学习数据仅保存在本机，不上传服务器')
            .fontSize(11)
            .fontColor($r('app.color.c_text_muted'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 4, bottom: 20 })
        }
        .width('100%')
        .constraintSize({ minHeight: '100%' })
        .padding({ left: 18, right: 18, top: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)

      BottomNav({ active: '' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
    .bindSheet(this.showGoalSheet, this.DailyGoalSheet(), {
      height: 260,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.c_card'),
      onDisappear: () => {
        this.showGoalSheet = false
      }
    })
  }

  // 每日目标选择：只改目标，不动已有数据
  @Builder
  DailyGoalSheet() {
    Column({ space: 14 }) {
      Row() {
        Text('每天想练多少题')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))

        Blank()

        Text('完成即达成')
          .fontSize(11)
          .fontColor($r('app.color.c_text_muted'))
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach([10, 20, 30, 40], (value: number) => {
          Text(value + ' 题')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.dailyGoal === value ? $r('app.color.c_card') : $r('app.color.c_primary'))
            .backgroundColor(this.dailyGoal === value ? $r('app.color.c_primary') : $r('app.color.c_primary_soft'))
            .borderRadius(18)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .margin({ right: 10, bottom: 10 })
            .onClick(() => {
              this.applyDailyGoal(value)
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        }, (value: number) => value.toString())
      }
      .width('100%')

      Text('目标只影响首页的今日进度提示，不会改变出题逻辑。')
        .fontSize(11)
        .fontColor($r('app.color.c_text_muted'))
        .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 16 })
    .alignItems(HorizontalAlign.Start)
  }
}
