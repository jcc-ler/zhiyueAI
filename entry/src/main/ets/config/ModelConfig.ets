/**
 * 本地模型配置（已加入 .gitignore，请勿提交 Key）
 *
 * 修改 apiKey / apiBase / model 后重新构建即可生效。
 */
export interface ModelConfigShape {
  apiBase: string
  apiKey: string
  model: string
}

export const MODEL_CONFIG: ModelConfigShape = {
  apiBase: 'https://api.deepseek.com/v1',
  apiKey: '',
  model: 'deepseek-chat'
}
