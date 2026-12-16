/**
 * 知跃 AI - 个人形象服务
 *
 * 头像目前用"预设头像"实现：不申请相册权限、不引入外部图片，
 * 换头像只改一个 id，端侧存储。后续要接系统相册时，
 * 只需要把 label 换成图片 URI，其余调用方不用改。
 */

import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'

const STORE_NAME: string = 'learning_prefs'
const AVATAR_KEY: string = 'profile_avatar'
const DEFAULT_AVATAR_ID: string = 'zy'

export interface AvatarOption {
  id: string
  label: string
  background: string
  color: string
}

// 预设头像：第一个是默认头像（未设置时使用）
export const AVATAR_OPTIONS: AvatarOption[] = [
  { id: 'zy', label: 'ZY', background: '#E8EEFF', color: '#3157B7' },
  { id: 'zhi', label: '知', background: '#DBEAFE', color: '#1D4ED8' },
  { id: 'yue', label: '跃', background: '#DCFCE7', color: '#15803D' },
  { id: 'xue', label: '学', background: '#FEF3C7', color: '#B45309' },
  { id: 'jin', label: '进', background: '#FCE7F3', color: '#BE185D' },
  { id: 'bu', label: '步', background: '#E5F7F4', color: '#0D9488' },
  { id: 'ai', label: 'AI', background: '#EDE9FE', color: '#6D28D9' }
]

// 按 id 取头像配置，找不到时回退默认
export function getAvatarOption(id: string): AvatarOption {
  for (let i = 0; i < AVATAR_OPTIONS.length; i++) {
    if (AVATAR_OPTIONS[i].id === id) {
      return AVATAR_OPTIONS[i]
    }
  }
  return AVATAR_OPTIONS[0]
}

// 读取当前头像 id
export async function loadAvatarId(
  context: common.UIAbilityContext
): Promise<string> {
  try {
    const store = await preferences.getPreferences(context, STORE_NAME)
    const value = await store.get(AVATAR_KEY, DEFAULT_AVATAR_ID)
    return value as string
  } catch (err) {
    return DEFAULT_AVATAR_ID
  }
}

// 保存头像 id
export async function saveAvatarId(
  context: common.UIAbilityContext,
  id: string
): Promise<void> {
  const store = await preferences.getPreferences(context, STORE_NAME)
  await store.put(AVATAR_KEY, id)
  await store.flush()
}
