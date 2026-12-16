/**
 * 大模型题库入口（默认为空）
 *
 * 用离线流水线生成并覆盖本文件即可接入：
 *   node tools/llm/gen-questions.mjs --count=5 --install
 *
 * 生成的题目已经过结构校验与去重，可直接进入练习与 BKT 证据链。
 */

import { Exercise } from './ExerciseBank'

export const LLM_GENERATED_EXERCISES: Exercise[] = []
