/**
 * 语法专项入口（兼容旧路由）
 *
 * 语法专项不再维护第二套答题页：直接复用 AI 练习的处方、证据融合、错题本与曝光记录，
 * 只是把排题范围收窄到语法知识点（见 PracticeService.buildGrammarPlan）。
 * 这样"语法专项"和"智能练习"写的是同一份 BKT / 事件流，报告不会再出现两套数据。
 */

import { router } from '@kit.ArkUI'
import { requestPracticeMode } from '../services/PracticeService'

@Entry
@Component
struct Grammar {
  aboutToAppear(): void {
    requestPracticeMode('grammar')
    router.replaceUrl({ url: 'pages/Practice' })
  }

  build() {
    Column() {
      LoadingProgress()
        .width(40)
        .height(40)
        .color($r('app.color.c_primary'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.c_inner_soft'))
  }
}
