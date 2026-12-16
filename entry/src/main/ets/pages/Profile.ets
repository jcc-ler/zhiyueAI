/**
 * 知跃 AI - 个人主页
 *
 * 入口：首页右上角的圆形头像。
 * 内容：身份与学习历程、学习目标、数据总览、成就徽章、数据管理。
 * 学习工具类入口统一收在学习中心页，这里不再重复。
 *
 * 设计原则：这里只呈现"由真实作答算出来的"数据，
 * 没有数据时显示占位符或"未解锁"，不编造数字。
 */

import { promptAction, router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { LearningStatistics } from '../models/LearningModels'
import {
  getLearningDays,
  getLearningStatistics,
  getLearningStreak
} from '../services/LearningDataService'
import { getPracticeSessionCount, getWrongCount } from '../services/PracticeService'
import { getSessionCountFromEvents } from '../services/LearningDataService'
import { BKTState, getBKTStates } from '../algorithms/BKTService'
import { getAllKnowledgePointIds, getKnowledgePointById, getGoalLabel, LEARNING_GOALS, LearningGoalOption } from '../models/KnowledgeCatalog'
import { loadLearningGoal, saveLearningGoal } from '../services/GoalService'
import { loadRawAnswerEvents } from '../services/AnswerSubmissionService'
import {
  AVATAR_OPTIONS,
  AvatarOption,
  getAvatarOption,
  loadAvatarId,
  saveAvatarId
} from '../services/ProfileService'

interface Achievement {
  id: string
  icon: string
  title: string
  desc: string
  unlocked: boolean
}

// 固定的标签，数值放在 @State 数组里由 Builder 内部读取。
// 原因：@Builder 的参数是按值传递的，直接传状态值不会触发刷新。
const HERO_LABELS: string[] = ['学习天数', '连续天数', '已掌握']
const STAT_LABELS: string[] = ['累计答题', '正确率', '平均掌握度', '练习轮次', '待重做错题', '已解锁成就']

@Component
export struct Profile {
  @State loading: boolean = true
  @State days: number = 0
  @State streak: number = 0
  @State answered: number = 0
  @State accuracy: number = -1
  @State mastery: number = 0
  @State testedCount: number = 0
  @State studyMinutes: number = 0
  // 与首页共用同一份错题数
  @StorageLink('wrongCount') wrongCount: number = 0
  @State masteredKps: number = 0
  @State sessions: number = 0
  @State achievements: Achievement[] = []
  @State avatarId: string = 'zy'
  @State avatarLabel: string = 'ZY'
  @State avatarBackground: string = '#E8EEFF'
  @State avatarColor: string = '#3157B7'
  // 供 @Builder 内部读取的展示值
  @State heroValues: string[] = ['0', '0', '0']
  @State statValues: string[] = ['0', '--', '0%', '0', '0', '0']
  @State badgePop: boolean = false
  @State showAvatarPicker: boolean = false
  // P1-04：数据体检
  // P1-02：学习目标
  // 学习目标是跨页状态：首页与"我的"共用 AppStorage 同一份，避免两处显示不一致
  @StorageLink('learningGoal') goal: string = 'cet4'
  // 设置页改动数据后自增，用来触发本页重新加载
  @StorageLink('dataDirty') @Watch('reloadOnDirty') dataDirty: number = 0

  aboutToAppear(): void {
    this.loadData()
  }

  private reloadOnDirty(): void {
    this.loadData()
  }

  private async loadData(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext

      const stats: LearningStatistics = await getLearningStatistics(context)
      this.days = await getLearningDays(context)
      this.streak = await getLearningStreak(context)
      this.wrongCount = await getWrongCount(context)
      const rawSessions = await getPracticeSessionCount(context)
      this.sessions = rawSessions > 0 ? rawSessions : await getSessionCountFromEvents(context)

      this.answered = stats.grammarTotal + stats.practiceTotal
      const correct = stats.grammarCorrect + stats.practiceCorrect
      this.accuracy = this.answered === 0
        ? -1
        : Math.round(correct / this.answered * 100)

      const states: BKTState[] = await getBKTStates(context, getAllKnowledgePointIds())
      let sum = 0
      let practiced = 0
      let mastered = 0
      for (let i = 0; i < states.length; i++) {
        // 只有练过的点才进平均，避免"累计答题 0、平均掌握度 15%"的矛盾
        if (states[i].attempts > 0) {
          sum += states[i].masteryProbability
          practiced++
        }
        const point = getKnowledgePointById(states[i].knowledgePointId)
        const target = point === undefined ? 0.85 : point.targetMastery
        if (states[i].masteryProbability >= target) {
          mastered++
        }
      }
      this.mastery = practiced === 0 ? -1 : Math.round(sum / practiced * 100)
      this.masteredKps = mastered
      this.testedCount = practiced
      // 累计学习时长：单题最多计 2 分钟，避免挂机
      const rawEvents = await loadRawAnswerEvents(context)
      let minutes = 0
      for (let i = 0; i < rawEvents.length; i++) {
        minutes += Math.min(rawEvents[i].durationMs, 120000)
      }
      this.studyMinutes = Math.round(minutes / 60) / 1000

      this.achievements = this.buildAchievements()

      // 头像：未设置时是默认的 ZY 图标
      const avatarId = await loadAvatarId(context)
      const avatar = getAvatarOption(avatarId)
      this.avatarId = avatar.id
      this.avatarLabel = avatar.label
      this.avatarBackground = avatar.background
      this.avatarColor = avatar.color

      // 同步给 @Builder 读取的展示数组
      const unlocked = this.achievements.filter((a: Achievement) => a.unlocked).length
      this.heroValues = [this.days.toString(), this.streak.toString(), this.masteredKps.toString()]
      this.statValues = [
        this.answered.toString(),
        this.accuracyText(),
        this.mastery < 0 ? '--' : this.mastery + '%',
        this.sessions.toString(),
        this.wrongCount.toString(),
        unlocked.toString()
      ]

      this.loading = false
      this.badgePop = false
      setTimeout(() => {
        animateTo({ duration: 520, curve: Curve.ExtremeDeceleration }, () => {
          this.badgePop = true
        })
      }, 120)
      this.goal = await loadLearningGoal(context)
      // 设置页做完破坏性操作后，靠这个计数把本页拉回最新
      this.dataDirty = this.dataDirty
    } catch (err) {
      console.error('个人主页数据加载失败：' + JSON.stringify(err))
      this.loading = false
    }
  }

  // P1-02：切换学习目标。目标只影响排题候选范围，不改动已有掌握度。
  private async selectGoal(goal: string): Promise<void> {
    if (this.goal === goal) {
      return
    }
    try {
      const context = getContext(this) as common.UIAbilityContext
      await saveLearningGoal(context, goal)
      this.goal = goal
      // 和首页保持一致：目标只改排题范围，不重置诊断（要重测去 设置 → 重新做诊断）
      AppStorage.setOrCreate('goalChanged', Date.now())
      promptAction.showToast({ message: '已切换到「' + getGoalLabel(goal) + '」，之后按新范围排题' })
    } catch (err) {
      promptAction.showToast({ message: '保存学习目标失败' })
    }
  }

  private buildAchievements(): Achievement[] {
    return [
      {
        id: 'first',
        icon: '初',
        title: '迈出第一步',
        desc: '完成第一次作答',
        unlocked: this.answered >= 1
      },
      {
        id: 'streak',
        icon: '连',
        title: '连续 3 天',
        desc: '连续学习三天',
        unlocked: this.streak >= 3
      },
      {
        id: 'clean',
        icon: '净',
        title: '错题清零',
        desc: '答对全部错题',
        unlocked: this.answered >= 5 && this.wrongCount === 0
      },
      {
        id: 'master',
        icon: '掌',
        title: '掌握五个知识点',
        desc: '5 个知识点达到目标',
        unlocked: this.masteredKps >= 5
      },
      {
        id: 'persist',
        icon: '恒',
        title: '完成 10 轮练习',
        desc: '累计十轮智能练习',
        unlocked: this.sessions >= 10
      }
    ]
  }

  private async selectAvatar(id: string): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      await saveAvatarId(context, id)
      const option = getAvatarOption(id)
      this.avatarId = option.id
      this.avatarLabel = option.label
      this.avatarBackground = option.background
      this.avatarColor = option.color
      promptAction.showToast({ message: '头像已更新' })
    } catch (err) {
      promptAction.showToast({ message: '保存头像失败，请重试' })
    }
  }

  private goalDescription(): string {
    for (let i = 0; i < LEARNING_GOALS.length; i++) {
      if (LEARNING_GOALS[i].id === this.goal) {
        return LEARNING_GOALS[i].description
      }
    }
    return ''
  }

  private accuracyText(): string {
    return this.accuracy < 0 ? '--' : this.accuracy + '%'
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 14 }) {
          // 顶部栏
          Row() {
            Text('个人主页')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')

          // 身份卡
          Column({ space: 14 }) {
            Row() {
              Text(this.avatarLabel)
                .fontSize(this.avatarLabel.length > 1 ? 20 : 26)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.avatarColor)
                .width(64)
                .height(64)
                .textAlign(TextAlign.Center)
                .backgroundColor(this.avatarBackground)
                .borderRadius(32)
                .border({ width: 1, color: $r('app.color.c_border') })

              Column({ space: 6 }) {
                Text('知跃学习者')
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.c_text_primary'))

                Text(this.days === 0
                  ? '还没有学习记录，从今天开始吧'
                  : '已学习 ' + this.days + ' 天 · 连续 ' + this.streak + ' 天')
                  .fontSize(12)
                  .fontColor($r('app.color.c_text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .margin({ left: 14 })
            }
            .width('100%')

            // 换头像是低频操作：默认收起，避免一排色圈常驻占位
            Row({ space: 4 }) {
              Text('换头像')
                .fontSize(11)
                .fontColor($r('app.color.c_primary'))

              Text(this.showAvatarPicker ? '▴' : '▾')
                .fontSize(10)
                .fontColor($r('app.color.c_primary'))
            }
            .onClick(() => {
              this.showAvatarPicker = !this.showAvatarPicker
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

            if (this.showAvatarPicker) {
            Column({ space: 8 }) {

              Row({ space: 8 }) {
                ForEach(AVATAR_OPTIONS, (option: AvatarOption) => {
                  Text(option.label)
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(option.color)
                    .width(34)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .backgroundColor(option.background)
                    .borderRadius(17)
                    .border({
                      width: this.avatarId === option.id ? 2 : 0,
                      color: $r('app.color.c_primary')
                    })
                    .onClick(() => {
                      this.selectAvatar(option.id)
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                }, (option: AvatarOption) => option.id + '-' +
                  (this.avatarId === option.id ? '1' : '0'))
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            }

            Row({ space: 10 }) {
              this.HeroBadge(0)
              this.HeroBadge(1)
              this.HeroBadge(2)
            }
            .width('100%')
          }
          .width('100%')
          .padding(18)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(18)

          // P1-02 学习目标：决定智能处方先练哪一类知识点（就放在头像卡下面，先定目标再看数据）
          Column({ space: 10 }) {
            Row() {
              Text('学习目标')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text('影响排题范围')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(LEARNING_GOALS, (option: LearningGoalOption) => {
                Text(option.label)
                  .fontSize(12)
                  .fontColor(this.goal === option.id ? $r('app.color.c_card') : $r('app.color.c_primary'))
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .backgroundColor(this.goal === option.id ? $r('app.color.c_primary') : $r('app.color.c_primary_soft'))
                  .borderRadius(12)
                  .margin({ right: 8, bottom: 8 })
                  .onClick(() => {
                    this.selectGoal(option.id)
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              }, (option: LearningGoalOption) => option.id)
            }
            .width('100%')

            Text(this.goalDescription())
              .fontSize(11)
              .fontColor($r('app.color.c_text_secondary'))
              .lineHeight(17)
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)
          // 数据总览
          Column({ space: 12 }) {
            Text('数据总览')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .width('100%')

            Row({ space: 12 }) {
              this.StatCard(0)
              this.StatCard(1)
              this.StatCard(2)
            }
            .width('100%')

            Row({ space: 12 }) {
              this.StatCard(3)
              this.StatCard(4)
              this.StatCard(5)
            }
            .width('100%')

            Text('已测 ' + this.testedCount + ' / ' + getAllKnowledgePointIds().length + ' 个知识点 · ' +
              (this.studyMinutes < 1 ? '累计学习不足 1 分钟' : '累计学习 ' + this.studyMinutes.toFixed(0) + ' 分钟'))
              .fontSize(10)
              .fontColor($r('app.color.c_text_muted'))
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })

          // 成就
          Column({ space: 12 }) {
            Row() {
              Text('成就')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))

              Blank()

              Text(this.achievements.filter((a: Achievement) => a.unlocked).length +
                ' / ' + this.achievements.length)
                .fontSize(12)
                .fontColor($r('app.color.c_text_secondary'))
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
              ForEach(this.achievements, (item: Achievement) => {
                Column({ space: 6 }) {
                  Text(item.icon)
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(item.unlocked ? $r('app.color.c_card') : $r('app.color.c_text_muted'))
                    .width(40)
                    .height(40)
                    .textAlign(TextAlign.Center)
                    .backgroundColor(item.unlocked ? $r('app.color.c_primary') : $r('app.color.c_chip'))
                    .borderRadius(20)
                    .scale({
                      x: item.unlocked && this.badgePop ? 1 : (item.unlocked ? 0.86 : 1),
                      y: item.unlocked && this.badgePop ? 1 : (item.unlocked ? 0.86 : 1)
                    })
                    .opacity(item.unlocked && !this.badgePop ? 0 : 1)
                    .shadow({
                      radius: item.unlocked ? 10 : 0,
                      color: $r('app.color.c_shadow'),
                      offsetX: 0,
                      offsetY: 3
                    })
                    .animation({ duration: 460, curve: Curve.ExtremeDeceleration })

                  Text(item.title)
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(item.unlocked ? $r('app.color.c_text_primary') : $r('app.color.c_text_muted'))
                    .maxLines(2)

                  Text(item.desc)
                    .fontSize(9)
                    .fontColor($r('app.color.c_text_muted'))
                    .maxLines(2)
                }
                .width('31%')
                .padding({ top: 12, bottom: 12 })
                .alignItems(HorizontalAlign.Center)
                .backgroundColor(item.unlocked ? $r('app.color.c_surface_soft') : $r('app.color.c_card'))
                .borderRadius(12)
                .border({ width: 1, color: item.unlocked ? $r('app.color.c_primary_soft') : $r('app.color.c_divider') })
                .animation({ duration: 320, curve: Curve.EaseOut })
                .margin({ bottom: 10 })
              }, (item: Achievement) => item.id + '-' + (item.unlocked ? '1' : '0'))
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)
      .shadow({ radius: 18, color: $r('app.color.c_shadow_soft'), offsetX: 0, offsetY: 8 })
          .alignItems(HorizontalAlign.Start)

          // 设置：备份/恢复/导出/清除这类低频破坏性操作收进独立页面
          Column() {
            Row() {
              Row() {
                Text('设置')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.c_text_primary'))

                Text('›')
                  .fontSize(18)
                  .fontColor($r('app.color.c_primary'))
                  .margin({ left: 4 })
              }
              .padding({ left: 0, right: 12, top: 14, bottom: 14 })
              .onClick(() => {
                router.pushUrl({ url: 'pages/Settings' })
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

              Blank()

              Text('备份 · 恢复 · 导出 · 清除')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
          .backgroundColor($r('app.color.c_card'))
          .borderRadius(16)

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
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }

  @Builder
  HeroBadge(index: number) {
    Column({ space: 3 }) {
      Text(this.heroValues[index])
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.c_primary'))

      Text(HERO_LABELS[index])
        .fontSize(10)
        .fontColor($r('app.color.c_text_secondary'))
    }
    .layoutWeight(1)
    .padding({ top: 10, bottom: 10 })
    .backgroundColor($r('app.color.c_bg'))
    .borderRadius(10)
  }

  @Builder
  StatCard(index: number) {
    Column({ space: 4 }) {
      Text(this.statValues[index])
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.c_primary'))
        .maxLines(1)

      Text(STAT_LABELS[index])
        .fontSize(10)
        .fontColor($r('app.color.c_text_secondary'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .padding({ top: 12, bottom: 12 })
    .backgroundColor($r('app.color.c_surface_soft'))
    .borderRadius(12)
    .alignItems(HorizontalAlign.Center)
  }


}
