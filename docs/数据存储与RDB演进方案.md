# 数据存储结构与 RDB 演进方案（P1-03 交付物）

> 对应第二版任务书 P1-03：评估 Preferences 扩展边界并制定 RDB 演进方案。
> 结论先行：**当前规模（≤ 2000 条作答）继续使用 Preferences 是合理的；
> 超过约 5000 条事件后，单键体积与整块重写开销会明显恶化，应启动 RDB 迁移。**
> 本文给出数据字典、实测基线、表结构设计、迁移与回滚步骤。

---

## 一、数据字典（当前 Preferences：`learning_prefs`）

| 键 | 结构 | 规模 | 读写频率 | 生命周期 |
| --- | --- | --- | --- | --- |
| `learning_events` | `LearningEvent[]` | 上限 2000（`MAX_LEARNING_EVENTS`） | 每次作答写 1 次；报告页读全量 | 按条数滚动淘汰 |
| `answer_event_log` | `AnswerEvent[]` | 上限 4000（`MAX_RAW_ANSWER_EVENTS`） | 每次作答写 1 次 | 审计用，可归档 |
| `answer_applied_ids` | `string[]` | 上限 4000 | 每次作答写 1 次 | 幂等账本，可清理 |
| `answer_event_progress` | `Record<eventId, {stage, updatedAt}>` | ≤ 500（写盘裁剪） | 每阶段写 1 次 | 完成后置 done，随裁剪淘汰 |
| `answer_pending_queue` | `PendingAnswer[]` | 上限 500 | 失败/排队时写 | 恢复后清空 |
| `answer_failed_events` | `PendingAnswer[]` | 无硬上限（隔离区） | 连续失败 ≥5 次时写 | 人工排查后清理 |
| `bkt_knowledge_states` | `Record<kpId, BKTState>` | 12 个知识点 | 每次作答读改写 1 次 | 长期 |
| `vocab_word_states` | `Record<word, VocabularyWordState>` | ≤ 130 | 词汇自评时写 | 长期 |
| `exercise_exposure` | `Record<exerciseId, ItemExposure>` | ≤ 题库量（482 + 导入） | 每次作答写 1 次 | 长期，可归档 |
| `wrong_book` | `WrongRecord[]` | ≤ 题目数 | 答错/答对时写 | 长期 |
| `wrong_cleared_at` | `Record<exerciseId, timestamp>` | ≤ 题目数 | 答对清除时写 | 长期（顺序保护） |
| `practice_history` | `PracticeRecord[]` | 上限由业务控制 | 每轮练习写 1 次 | 报告用 |
| `imported_packs` | `ContentPack[]` | ≤ 200 题/包 | 导入、审核、回滚时写 | 长期 |
| `imported_packs_backup` | `ContentPack[]` | 同上 | 每次导入覆盖 | 回滚用 |
| `data_backup_<ts>_<tag>` | `BackupEnvelope` | ≤ 3 份 | 迁移/手动/恢复前 | 滚动保留 |
| `restore_in_progress` | `{backupKey, startedAt}` | 1 条 | 恢复期间 | 成功后删除 |
| `learning_goal` | `string` | 1 条 | 切换目标时 | 长期 |
| `data_schema_version` | `string` | 1 条 | 迁移时 | 长期 |

### 字段级要点

- `BKTState`：`masteryProbability / attempts / correctCount / updatedAt / halfLifeDays / lastEventId / lastEventAt`
- `AnswerEvent`：`eventId / sessionId / exerciseId / knowledgePointId / isCorrect / durationMs / difficulty / role / vocabWord / timestamp / schemaVersion`
- `ItemExposure`：`timesSeen / lastSeenAt / lastCorrect / lastEventId / lastEventAt`
- `WrongRecord`：`wrongCount / lastWrongAt / lastSelectedIndex / lastEventId / lastEventAt`
- `ContentPack.meta`：`packId / version / checksum(FNV) / digestSha256 / minAppVersion / knowledgeVersion / publisher / signature / requireSignature / questionCount`

---

## 二、容量与读写基线（2026-12-12 实测）

命令：`node tools/sim/run-storage-bench.mjs`

| 事件数 | 单条提交耗时 | 全量读事件 | 存储总量 | 最大单键 |
| --- | --- | --- | --- | --- |
| 1,000 | 2.10 ms | 0.3 ms | 约 1.0 MB | `answer_event_log` 379 KB |
| 5,000 | 11.35 ms | 0.6 ms | 约 4.0 MB | `answer_event_log` 1,525 KB |
| 10,000 | 23.76 ms | 0.6 ms | 约 5.9 MB | `exercise_exposure` 2,266 KB |

**读法**：

- 提交耗时随事件数近似线性上升（每条作答要重写多个整块 JSON），
  1 万条时单题 24 ms，在真机上还会叠加闪存写入，体验风险明显；
- `answer_event_log`、`exercise_exposure` 会先后越过 1 MB；
- 单值过大时，任何一次 `put` 都要整块序列化，并发覆盖风险也随之放大。

> 局限：以上为内存版 Preferences 的序列化 + 逻辑开销，不含真实闪存 IO；
> 真机数字需在目标设备上另测（见任务书 6.3 性能测试）。

---

## 三、决策

| 规模 | 决策 |
| --- | --- |
| ≤ 2,000 条事件（当前竞赛演示规模） | **继续使用 Preferences**，保留写锁、分键存储、条数上限与归档 |
| 2,000 ~ 5,000 条 | 观察真机提交耗时；启用归档（把 30 天前事件移出主键） |
| > 5,000 条 或 需要多进程/多页面并发写 | **启动 RDB 迁移**（按第四节执行） |

当前选择 Preferences 的理由：

1. 演示数据量小，导入/导出与"整库备份"反而更容易；
2. 已有写锁（`DataWriteLock`）保证单写入；
3. 事件、账本、检查点都已分键，单键体积可控；
4. 迁 RDB 会引入建表、升级、迁移失败回滚等额外风险，当前收益不足。

---

## 四、RDB 表结构设计（RelationalStore）

### 4.1 表与主键

| 表 | 主键 | 唯一约束 | 索引 | 说明 |
| --- | --- | --- | --- | --- |
| `knowledge_state` | `knowledge_point_id` | — | `updated_at` | 每知识点一行 |
| `answer_event` | `event_id` | `event_id` | `(knowledge_point_id, timestamp)`、`(session_id)` | 原始事实，只插入 |
| `answer_progress` | `event_id` | — | `stage` | 阶段检查点，完成后可删 |
| `exercise_exposure` | `exercise_id` | — | `last_seen_at` | 曝光与去重 |
| `wrong_answer` | `exercise_id` | — | `last_wrong_at` | 错题本 |
| `wrong_clear` | `exercise_id` | — | — | 清除时间戳（顺序保护） |
| `practice_session` | `session_id` | — | `date` | 每轮练习 |
| `learning_event` | `event_id` | `event_id` | `(session_date)` | 统计事件 |
| `content_pack` | `pack_id` + `version` | `(pack_id, version)` | — | 内容包版本 |
| `vocabulary_state` | `word` | — | `updated_at` | 词级 BKT |
| `user_profile` | `id`（固定 1 行） | — | — | 目标、头像等偏好 |

### 4.2 事务边界

- **一次作答**：`answer_event` 插入 + `answer_progress` 更新 + 派生状态更新（BKT/曝光/错题/统计）放在**同一事务**；
  任一失败整体回滚，恢复时按 `answer_event` 重放。
- **内容包切换**：`content_pack` 插入新版本 + 更新 `active_pack` 指针，同一事务。
- **备份恢复**：先写 `restore_marker`，再批量替换，最后清标记；中断后按标记重试（与当前 Preferences 方案一致）。

### 4.3 迁移策略（双读单写）

1. 建表 + 建索引（幂等脚本，记录 `schema_version`）；
2. 把 Preferences 现有键逐条导入 RDB，**导入时逐条校验**（事件数、attempts 合计、错题数）；
3. 切换期：**写 RDB，读 RDB，Preferences 只读兜底**；发现缺数据时回填；
4. 稳定 1 个版本后删除 Preferences 旧键；
5. 失败回滚：保留 Preferences 全量备份，`schema_version` 不匹配时回到只读 Preferences。

### 4.4 迁移验收清单

- [ ] 1000 / 5000 / 10000 条事件迁移后，`attempts`、`wrongCount`、`timesSeen` 与源数据逐项一致；
- [ ] 迁移中断后重启，可继续或安全回滚，不产生重复事件；
- [ ] 同一 `event_id` 重复导入被唯一约束拒绝（幂等）；
- [ ] 事件表按知识点查询 < 50 ms（真机目标）；
- [ ] 备份/恢复在新存储下仍可用。

---

## 五、风险与缓解

| 风险 | 缓解 |
| --- | --- |
| 单键过大导致整块重写变慢 | 已分键；超过 5,000 条触发 RDB 评估；事件日志按 30 天归档 |
| 并发写互相覆盖 | `DataWriteLock` 单写入串行；提交链 FIFO |
| 迁移失败丢数据 | 迁移前自动备份；迁移脚本幂等；校验不通过不切换 |
| 备份恢复残留快照外数据 | 已实现"完整快照语义"（P1-01）：差集删除 + 标记重试 |
| 真机 IO 与内存基线差异 | 任务书 6.3 要求真机 P50/P95 实测，本文数字仅作趋势参考 |

---

## 六、结论

- 当前实现满足"小规模稳定"：分键存储、写锁、幂等账本、阶段检查点、完整快照恢复都已就位；
- 容量拐点在 5,000 条事件左右，届时按第四节迁移；
- 迁移不是本轮必做项（任务书明确不强制建设独立后端/RDB），但**决策依据、表结构、迁移与回滚步骤已经就绪**。
