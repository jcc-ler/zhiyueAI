/**
 * 知跃 AI - 可信内容发布者白名单（P1-05）
 *
 * 内容包 manifest 可以声明 publisher（发布者 ID）和 signature（签名串）。
 * 这里的白名单用于判断"这个发布者是否是老师/团队认可的"。
 *
 * 说明（诚实边界）：
 *   · 当前版本做的是"发布者指纹白名单 + 签名必填策略"，
 *     即：requireSignature 的包必须带签名，且 publisher 必须在白名单里；
 *   · 真正的公钥验签需要把发布者公钥（DER）内置到 App 并用
 *     cryptoFramework.createVerify() 校验，需在真机上完成一次联通测试后启用；
 *   · 在白名单为空时，未签名内容包默认按"未验证来源"处理（导入时明确提示）。
 */

export interface TrustedPublisher {
  id: string
  name: string
  // 公钥指纹（SHA-256 前 16 位即可），用于人工核对，不参与密码学运算
  keyFingerprint: string
}

export const TRUSTED_PUBLISHERS: TrustedPublisher[] = [
  // 示例（未启用）：{ id: 'zhiyue-teacher', name: '知跃教研组', keyFingerprint: '' }
]

export function findPublisher(id: string): TrustedPublisher | undefined {
  for (let i = 0; i < TRUSTED_PUBLISHERS.length; i++) {
    if (TRUSTED_PUBLISHERS[i].id === id) {
      return TRUSTED_PUBLISHERS[i]
    }
  }
  return undefined
}

export function isTrustedPublisher(id: string): boolean {
  return findPublisher(id) !== undefined
}
