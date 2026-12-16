/**
 * 底部导航栏（跨页面常驻）
 *
 * 首页 Index 自己保留了同一套导航（它同时负责五个主模块的跳转），
 * 其余页面复用这里的实现，保证任何时候都能一键切回主模块。
 */

import { router } from '@kit.ArkUI'

@Component
export struct BottomNav {
  @Prop active: string = ''
  // true = 作为主页面内的一部分（只改状态）；false = 独立二级页面（切完退回主页面）
  @Prop embedded: boolean = false

  private backToMain(): void {
    try {
      router.back({ url: 'pages/Index' })
    } catch (err) {
      router.replaceUrl({ url: 'pages/Index' })
    }
  }

  // 切换主模块：只改共享状态；只有在二级页面里才需要退回主页面
  private switchTab(tab: string): void {
    // 二级页面里点“已经高亮的那一项”也要能回到主模块，否则会卡在当前页
    animateTo({ duration: 260, curve: Curve.EaseOut }, () => {
      AppStorage.setOrCreate('activeTab', tab)
    })

    if (tab === this.active) {
      // 二级页面上点当前高亮项，同样回到该模块主页面
      if (!this.embedded) {
        this.backToMain()
      }
      return
    }


    if (this.embedded) {
      return
    }

    this.backToMain()
  }

  @Builder
  NavItem(tab: string, symbol: string) {
    Column() {
      Column({ space: 2 }) {
        Text(symbol)
          .fontSize(20)
          .fontColor(this.active === tab ? $r('app.color.c_primary') : $r('app.color.c_text_muted'))
          .scale({ x: this.active === tab ? 1.08 : 1, y: this.active === tab ? 1.08 : 1 })
          .animation({ duration: 200, curve: Curve.EaseOut })

        Text(tab)
          .fontSize(10)
          .fontWeight(this.active === tab ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.active === tab ? $r('app.color.c_primary') : $r('app.color.c_text_muted'))
      }
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(16)
      .backgroundColor(this.active === tab ? $r('app.color.c_primary_soft') : Color.Transparent)
      .animation({ duration: 220, curve: Curve.EaseOut })
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .accessibilityText(tab)
    .accessibilityLevel('yes')
    .onClick(() => {
      this.switchTab(tab)
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
  }

  // 中央主按钮：学习模块作为核心入口，单独凸起
  @Builder
  LearningButton() {
    Column({ space: 2 }) {
      Column() {
        Text('学')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_on_primary'))
      }
      .width(50)
      .height(50)
      .borderRadius(25)
      .backgroundColor($r('app.color.c_primary'))
      .justifyContent(FlexAlign.Center)
      .border({ width: 3, color: $r('app.color.c_card') })
      .shadow({
        radius: 10,
        color: 'rgba(49, 87, 183, 0.30)',
        offsetX: 0,
        offsetY: 4
      })

      Text('学习')
        .fontSize(10)
        .fontColor($r('app.color.c_primary'))
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .offset({ y: -12 })
    .onClick(() => {
      this.switchTab('学习')
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
  }

  build() {
    Column() {
      Row() {
        this.NavItem('首页', '⌂')
        this.NavItem('报告', '○')
        this.LearningButton()
        this.NavItem('导师', 'AI')
        this.NavItem('我的', '◉')
      }
      .width('100%')
      .height(64)
      .padding({ left: 6, right: 6 })
      .backgroundColor($r('app.color.c_card'))
      .borderRadius(32)
      .shadow({
        radius: 18,
        color: 'rgba(23, 37, 84, 0.12)',
        offsetX: 0,
        offsetY: 6
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 10 })
  }
}
