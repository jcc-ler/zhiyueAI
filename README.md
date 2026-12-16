# 知跃 AI（ZhiYue AI）

> 版本 v1.2.0　｜　HarmonyOS NEXT 应用  
> 面向大学四六级备考的 **Agentic 自适应学习应用**：AI 学伴先理解你的目标，再调用 BKT 学习画像、错题、到期复习、今日计划和题库工具，
> 给出“今天做哪几题、为什么、做完有没有效果”；模型不可用或断网时可回退本地工具。
>
> 题库 **482 道**、**11 个练习模块**（4 个语法模块 + 6 本词书 + 我的题库）、**130 个词**；
> 支持自由选题、粘贴 JSON 导入自有题库，并用鸿蒙**服务卡片 / 系统通知 / TTS / 安全存储**把学习入口和凭据放回系统能力。

![Agent 云端规划](docs/screenshots/agent_cloud_plan.jpeg)

![首页](docs/screenshots/home.jpeg)

## 一句话说明它和普通学习 App 的区别

普通 App 只会告诉你"你该复习现在完成时"；知跃 AI 会进一步算出**今天这一轮做哪 6 道题、每道题的难度、为什么排它**，
并在练习结束后用前后掌握度变化证明这次练习有没有用。

## 核心能力

| 能力 | 实现位置 | 说明 |
| --- | --- | --- |
| **学习 Agent** | `services/AgentService.ets` + `AgentPlanner.ets` + `AgentTools.ets` + `pages/Tutor.ets` | 意图→规划→白名单工具（画像/错题/到期复习/今日计划/题库/排题）→结果→可执行动作；支持多轮上下文；展示执行轨迹、来源和一致性护栏 |
| **真实 LLM 配置** | `services/LlmConfigService.ets` + `config/ModelConfig.ets` + `pages/AiSettings.ets` | OpenAI 兼容接口；App 内配置 Base URL/模型/Key；支持 DeepSeek 或本机 Ollama；Key 存 AssetStoreKit；无 Key/断网自动回退 |
| 知识追踪 | `algorithms/BKTService.ets` | 标准 BKT 四参数模型，按知识点独立标定参数 |
| 证据融合 | `algorithms/EvidenceModel.ets` | 对错 + 作答时长 + 难度，β=0.7 的对数几率修正；无信号时退化为标准 BKT |
| 冷启动诊断 | `algorithms/PlacementSelector.ets` + `pages/Placement.ets` | 6 道自适应题，优先测 p≈0.5 的知识点，结果直接写入 BKT |
| 弱项诊断 | `algorithms/AdaptiveExerciseScheduler.ets` | 缺口 × 置信系数 × 就绪系数，前置未达标自动降权 |
| 题目调度 | `AdaptiveExerciseScheduler.ets` | 默认 EGS：按期望掌握度增益逐题选，单点≤4、复习≤2、前置链递归、曝光去重；`strategy:'quota'` 保留配额基线 |
| 可解释推荐 | 同上 `planSession()` | 输出 headline + 逐条 rationale，界面可直接展示 |
| 练习闭环 | `pages/Practice.ets` + `services/PracticeService.ets` | 练习前后掌握度快照、错题回顾、记录落盘 |
| 断点续做 | `PracticeService` 会话快照 | 每答一题落盘，中途退出重进可续做 |
| 语法专项 | `buildGrammarPlan()` | 复用练习闭环，只从语法知识点排题 |
| 自由练习 | `pages/ModulePractice.ets` + `buildFreePracticePlan()` | 11 个模块自由多选，题量 6/10/15、难度自适应/1/2/3 可选；不替用户做前置替换，但仍写回 BKT / 曝光 / 错题本 |
| 模块目录 | `models/ModuleCatalog.ets` | 4 个语法模块 + 6 本词书 + 我的题库；模块只描述"练什么"，题目由 ExerciseBank 统一提供 |
| 我的题库 | `services/ContentPackService.ets` | 粘贴 JSON → 逐题校验（知识点/四选项/答案下标/重复题干）→ 写入 Preferences → 注册进题库 |
| 鸿蒙服务卡片 | `entryformability/EntryFormAbility.ets` + `widget/pages/WidgetCard.ets` | 2×2 桌面卡片展示今日主攻、掌握度、待复习数；「去练习 / 自选模块」一键直达 |
| 端侧 TTS | `pages/Vocabulary.ets` | CoreSpeechKit 英文发音，断网可用；听音记词，不依赖云端 |
| 遗忘与复习 | `BKTService.withDecay()` + `isReviewDue()` | 每个知识点自己的半衰期（默认 7 天，3~21 天）；复习结果会调整它 |
| 复习中心 | `pages/ReviewCenter.ets` | 到期队列、半衰期/间隔/逾期天数，一键"只排到期复习" |
| 题目生成与校验 | `algorithms/QuestionGenerator.ets` | 本地模板生成 + 结构/语法/去重三层校验；45 生成 / 30 通过 / 15 拒绝 |
| 错因诊断 | `algorithms/ErrorDiagnosis.ets` | 答错时归类为时态/主谓一致/词形/词义，并给改进建议；报告页有错因分布 |
| 词汇分层 | `BKTService.ets` + `Vocabulary.ets` + `VocabularyData.ets` | 6 本词书、130 个词各自维护词级 BKT，再按"已见词 + 未词先验"聚合到词汇知识点；页面同时显示总词汇与本词书掌握度 |
| 每周计划 | `WeeklyPlanner.ets` + `pages/WeeklyPlan.ets` | 按弱项/前置/就绪度排 7 天 14 个槽位；今天置顶，可一键开始 |
| 复习中心 v2 | `ReviewPriority.ets` + `pages/ReviewCenter.ets` | 逾期分档（紧急/尽快/今天）、按逾期或掌握度排序、顶部最该先复习 |
| 长难句解析 | `LongSentenceParser.ets` + `pages/LongSentence.ets` | 离线拆主干/从句/介词短语 + 翻译顺序；LLM 可插拔，失败回退离线 |
| 错题本 | `pages/WrongBook.ets` | 答错自动收录、答对自动移出，一键重做（复用练习页） |
| 统一数据 | `services/LearningDataService.ets` | 单词/语法/智能练习写入同一条事件流 |
| 算法自检 | `algorithms/AlgorithmSelfTest.ets` | 97 项断言，覆盖数学、证据融合、诊断、测评、调度、记忆模型、图谱布局、词汇聚合 |
| Agent 编排自检 | `tools/sim/run-agent.mjs` | 32 项断言，覆盖本地/云端规划、约束继承、白名单工具、真实工具调用、HTTP 协议替身、动作一致性 |

## 界面

| 冷启动：先诊断再排题 | 诊断结果：6 题画出起点 |
| --- | --- |
| ![诊断入口](docs/screenshots/home_placement_gate.jpeg) | ![诊断结果](docs/screenshots/placement_result.jpeg) |

| 智能练习（处方与理由） | 练习收尾（掌握度变化） |
| --- | --- |
| ![练习](docs/screenshots/practice_plan.jpeg) | ![收尾](docs/screenshots/practice_finish.jpeg) |

| EGS 处方（预计增益） | 排题依据（策略/收益/约束） |
| --- | --- |
| ![EGS 处方](docs/screenshots/egs_plan2.jpeg) | ![EGS 依据](docs/screenshots/egs_rationale.jpeg) |

| 报告：算法效果卡 | 报告：学习画像 |
| --- | --- |
| ![算法效果](docs/screenshots/report_egs.jpeg) | ![报告](docs/screenshots/report.jpeg) |

| 复习中心（到期 / 半衰期） | 题目生成与三层校验 |
| --- | --- |
| ![复习中心](docs/screenshots/review_center_v2.jpeg) | ![生成校验](docs/screenshots/generation_card.jpeg) |

| 答错时的错因诊断 | 报告里的错因分布 |
| --- | --- |
| ![错因](docs/screenshots/error_cause.jpeg) | ![错因分布](docs/screenshots/error_report.jpeg) |

![词汇分层：本词掌握度与主题聚合](docs/screenshots/vocab_word_bkt_after.jpeg)

![本周计划：按弱项与前置自动排 7 天](docs/screenshots/weekly_plan.jpeg)

![长难句解析：主干、从句与离线 AI 讲解](docs/screenshots/long_sentence_ai.jpeg)

| 语法专项（复用练习闭环） | 断点续做（恢复上次进度） |
| --- | --- |
| ![语法专项](docs/screenshots/grammar_mode.jpeg) | ![续做](docs/screenshots/practice_resume.jpeg) |

| 知识图谱（依赖 + 掌握度） | 学习报告（算法诊断） |
| --- | --- |
| ![图谱](docs/screenshots/graph_cet46.jpeg) | ![报告](docs/screenshots/report.jpeg) |

| 错题本（自动收录 / 移出） | 错题重做（复用练习页） |
| --- | --- |
| ![错题本](docs/screenshots/wrong_book.jpeg) | ![错题重做](docs/screenshots/wrong_redo.jpeg) |

| 个人主页（导航最右「我的」/ 右上角头像） | 数据总览与成就 |
| --- | --- |
| ![个人主页](docs/screenshots/profile.jpeg) | ![个人主页下半](docs/screenshots/profile_bottom.jpeg) |

| 今日任务（单词/语法入口） | 练习支持跳过本题 |
| --- | --- |
| ![今日任务](docs/screenshots/home_tasks.jpeg) | ![跳过](docs/screenshots/practice_skip.jpeg) |

> 2026-12-16 已重拍/补充 Agent 对话、AI 模型设置、真实模型连接、离线降级、练习反馈、系统通知截图；
> 「自由练习 / 我的题库 / 服务卡片」三处界面本轮未重新逐页走查，答辩前应按 [`测试与验证.md`](docs/测试与验证.md) 的设备清单补测或现场演示。

| Agent 云端规划与护栏 | 3 题语法约束 → 练习 |
| --- | --- |
| ![Agent 规划](docs/screenshots/agent_cloud_plan.jpeg) | ![Agent 多轮约束](docs/screenshots/agent_multiturn_grammar.jpeg) |

| 真实模型连接 | 离线降级 |
| --- | --- |
| ![模型连接](docs/screenshots/ai_settings_test_ok.jpeg) | ![离线降级](docs/screenshots/agent_offline_fallback.jpeg) |

## 目录结构

```
entry/src/main/ets/
├── algorithms/
│   ├── BKTService.ets                 # BKT 四参数模型 + EF-BKT + 持久化
│   ├── EvidenceModel.ets              # 作答证据 → 对数几率修正
│   ├── PlacementSelector.ets          # 冷启动诊断测评选题（信息量优先）
│   ├── GraphLayout.ets                # 12 节点按前置深度自动分层
│   ├── QuestionGenerator.ets          # 模板生成 + 结构/语法/去重校验
│   ├── AdaptiveExerciseScheduler.ets  # 诊断 + 处方 + 选题 + 解释（核心）
│   └── AlgorithmSelfTest.ets          # 97 项算法断言
├── models/
│   ├── KnowledgeCatalog.ets           # 12 个知识点、前置关系、目标掌握度、BKT 参数
│   ├── ExerciseBank.ets               # 482 道：118 语法（88 内置 + 30 生成）+ 364 词汇
│   ├── ModuleCatalog.ets              # 11 个练习模块：4 语法 + 6 词书 + 我的题库
│   ├── LearningModels.ets             # 统一数据模型（含会话快照）
│   └── VocabularyData.ets             # 6 本词书、130 词、词书聚合
├── services/
│   ├── AgentPlanner.ets               # 意图/工具计划、约束继承、白名单与护栏（纯函数）
│   ├── AgentTools.ets                 # 画像/错题/到期/今日计划/题库/排题 6 个本地工具
│   ├── AgentService.ets               # Agent 回合编排、云端规划/回答、降级与动作
│   ├── LlmConfigService.ets           # 运行时模型配置 + AssetStoreKit 密钥
│   ├── LlmGuard.ets                   # 限流、错误分类、日志脱敏
│   ├── TutorService.ets               # 题库检索 RAG 与旧版答疑回退
│   ├── LlmClient.ets                  # 长难句 LLM 适配器
│   ├── LearningDataService.ets        # 学习事件流与统计
│   ├── PlacementService.ets           # 诊断测评状态
│   ├── PracticeService.ets            # 处方/Agent 处方/自由练习、曝光、历史、断点续做
│   ├── ContentPackService.ets         # 自定义题库 JSON 校验、导入、持久化
│   └── WidgetSync.ets                 # 服务卡片快照与推送
├── entryformability/
│   └── EntryFormAbility.ets           # 卡片添加 / 定时刷新 / 移除
├── widget/pages/
│   └── WidgetCard.ets                 # 2×2 今日处方卡片
└── pages/
    ├── Index.ets                      # 首页：今日处方 + 任务 + 自由练习入口
    ├── Tutor.ets                      # AI 学习 Agent：执行轨迹 + 来源 + 动作
    ├── AiSettings.ets                 # 统一模型配置 / 测试连接 / 清除 Key
    ├── ModulePractice.ets             # 自由练习：模块多选 + 题量/难度 + 导入题库
    ├── Placement.ets                  # 冷启动诊断：6 题定位起点
    ├── Practice.ets                   # 智能/语法/错题/自由：处方理由 → 答题 → 掌握度变化
    ├── WrongBook.ets                  # 错题本：自动收录 / 移出 / 一键重做
    ├── Vocabulary.ets                 # 6 本词书翻卡 + 端侧 TTS + 词级 BKT
    ├── Grammar.ets                    # 语法专项入口（复用 Practice）
    ├── KnowledgeGraph.ets             # 知识点依赖 + 掌握度
    ├── LearningReport.ets             # 学习画像与算法诊断
    └── Profile.ets                    # 个人主页：学习历程、成就、数据管理
```

## Agent 一条链

```
用户目标 / 追问
   │
   ▼
云端 LLM（JSON 工具计划） ──失败/无 Key──► 本地规则规划
   │
   ▼
白名单校验 + 用户约束校正（题量/范围）+ 必要工具补齐
   │
   ├─ learning_profile（BKT 画像）
   ├─ wrong_questions（错题本）
   ├─ pending_reviews（到期复习）
   ├─ today_plan（今日焦点）
   ├─ search_questions（题库检索）
   └─ propose_practice（EGS 排题预览）
   │
   ▼
云端回答 → 一致性护栏（题量/重点/动作） → 必要时本地结果整理
   │
   ▼
界面展示来源 + 执行轨迹 + 依据 + 「开始练习 / 错题重做 / 复习」动作
```

模型不能直接写 BKT、改错题或替用户跳页；“开始练习”必须由用户点击确认。无 API Key、网络错误、非法 JSON、模型回答不满足本轮约束时，结果都可降级为本地工具。

## 算法一图流

```
每次作答 ──► 证据融合 EF-BKT：对错 + 时长 + 难度 ──► P(L)
                    │
                    ▼
        ┌───────────────────────┐
        │ 弱项诊断               │
        │ priority = gap         │
        │   × 置信系数           │
        │   × 就绪系数           │
        └───────────┬───────────┘
                    ▼
        ┌───────────────────────┐
        │ 处方生成               │
        │ · 前置未达标 → 先补前置 │
        │ · 难度 = f(掌握度)      │
        │ · 曝光去重 + 间隔复习   │
        └───────────┬───────────┘
                    ▼
        6 道题 + 可读的排题理由
                    │
                    ▼
        作答 → 掌握度前后对比 → 下一轮重新诊断
```

关键公式：

```
gap        = max(0, target - mastery)
confidence = 1 - 1 / (attempts + 1)
readiness  = min(1, 前置掌握度 / 0.5)
priority   = gap × (0.55 + 0.45 × confidence) × (0.35 + 0.65 × readiness)
（前置未达标时 priority × 0.5，把机会让给前置知识点）
```

遗忘与复习：

```
长时间不练：P(L) ← P0 + (P(L) - P0) · 0.5^(Δt / 7)      // 向初始值回落，7 天半衰期
复习间隔：掌握度 <0.5 → 1 天，<0.7 → 3 天，<0.85 → 7 天，否则 14 天
到期知识点占用每日处方 1~2 题（排除本轮主攻目标）
```

证据融合（EF-BKT）：

```
logit P(L|作答) = logit P(L|对错) + β · z(t) + η · (d - 2)
z(t) = clamp(log2(实际时长 / 预期时长), -1, 1)
β = 0.7（用时每翻一倍，掌握几率 ×0.50），η = 0.15（难度每级）
```

## 构建与运行

环境：DevEco Studio（本机为 HarmonyOS 7.0.0 / API 26，SDK 位于 `D:\Dev code\DevEco Studio\sdk`）。
**一条命令完成「算法 / 提交链 / 数据管线 / 检索 / Agent 自检 + 构建」**（自检不过就不构建）：

```powershell
powershell -ExecutionPolicy Bypass -File tools\build-check.ps1
```

手动构建 HAP：

```powershell
$env:DEVECO_SDK_HOME='D:\Dev code\DevEco Studio\sdk'
$env:JAVA_HOME='D:\Dev code\DevEco Studio\jbr'
$env:Path="$env:JAVA_HOME\bin;$env:Path"
& 'D:\Dev code\DevEco Studio\tools\node\node.exe' `
  'D:\Dev code\DevEco Studio\tools\hvigor\bin\hvigorw.js' `
  --mode module -p product=default -p buildMode=debug assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`

**签名配置**：仓库里的 `build-profile.json5` 不含签名口令；本机签名配置放在被忽略的 `build-profile.local.json5` 中，`build-check.ps1` 构建前临时覆盖、结束后恢复。换机时在 DevEco 重新生成签名即可；不要把 `sign/`、`.p12`、`.p7b`、`.cer` 或 `material` 目录提交到仓库。

**交付与 Git**：`tools/package-delivery.ps1` 生成的 ZIP 是经过凭据扫描的干净代码包，按安全设计**不含 `.git` 和 HAP**；提交课程时请提交整个工程目录（含 `.git`）或推送仓库，不要把该 ZIP 当作 Git 历史。签名 HAP 单独放在 release 目录（见 [发布准备](docs/发布准备.md)）。

安装到模拟器：

```powershell
$hdc='D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
& $hdc -t 127.0.0.1:5555 install -r entry/build/default/outputs/default/entry-default-signed.hap
& $hdc -t 127.0.0.1:5555 shell aa start -a EntryAbility -b com.zhiyue.app
```

## 启用真实 LLM（可选但建议）

模型地址与模型名在 App 内配置，**不要写入源码**：

1. 启动应用 → 底部「导师」→ 右上角「配置」，或「我的 → 设置 → AI 模型与连接」；
2. 云端：填 Base URL（如 `https://api.deepseek.com/v1`）、模型名（如 `deepseek-chat`）、自己的 API Key；需要接口兼容 OpenAI `/chat/completions`；
3. 本机模型：电脑运行 Ollama 后执行 `hdc rport tcp:11434 tcp:11434`，使用“本机 Ollama 示例”（Base URL `http://127.0.0.1:11434/v1`，模型名以 `ollama list` 为准）；
4. 点“测试连接”，再点“保存”。Key 写入 AssetStoreKit；清除 Key 即回本地工具模式。

> 本地 1.5B 模型只用于验证链路，规划/回答质量可能弱于 DeepSeek。无论用哪种模型，无 Key、断网、非法 JSON、回答与工具约束不一致时都会走本地降级/护栏。**不要把 API Key 写进源码、截图或提交记录。**

## 不开设备也能验证算法

```powershell
node tools/sim/run-sim.mjs
```

该脚本直接用 Node 加载工程里的**真实算法源码**（只把 `@kit.*` 系统模块替换为空实现），
输出 97 项自检结果 + 一轮完整的"诊断→排题→作答→掌握度变化"仿真 + 6 道冷启动诊断测评演示，
便于写文档与答辩复现。

Agent 编排自检（不依赖网络；云端 HTTP 响应由测试替身注入）：

```powershell
node tools/sim/run-agent.mjs
```

它覆盖真实本地工具调用、多轮约束继承、云端 JSON 计划白名单、强制工具补齐、回答一致性护栏与清除 Key 降级。

模块题库自检（11 个模块的题量、分类与总计）：

```powershell
node tools/sim/run-modules.mjs
```

自定义题库校验自检（示例包通过、重复题干拒绝、错误知识点拒绝）：

```powershell
node tools/sim/run-import-check.mjs
```

证据融合实验（正信号 / 无信号 / 反向信号）：

```powershell
node tools/sim/run-efbkt.mjs
```

结果与效度威胁见 [EF-BKT 实验报告](docs/EF-BKT实验报告.md)。

期望收益排题实验（EGS vs 配额启发式）：

```powershell
node tools/sim/run-egs.mjs
```

结果与效度威胁见 [EGS 实验报告](docs/EGS实验报告.md)。

个性化遗忘实验（PF vs 固定 7 天）：

```powershell
node tools/sim/run-pf.mjs
```

结果与效度威胁见 [PF 实验报告](docs/PF实验报告.md)。

调度策略对照实验（随机 / 只练最低掌握度 / 本方案）：

```powershell
node tools/sim/run-experiment.mjs
```

结果与效度威胁见 [实验报告](docs/实验报告.md)。

答题提交链自检（P0-01：100 题、重放 3 次、两处故障注入、重启恢复、并发）：

```powershell
node tools/sim/run-answer-chain.mjs
```

数据迁移 / 内容包 / 目标筛选 / 检索依据自检（P1-04、P1-05、P1-02、P1-08）：

```powershell
node tools/sim/run-data-pipeline.mjs
```

一次跑完全部自检 + 构建：

```powershell
powershell -ExecutionPolicy Bypass -File tools\build-check.ps1
```

## 文档

**本版本交付文档（优先阅读）**

- [需求文档](docs/需求文档.md)（1-2 页：用户画像、场景、MVP/加分项、验收标准）
- [选题论证](docs/选题论证.md)（为什么是鸿蒙：分布式取舍、系统级 AI 契合度、生态形态、反方视角）
- [技术实现说明](docs/技术实现说明.md)（1 页版：架构图、Agent 链路图、V1 状态管理）
- [测试与验证](docs/测试与验证.md)（设备测试用例、截图、异常边界、复跑命令）
- [发布准备](docs/发布准备.md)（签名配置、上架文案、图标/截图、权限/隐私、发布清单）
- [答辩演示脚本](docs/演示脚本.md)（5 分钟 Agent 主线）
- [答辩速查卡](docs/答辩速查卡.md)（关键数字与必答题）
- [答辩 PPT](docs/知跃AI答辩.pptx) / [PDF](docs/知跃AI答辩.pdf)

**历史/支撑文档**

- [第二版整改执行记录 2026-12-12](docs/整改执行记录_2026-12-12_v2.md)（阶段检查点/幂等、清理覆盖、启动屏障、快照恢复、RDB 方案、检索评测）
- [整改执行记录 2026-12-11](docs/整改执行记录_2026-12-11.md)（第一版任务书：P0 提交链、凭据安全、证据分层）
- [真人实验执行包](docs/真人实验执行包.md)（招募、知情同意、测试脚本、数据导出与分析）
- [数据存储与 RDB 演进方案](docs/数据存储与RDB演进方案.md)（数据字典、容量基线、表结构与迁移回滚）
- [算法验证证据分层](docs/算法验证证据分层.md)（L0–L3 证据等级与表述红线）
- [安全与签名配置说明](docs/安全与签名配置说明.md)（凭据扫描、交付包、换机复现）
- [v1.1.0 升级说明](docs/升级说明_2026-12-09.md)（历史版本：482 题库 / 11 模块 / 服务卡片 / 导入题库）
- [项目诊断与升级方案](docs/项目诊断与升级方案.md)（现状、18 个断点、三层证据链、修订路线图）
- [技术方案](docs/技术方案.md)
- [EF-BKT 实验报告](docs/EF-BKT实验报告.md)（证据融合，三场景 + 置信区间）
- [EGS 实验报告](docs/EGS实验报告.md)（期望收益排题 vs 配额启发式）
- [PF 实验报告](docs/PF实验报告.md)（个性化遗忘 vs 固定 7 天）
- [实验报告](docs/实验报告.md)（调度策略对照实验）
- [六周路线图](docs/六周路线图.md)
- [演示脚本](docs/演示脚本.md)

## 自由练习与我的题库

1. **自由练习**：首页「自选模块练习」或学习中心「自由练习」→ 勾选模块（可多选）→ 选题量 6/10/15、难度自适应/基础/进阶/挑战 → 开始。
2. **我的题库**：自由练习页「导入题库」→「填入示例」或粘贴 JSON → 校验并导入；导入题先进入**待审核**状态，点「审核通过并启用」后才会出现在「我的题库」模块与智能处方候选池（避免未核对答案的题误导学生）。
3. **服务卡片**：长按桌面 → 服务卡片 → 知跃 AI「今日处方」；卡片显示今日主攻、掌握度、待复习数，点「去练习」或「自选模块」直接进对应页面。
4. **词书**：词汇页顶部切换 6 本词书（学术 / 校园 / 商务 / 环境 / 短语 / 四级），本词书掌握度单独聚合。

## 已知边界

- EF-BKT 的 β=0.7 目前由仿真标定，时长—掌握度的真实关系仍需真人小样本验证；
  若真实数据不支持，β 可降到 0.3 或关闭，模型会退回标准 BKT。
- 词汇已扩到 **6 本词书 / 130 词 / 364 道词汇题**，但仍未按 CET-4 词频扩到千级；词书掌握度是聚合值，不是官方词汇量。
- 题库为内置题 + 本地模板生成 + 自定义导入（482 道）；题目生成器仍是模板/可插拔实现，**Agent 的真实 LLM 用于意图规划、工具选择和回答，不直接生成入库题目**。
- 自定义题库必须挂在已有 12 个知识点上；导入题不新增知识点，也不改变图谱结构。
- 服务卡片需要用户手动添加到桌面；卡片数据每小时或 App 回前台/练习结束时刷新。本轮以通知作为系统能力的主验收项，卡片建议答辩前在目标设备再走一遍。
- 自由练习不替用户做前置替换；若所选模块题量不足，会按实际题量生成并在理由中说明。
- “设置 → 重新做诊断”可重走 6 题定位；它不会清空已练掌握度，清空数据请用“清除学习数据”。
- 语法专项复用练习页；未做诊断且前置未就绪时，题单会退化成“补动词基础”的 4 题左右，这是前置策略的正确行为。
- 真实 LLM 不内置 Key：需在 AI 设置中填自己的 Key 或使用本机 Ollama。无 Key/断网走本地工具；本地 1.5B 模型回答质量有限，未通过一致性校验时由本地结果整理，答辩前建议在目标环境用 DeepSeek 等更强模型复验。
- 学习状态、BKT、错题、计划保存在本机；启用云端模型后，当前提问和必要的工具结果会发送给模型提供方，**不是“所有数据都不出设备”**。
- 本版本没有跨设备流转/分布式数据对象；这是主动范围取舍，完整论证见选题论证。
- EGS 的收益受题库规模限制：语法点各 14 题（含生成）时冷启动平均掌握度 +0.5pt，
  目标达成率下降；难度修正是经验值，需要用实测 p 值替换（见 EGS 实验报告）。
- PF 的收益依赖"个体遗忘速度确实不同"：仿真里用 +6.6% 复习量换 +3.2pt，
  半衰期估计本身并不比固定 7 天更准；真实数据不支持时应关闭 PF。
- 掌握度上下限取 1%~99%，避免出现"100% 已掌握"的误导性表述。

## 开发与 AI 使用说明

- 本版本 **v1.2.0** 新增的 Agent 编排、运行时 LLM 配置、安全存储、AI 设置页、Agent 对话界面、相关测试脚本，以及 `docs/需求文档.md`、`docs/选题论证.md`、`docs/技术实现说明.md`、`docs/测试与验证.md`、`docs/发布准备.md`、演示材料和 PPT 修订，由 AI 编程助手辅助完成；
- 原有 BKT/EF-BKT/EGS/PF、题库、图谱、提交链、数据迁移与多数历史实验结果来自工程既有实现；
- 提交前请提交者在 commit message / README 中保留 AI 使用范围，并逐项复核关键代码，确保答辩时能解释 Agent 规划、工具白名单、LLM 配置、安全存储和本地降级；
- 当前工程 Git 历史从基线整理开始记录；更早的开发过程如果另有仓库，应合并保留原始记录，不要用补造的提交时间替代。
