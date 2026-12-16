/**
 * 知跃 AI - 服务卡片扩展能力
 *
 * 负责卡片的添加 / 定时刷新 / 移除：
 *   onAddForm     返回占位数据，缓存 formId，随后推送真实快照
 *   onUpdateForm  系统按 form_config 的周期触发
 *   onRemoveForm  清理缓存的 formId
 *
 * 卡片数据由 WidgetSync 从 Preferences 重新计算，不依赖 App 页面是否在前台。
 */

import { Want } from '@kit.AbilityKit'
import { formBindingData, formInfo, FormExtensionAbility } from '@kit.FormKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import { WidgetSync } from '../services/WidgetSync'

const DOMAIN: number = 0x0001
const TAG: string = 'EntryFormAbility'

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const params = want.parameters
    const formId: string = params !== undefined
      ? params[formInfo.FormParam.IDENTITY_KEY] as string
      : ''
    hilog.info(DOMAIN, TAG, '卡片添加 formId=%{public}s', formId)

    WidgetSync.cacheFormId(this.context, formId).then(() => {
      return WidgetSync.pushUpdate(this.context, formId.length > 0 ? [formId] : [])
    }).catch((err: Error) => {
      hilog.error(DOMAIN, TAG, '卡片初始数据推送失败 %{public}s', err.message)
    })

    return formBindingData.createFormBindingData(WidgetSync.placeholder())
  }

  onUpdateForm(formId: string): void {
    hilog.info(DOMAIN, TAG, '卡片定时刷新 %{public}s', formId)
    WidgetSync.pushUpdate(this.context, [formId]).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, '卡片定时刷新失败 %{public}s', err.message)
    })
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, '卡片移除 %{public}s', formId)
    WidgetSync.uncacheFormId(this.context, formId).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, '卡片移除清理失败 %{public}s', err.message)
    })
  }

  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, TAG, '卡片事件 %{public}s %{public}s', formId, message)
    if (message === 'refresh') {
      WidgetSync.pushUpdate(this.context, [formId]).catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, '卡片手动刷新失败 %{public}s', err.message)
      })
    }
  }
}
