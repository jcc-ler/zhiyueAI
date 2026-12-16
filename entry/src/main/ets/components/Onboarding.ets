/**
 * 首次进入的新手引导
 *
 * 四步，每步只说一件事：今天练什么 → 不知道练什么交给谁 → 底部五个入口是什么 → 随时能重看。
 * 用半透明遮罩 + 一张卡片实现，不依赖具体控件坐标，窗口尺寸变化时不会错位。
 */

@Component
export struct OnboardingGuide {
  @State step: number = 0
  // 完成或跳过时回调，由页面负责落盘状态
  onDone: () => void = () => {
  }

  private total(): number {
    return 4
  }

  private title(): string {
    if (this.step === 0) {
      return '先练今天这三件事'
    }
    if (this.step === 1) {
      return '不知道练什么，就交给它'
    }
    if (this.step === 2) {
      return '底部这五个入口'
    }
    return '随时可以再看一遍'
  }

  private body(): string {
    if (this.step === 0) {
      return '首页最上面那张卡就是今天的任务：词汇、语法、智能练习各一轮。做完一项会打勾，进度条自己往前走。'
    }
    if (this.step === 1) {
      return '「AI 学习处方」会按你的目标和当前掌握度排题。第一次先做 6 道诊断，之后每一轮都按你的真实作答调整。'
    }
    if (this.step === 2) {
      return '首页看今日任务 · 报告看数据与诊断 · 学习挑练习模式 · 导师可以问题目 · 我的改目标和备份。'
    }
    return '在「我的 → 设置」里可以重新打开这份引导。所有学习数据只存在本机，不会上传。'
  }

  private hint(): string {
    if (this.step === 0) {
      return '每轮 5~10 分钟就能完成'
    }
    if (this.step === 1) {
      return '目标可在首页右上角「目标」处切换'
    }
    if (this.step === 2) {
      return '底栏在大多数页面都会保留'
    }
    return '数据可备份、可导出、可清除'
  }

  private finish(): void {
    this.onDone()
  }

  @Builder
  Dots() {
    Row({ space: 6 }) {
      ForEach([0, 1, 2, 3], (item: number) => {
        Column()
          .width(item === this.step ? 18 : 6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(item === this.step ? $r('app.color.c_primary') : $r('app.color.c_border'))
      }, (item: number) => item.toString())
    }
    .justifyContent(FlexAlign.Center)
    .width('100%')
  }

  build() {
    Stack() {
      // 遮罩：拦住下方所有点击，避免引导期间误触
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(15, 23, 42, 0.72)')

      Column({ space: 14 }) {
        Row() {
          Text('新手引导 · ' + (this.step + 1) + ' / ' + this.total())
            .fontSize(11)
            .fontColor($r('app.color.c_text_muted'))

          Blank()

          Text('跳过')
            .fontSize(12)
            .fontColor($r('app.color.c_text_muted'))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .onClick(() => {
              this.finish()
            })
        }
        .width('100%')

        Text(this.title())
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))
          .width('100%')

        Text(this.body())
          .fontSize(13)
          .fontColor($r('app.color.c_text_body'))
          .lineHeight(21)
          .width('100%')

        Text(this.hint())
          .fontSize(11)
          .fontColor($r('app.color.c_success'))
          .width('100%')

        this.Dots()

        Row({ space: 10 }) {
          if (this.step > 0) {
            Button('上一步')
              .layoutWeight(1)
              .height(46)
              .fontSize(14)
              .fontColor($r('app.color.c_primary'))
              .backgroundColor($r('app.color.c_primary_soft'))
              .borderRadius(14)
              .onClick(() => {
                this.step = this.step - 1
              })
          }

          Button(this.step === this.total() - 1 ? '开始使用' : '下一步')
            .layoutWeight(2)
            .height(46)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.c_on_primary'))
            .backgroundColor($r('app.color.c_primary'))
      .linearGradient({ angle: 135, colors: [[$r('app.color.c_primary'), 0], [$r('app.color.c_primary_deep'), 1]] })
            .borderRadius(14)
            .onClick(() => {
              if (this.step === this.total() - 1) {
                this.finish()
              } else {
                this.step = this.step + 1
              }
            })
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('88%')
      .padding(20)
      .backgroundColor($r('app.color.c_card'))
      .borderRadius(20)
      .shadow({ radius: 24, color: 'rgba(15, 23, 42, 0.28)', offsetY: 8 })
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Center)
  }
}
