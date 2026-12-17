/**
 * 知跃 AI 桌面服务卡片（2x2）
 *
 * 卡片只回答一个问题：今天先练什么。
 *   · 今日处方标题（最弱知识点）
 *   · 掌握度、到期复习数
 *   · 「去练习」直达 AI 练习；「自选模块」直达自由练习
 *
 * 数据由 EntryFormAbility / WidgetSync 通过 FormBindingData 推送；
 * 卡片环境只支持部分组件与属性，因此这里只用 Text / Row / Column / Button。
 */

let storage = new LocalStorage();

@Entry(storage)
@Component
struct ZhiyueWidgetCard {
  @LocalStorageProp('headline') headline: string = '正在生成今日处方';
  @LocalStorageProp('weakest') weakest: string = '读取本地学习数据';
  @LocalStorageProp('mastery') mastery: string = '--';
  @LocalStorageProp('due') due: string = '0';
  @LocalStorageProp('today') today: string = '今日 0 题';
  @LocalStorageProp('updated') updated: string = '--';

  build() {
    Column({ space: 6 }) {
      // 标题行
      Row() {
        Text('知跃 AI')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_primary'))

        Blank()

        Text(this.updated)
          .fontSize(9)
          .fontColor($r('app.color.c_text_muted'))
      }
      .width('100%')

      Text('今日处方')
        .fontSize(9)
        .fontColor($r('app.color.c_warn'))
        .width('100%')

      // 今日主攻
      Text(this.headline)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.c_text_primary'))
        .maxLines(2)
        .lineHeight(21)
        .width('100%')

      // 指标行
      Row() {
        Text('最弱 ' + this.weakest)
          .fontSize(9)
          .fontColor($r('app.color.c_text_secondary'))
          .maxLines(1)
          .layoutWeight(1)

        Text('掌握 ' + this.mastery)
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_success'))
      }
      .width('100%')

      Row() {
        Text('待复习 ' + this.due + ' 个知识点')
          .fontSize(9)
          .fontColor($r('app.color.c_text_muted'))
          .layoutWeight(1)

        Text('自选模块 ›')
          .fontSize(9)
          .fontColor($r('app.color.c_primary'))
          .onClick(() => {
            postCardAction(this, {
              action: 'router',
              abilityName: 'EntryAbility',
              params: { page: 'module' }
            });
          })
      }
      .width('100%')

      Row() {
        Text(this.today)
          .fontSize(9)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.c_primary'))
          .layoutWeight(1)

        Text('今日任务 ›')
          .fontSize(9)
          .fontColor($r('app.color.c_text_secondary'))
          .onClick(() => {
            postCardAction(this, {
              action: 'router',
              abilityName: 'EntryAbility',
              params: { page: 'today' }
            });
          })
      }
      .width('100%')

      Button('去练习')
        .width('100%')
        .height(30)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.c_primary'))
        .borderRadius(15)
        .onClick(() => {
          postCardAction(this, {
            action: 'router',
            abilityName: 'EntryAbility',
            params: { page: 'practice' }
          });
        })
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor($r('app.color.c_card'))
    .borderRadius(16)
    .justifyContent(FlexAlign.SpaceBetween)
  }
}
