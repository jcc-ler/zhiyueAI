/**
 * 知跃 AI 桌面服务卡片（2*4，今日计划版）
 *
 * 与 2*2 卡片共用同一份快照：这里把"本周计划今天的两个知识点"摊开，
 * 再加今日进度，适合放在桌面第一屏当清单用。
 */

let planStorage = new LocalStorage();

@Entry(planStorage)
@Component
struct ZhiyuePlanCard {
  @LocalStorageProp('today') today: string = '今日 0 题';
  @LocalStorageProp('due') due: string = '0';
  @LocalStorageProp('plan1') plan1: string = '正在读取今日计划';
  @LocalStorageProp('plan2') plan2: string = '';
  @LocalStorageProp('updated') updated: string = '--';

  build() {
    Column({ space: 8 }) {
      Row() {
        Text('今日计划')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_primary'))

        Blank()

        Text(this.updated)
          .fontSize(9)
          .fontColor($r('app.color.c_text_muted'))
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('1')
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .width(18)
          .height(18)
          .textAlign(TextAlign.Center)
          .backgroundColor($r('app.color.c_primary'))
          .borderRadius(9)

        Text(this.plan1)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.c_text_primary'))
          .maxLines(1)
          .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('2')
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .width(18)
          .height(18)
          .textAlign(TextAlign.Center)
          .backgroundColor($r('app.color.c_success'))
          .borderRadius(9)

        Text(this.plan2.length > 0 ? this.plan2 : '（今天只排了一个点，可以自选模块）')
          .fontSize(13)
          .fontColor($r('app.color.c_text_body'))
          .maxLines(1)
          .layoutWeight(1)
      }
      .width('100%')

      Row() {
        Text(this.today)
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.c_primary'))

        Blank()

        Text('待复习 ' + this.due + ' 个')
          .fontSize(9)
          .fontColor($r('app.color.c_text_muted'))
      }
      .width('100%')

      Button('按计划开始')
        .width('100%')
        .height(28)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.c_primary'))
        .borderRadius(14)
        .onClick(() => {
          postCardAction(this, {
            action: 'router',
            abilityName: 'EntryAbility',
            params: { page: 'today' }
          });
        })
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor($r('app.color.c_card'))
    .borderRadius(16)
  }
}
