# 知跃 AI（ZhiYue AI）

> HarmonyOS NEXT 应用｜ArkTS / ArkUI｜Stage 模型｜版本 **v1.2.0**（versionCode 1000002）｜bundleName `com.zhiyue.app`

面向大学四六级备考的 **Agentic 自适应学习应用**：AI 学伴先理解你的目标，再调用 BKT 学习画像、错题本、到期复习、今日计划和题库工具，回答"今天做哪几题、为什么排它、做完有没有效果"；模型不可用或断网时自动回退到本地工具。

题库 **482 道**（118 语法 + 364 词汇）、**11 个练习模块**（4 个语法模块 + 6 本词书 + 我的题库）、**6 本词书 / 130 个词**、**12 个知识点**；支持自由选题、粘贴 JSON 导入自有题库，并用鸿蒙**服务卡片 / 系统通知 / 端侧 TTS / 安全存储**把学习入口和凭据交还给系统能力。

![Agent 规划与执行轨迹](docs/screenshots/agent_cloud_plan.jpeg)

![首页](docs/screenshots/home.jpeg)

## 目录

- [1. 项目简介](#1-项目简介)
  - [1.1 项目定位](#11-项目定位)
  - [1.2 和普通学习 App 的区别](#12-和普通学习-app-的区别)
  - [1.3 核心功能](#13-核心功能)
  - [1.4 技术栈与关键数字](#14-技术栈与关键数字)
  - [1.5 界面预览](#15-界面预览)
  - [1.6 评分点对照](#16-评分点对照)
- [2. 快速开始](#2-快速开始)
  - [2.1 环境依赖](#21-环境依赖)
  - [2.2 获取与打开工程](#22-获取与打开工程)
  - [2.3 构建 HAP](#23-构建-hap)
  - [2.4 安装与运行](#24-安装与运行)
  - [2.5 不依赖设备的离线自检](#25-不依赖设备的离线自检)
- [3. 使用指南](#3-使用指南)
  - [3.1 首次启动](#31-首次启动)
  - [3.2 五个主入口](#32-五个主入口)
  - [3.3 AI 学习 Agent](#33-ai-学习-agent)
  - [3.4 练习闭环](#34-练习闭环)
  - [3.5 词汇与语法](#35-词汇与语法)
  - [3.6 复习中心与每周计划](#36-复习中心与每周计划)
  - [3.7 报告、图谱、长难句与错题本](#37-报告图谱长难句与错题本)
  - [3.8 自由练习与我的题库](#38-自由练习与我的题库)
  - [3.9 服务卡片与系统通知](#39-服务卡片与系统通知)
  - [3.10 算法实验室与题库工坊](#310-算法实验室与题库工坊)
  - [3.11 设置与数据管理](#311-设置与数据管理)
  - [3.12 核心模块 API](#312-核心模块-api)
  - [3.13 目录结构](#313-目录结构)
  - [3.14 算法与数据流](#314-算法与数据流)
  - [3.15 已知边界](#315-已知边界)
- [4. 配置说明](#4-配置说明)
  - [4.1 构建与签名](#41-构建与签名)
  - [4.2 模型服务配置](#42-模型服务配置)
  - [4.3 权限与系统能力](#43-权限与系统能力)
  - [4.4 数据存储与版本](#44-数据存储与版本)
  - [4.5 环境变量与路径](#45-环境变量与路径)
  - [4.6 脚本工具箱](#46-脚本工具箱)
  - [4.7 自定义题库格式](#47-自定义题库格式)
- [5. 常见问题](#5-常见问题)
- [6. 贡献指南](#6-贡献指南)
  - [6.1 分支与提交](#61-分支与提交)
  - [6.2 代码规范](#62-代码规范)
  - [6.3 提交前检查清单](#63-提交前检查清单)
  - [6.4 文档索引](#64-文档索引)
  - [6.5 AI 使用说明](#65-ai-使用说明)

---

## 1. 项目简介

### 1.1 项目定位

知跃 AI 是一个运行在 HarmonyOS NEXT 上的英语学习应用，把"学习画像 → 诊断 → 排题 → 作答 → 效果验证"做成一条可解释的闭环：

- **算法侧**：BKT 知识追踪 + 证据融合（EF-BKT）+ 期望增益排题（EGS）+ 个性化遗忘（PF），每一次作答都会改变掌握度、复习间隔和下一轮处方。
- **Agent 侧**：AI 学伴把用户目标翻译成工具计划（画像 / 错题 / 到期复习 / 今日计划 / 题库检索 / 排题预览），再根据结果给出可执行动作。
- **系统侧**：桌面服务卡片、到期复习通知、端侧 TTS、AssetStoreKit 安全存储，让学习入口和 API Key 都落在鸿蒙原生能力里。

### 1.2 和普通学习 App 的区别

普通 App 只会告诉你"你该复习现在完成时"；知跃 AI 会进一步算出**今天这一轮做哪 6 道题、每道题的难度、为什么排它**，并在练习结束后用前后掌握度变化证明这次练习有没有用。

模型不能直接写 BKT、改错题或替用户跳页；"开始练习"必须由用户点击确认。

### 1.3 核心功能

| 能力 | 实现位置 | 说明 |
| --- | --- | --- |
| **学习 Agent** | `services/AgentService.ets` + `AgentPlanner.ets` + `AgentTools.ets` + `pages/Tutor.ets` | 意图 → 规划 → 白名单工具 → 结果 → 可执行动作；支持多轮上下文；展示执行轨迹、来源和一致性护栏 |
| **真实 LLM 配置** | `services/LlmConfigService.ets` + `config/ModelConfig.ets` + `pages/AiSettings.ets` | OpenAI 兼容接口；App 内配置 Base URL / 模型 / Key；支持 DeepSeek 或本机 Ollama；Key 存 AssetStoreKit；无 Key / 断网自动回退 |
| 知识追踪 | `algorithms/BKTService.ets` | 标准 BKT 四参数模型，按知识点独立标定参数 |
| 证据融合 | `algorithms/EvidenceModel.ets` | 对错 + 作答时长 + 难度，β=0.7 的对数几率修正；无信号时退化为标准 BKT |
| 冷启动诊断 | `algorithms/PlacementSelector.ets` + `pages/Placement.ets` | 6 道自适应题，优先测 p≈0.5 的知识点，结果直接写入 BKT |
| 弱项诊断 | `algorithms/AdaptiveExerciseScheduler.ets` | 缺口 × 置信系数 × 就绪系数，前置未达标自动降权 |
| 题目调度 | `algorithms/AdaptiveExerciseScheduler.ets` | 页面处方默认 EGS（期望掌握度增益逐题选），单点 ≤4、复习 ≤2、前置链递归、曝光去重；`planSession` 自身缺省为 `quota` 配额基线 |
| 可解释推荐 | `planSession()` | 输出 headline + 逐条 rationale，界面可直接展示 |
| 练习闭环 | `pages/Practice.ets` + `services/PracticeService.ets` | 练习前后掌握度快照、错题回顾、记录落盘 |
| 断点续做 | `PracticeService` 会话快照 | 每答一题落盘，中途退出重进可续做 |
| 语法专项 | `buildGrammarPlan()` | 复用练习闭环，只从语法知识点排题 |
| 自由练习 | `pages/ModulePractice.ets` + `buildFreePracticePlan()` | 11 个模块自由多选，题量 6/10/15、难度自适应/1/2/3 可选；不替用户做前置替换，但仍写回 BKT / 曝光 / 错题本 |
| 模块目录 | `models/ModuleCatalog.ets` | 4 个语法模块 + 6 本词书 + 我的题库；模块只描述"练什么"，题目由 ExerciseBank 统一提供 |
| 我的题库 | `services/ContentPackService.ets` | 粘贴 JSON → 逐题校验（知识点 / 四选项 / 答案下标 / 重复题干）→ 写入 Preferences → 审核后注册进题库 |
| 鸿蒙服务卡片 | `entryformability/EntryFormAbility.ets` + `widget/pages/WidgetCard.ets` + `WidgetPlanCard.ets` | 2×2「今日处方」卡展示今日主攻、掌握度、待复习数；2×4「学习计划」卡展示逐条计划；一键直达练习 / 自选模块 / 复习 |
| 端侧 TTS | `pages/Vocabulary.ets` | CoreSpeechKit（`@hms.ai.textToSpeech`）英文发音，断网可用；引擎不可用时静默降级 |
| 遗忘与复习 | `BKTService.withDecay()` + `isReviewDue()` | 每个知识点自己的半衰期（默认 7 天，3~21 天）；复习结果会调整它 |
| 复习中心 | `pages/ReviewCenter.ets` + `algorithms/ReviewPriority.ets` | 到期队列、逾期分档（紧急 / 尽快 / 今天）、半衰期 / 间隔 / 逾期天数，一键"只排到期复习" |
| 题目生成与校验 | `algorithms/QuestionGenerator.ets` | 本地模板生成 + 结构 / 语法 / 去重三层校验；45 生成 / 30 通过 / 15 拒绝 |
| 错因诊断 | `algorithms/ErrorDiagnosis.ets` | 答错时归类为时态 / 主谓一致 / 词形 / 词义，并给改进建议；报告页有错因分布 |
| 词汇分层 | `BKTService.ets` + `pages/Vocabulary.ets` + `models/VocabularyData.ets` | 6 本词书、130 个词各自维护词级 BKT，再按"已见词 + 未见词先验"聚合到词汇知识点 |
| 每周计划 | `algorithms/WeeklyPlanner.ets` + `pages/WeeklyPlan.ets` | 按弱项 / 前置 / 就绪度排 7 天 14 个槽位；今天置顶，可一键开始 |
| 长难句解析 | `algorithms/LongSentenceParser.ets` + `services/LlmClient.ets` + `pages/LongSentence.ets` | 离线拆主干 / 从句 / 介词短语 + 翻译顺序；LLM 可插拔，失败回退离线 |
| 错题本 | `pages/WrongBook.ets` + `PracticeService` | 答错自动收录、答对自动移出，一键重做（复用练习页） |
| 统一数据 | `services/LearningDataService.ets` + `AnswerSubmissionService.ets` | 单词 / 语法 / 智能练习写入同一条事件流，带幂等、待提交队列与隔离区 |
| 算法自检 | `algorithms/AlgorithmSelfTest.ets` | 97 项断言，覆盖数学、证据融合、诊断、测评、调度、记忆模型、图谱布局、词汇聚合 |
| Agent 编排自检 | `tools/sim/run-agent.mjs` | 32 项断言，覆盖本地 / 云端规划、约束继承、白名单工具、真实工具调用、HTTP 协议替身、动作一致性 |
| 页面与维护入口 | `pages/AlgorithmLab.ets` + `pages/QuestionStudio.ets` + `pages/Settings.ets` | 算法实验室（离线实验与解释）、题库工坊（覆盖度 / 生成报告）、设置（备份 / 恢复 / 导出 / 清除 / 通知） |

### 1.4 技术栈与关键数字

| 项目 | 取值 |
| --- | --- |
| 开发框架 | HarmonyOS NEXT，ArkTS / ArkUI，Stage 模型 |
| 应用模型 | `UIAbility`（`EntryAbility`）+ `FormExtensionAbility`（`EntryFormAbility`）+ `BackupExtensionAbility`（`EntryBackupAbility`） |
| 目标 / 兼容 SDK | `26.0.0` / `6.0.0(20)`（`build-profile.json5`） |
| 工程模型版本 | `modelVersion 26.0.0`（`oh-package.json5`） |
| 设备类型 | phone、tablet（宽度断点 600 / 840vp，支持双栏布局） |
| 依赖 | `oh-package.json5` 无运行时三方依赖；测试依赖 `@ohos/hypium 1.0.25`、`@ohos/hamock 1.0.0`；TTS 使用 HMS 模块动态导入 |
| 知识点 | 12 个（11 个语法 + 1 个词汇聚合点） |
| 题目 | 482 道 = 118 语法（88 内置 + 30 生成）+ 364 词汇 |
| 模块 / 词书 / 词 | 11 个练习模块 / 6 本词书 / 130 个词 |
| 自检断言 | 97（算法）+ 32（Agent）+ 53（提交链）+ 73（数据管线） |

### 1.5 界面预览

| 冷启动：先诊断再排题 | 诊断结果：6 题画出起点 |
| --- | --- |
| ![诊断入口](docs/screenshots/home_placement_gate.jpeg) | ![诊断结果](docs/screenshots/placement_result.jpeg) |

| 智能练习（处方与理由） | 练习收尾（掌握度变化） |
| --- | --- |
| ![练习](docs/screenshots/practice_plan.jpeg) | ![收尾](docs/screenshots/practice_finish.jpeg) |

| EGS 处方（预计增益） | 排题依据（策略 / 收益 / 约束） |
| --- | --- |
| ![EGS 处方](docs/screenshots/egs_plan2.jpeg) | ![EGS 依据](docs/screenshots/egs_rationale.jpeg) |

| 算法实验室：效果速览（EF-BKT / EGS） | 复习中心（到期 / 半衰期） |
| --- | --- |
| ![算法效果](docs/screenshots/report_egs.jpeg) | ![复习中心](docs/screenshots/review_center_v2.jpeg) |

| 题目生成与三层校验 | 答错时的错因诊断 |
| --- | --- |
| ![生成校验](docs/screenshots/generation_card.jpeg) | ![错因](docs/screenshots/error_cause.jpeg) |

| Agent 规划与执行轨迹（云端规划 · 本地工具回答） | 3 题语法约束 → 练习 |
| --- | --- |
| ![Agent 规划](docs/screenshots/agent_cloud_plan.jpeg) | ![Agent 多轮约束](docs/screenshots/agent_multiturn_grammar.jpeg) |

| 真实模型连接（本机 Ollama） | 离线降级 |
| --- | --- |
| ![模型配置](docs/screenshots/ai_settings_test_ok.jpeg) | ![离线降级](docs/screenshots/agent_offline_fallback.jpeg) |

| 词汇学习：逐词认识并写回词级 BKT | 本周计划：按弱项与前置自动排 7 天 |
| --- | --- |
| ![词汇](docs/screenshots/vocab_word_bkt_after.jpeg) | ![周计划](docs/screenshots/weekly_plan.jpeg) |

| 长难句解析 | 知识图谱（依赖 + 掌握度） |
| --- | --- |
| ![长难句](docs/screenshots/long_sentence_ai.jpeg) | ![图谱](docs/screenshots/graph_cet46.jpeg) |

| 错题本（自动收录 / 移出） | 个人主页（导航最右「我的」） |
| --- | --- |
| ![错题本](docs/screenshots/wrong_book.jpeg) | ![个人主页](docs/screenshots/profile.jpeg) |

| 到期复习通知 | 练习支持跳过本题 |
| --- | --- |
| ![通知](docs/screenshots/notification_test.jpeg) | ![跳过](docs/screenshots/practice_skip.jpeg) |

> 全部截图位于 [`docs/screenshots/`](docs/screenshots/)，来自模拟器 / 真机实拍；设备复测清单见 [测试与验证](docs/测试与验证.md)。

### 1.6 评分点对照

课程命题的技术部分 25 分拆成四项；下表给出每项的**代码位置、文档章节与可核对的截图证据**，答辩时按行展开即可。

| 评分点 | 分值 | 实现位置 | 文档 / 证据 |
| --- | --- | --- | --- |
| UI 与交互 | 6 | 全部页面为声明式 `@Component` + `@Builder`；状态管理统一 **V1**（`@State` / `@Prop` / `@StorageLink` / `@LocalStorageProp`，无 V2 混用）；`Index` 内嵌四页 + `router` + 卡片路由白名单跳转 | [技术实现说明 §3 状态管理](docs/技术实现说明.md)；本文 [1.5 界面预览](#15-界面预览)；`docs/screenshots/` |
| Agentic 链路 | 9 | `AgentService.runAgentTurn` → 云端 LLM 规划 → `guardAgentPlan` 白名单（6 个本地工具）→ `AgentTools` 真实取值 → 一致性护栏 → 用户点击才执行动作；无 Key / 断网 / 非法 JSON 全部本地降级 | 本文 [3.3 AI 学习 Agent](#33-ai-学习-agent)；[技术实现说明 §2 Agent 链路图](docs/技术实现说明.md)；截图 `agent_cloud_plan.jpeg`、`agent_multiturn_grammar.jpeg`、`agent_offline_fallback.jpeg` |
| 系统能力 | 6 | 通知（`isNotificationEnabled` → `requestEnableNotification` → `publish` → `cancel(1001)`）、服务卡片（2×2 / 2×4，`uncacheFormId`）、端侧 TTS（`stop` + `shutdown`）、AssetStoreKit 存 Key、`http` 在 `finally` 释放 | 本文 [4.3 权限与系统能力](#43-权限与系统能力)；[发布准备 §4 能力清单](docs/发布准备.md)；截图 `notification_test.jpeg`、`widget_cards.jpeg` |
| 代码质量 | 4 | 算法 / 服务 / 页面分层，算法为纯函数可被 Node 直接加载；错误分类、限流、日志脱敏；97 + 32 + 53 + 73 项自检全绿 | 本文 [6.2 代码规范](#62-代码规范) 与 [2.5 离线自检](#25-不依赖设备的离线自检)；[技术实现说明 附录 A](docs/技术实现说明.md) 的告警与释放说明 |

交付物与分值对应（命题原文见 [期末大作业-从需求到发布.md](docs/期末大作业-从需求到发布.md)）：

| 交付物 | 分值 | 本仓库位置 |
| --- | --- | --- |
| #1 需求文档 | 10 | [docs/需求文档.md](docs/需求文档.md) |
| #2 选题论证 | 25 | [docs/选题论证.md](docs/选题论证.md) |
| #3 可运行工程源码 | 25 | 工程根目录 + `git log`（过程提交） |
| #4 技术实现说明（1 页） | 10 | [docs/技术实现说明.md](docs/技术实现说明.md)（正文 3 节 + 附录） |
| #5 测试与验证 | 10 | [docs/测试与验证.md](docs/测试与验证.md)（TC-01~TC-08 + 异常边界） |
| #6 发布准备产物 | 10 | [docs/发布准备.md](docs/发布准备.md) + `release/zhiyueAI2_pro-defense.hap` |
| #7 现场答辩演示 | 10 | [docs/演示脚本.md](docs/演示脚本.md) + [答辩速查卡](docs/答辩速查卡.md) + PPT/PDF |

---

## 2. 快速开始

### 2.1 环境依赖

| 组件 | 要求 | 说明 |
| --- | --- | --- |
| 操作系统 | Windows 10/11 x64（推荐） | macOS / Linux 亦可用 DevEco Studio，命令需换成对应 shell 写法 |
| DevEco Studio | **26.0.0 及以上** | 本机安装于 `D:\Dev code\DevEco Studio` |
| HarmonyOS SDK | **API 26（26.0.0）** | `targetSdkVersion` 为 `26.0.0`；`compatibleSdkVersion` 为 `6.0.0(20)`，最低可装在 API 20 设备 |
| JDK | DevEco 自带 JBR | 路径 `<DevEco>\jbr`，无需单独安装；未设置 `JAVA_HOME` 时构建会报 `spawn java ENOENT` |
| Node.js | **≥ 22** | `tools/sim/*.mjs` 依赖 Node 原生 TypeScript 类型擦除；本机系统 Node v24.18.0、DevEco 自带 v24.14.1 均可 |
| PowerShell | 5.1 及以上 | 构建 / 扫描 / 打包脚本均为 `.ps1` |
| 设备 | HarmonyOS 模拟器或真机（API 20 及以上） | 通过 `hdc` 连接，模拟器默认地址 `127.0.0.1:5555` |
| 磁盘 | ≥ 8 GB 空闲 | SDK、`oh_modules` 与构建缓存 |

依赖只用于单元测试（`@ohos/hypium`、`@ohos/hamock`），应用运行时没有三方包依赖。

### 2.2 获取与打开工程

```powershell
git clone <仓库地址> zhiyueAI2_pro
cd zhiyueAI2_pro
```

1. 打开 DevEco Studio → **Open** → 选择仓库根目录（包含 `build-profile.json5` 与 `oh-package.json5` 的目录）。
2. 首次打开会自动 **Sync**，生成 `oh_modules/` 与 `local.properties`（两者均不入库）。
3. 在 **File → Project Structure → Signing Configs** 勾选自动签名，或参考 [4.1 构建与签名](#41-构建与签名)。
4. 选择 `entry` 模块与模拟器 / 真机，点击 **Run**。

### 2.3 构建 HAP

#### 方式一：一键自检 + 构建（推荐）

脚本会先跑完 7 组自检，全部通过后才构建；任何一组失败都会中止，避免出错产物。

```powershell
powershell -ExecutionPolicy Bypass -File tools\build-check.ps1
```

可选参数：

| 参数 | 作用 |
| --- | --- |
| `-SkipSim` | 跳过全部自检，只构建 |
| `-AllowUnsigned` | 找不到签名配置时也继续，产出未签名 HAP |
| `-DevEcoHome 'D:\Dev code\DevEco Studio'` | 指定 DevEco Studio 安装目录 |

脚本会自动设置 `DEVECO_SDK_HOME` / `NODE_HOME` / `JAVA_HOME` / `PATH`，并在构建前用 `build-profile.local.json5` 临时覆盖签名配置、构建结束后恢复原文件。

#### 方式二：手动调用 hvigor

工程根目录**没有** `hvigorw` 包装脚本，需要使用 DevEco 自带的 `hvigorw.js`：

```powershell
$env:DEVECO_SDK_HOME = 'D:\Dev code\DevEco Studio\sdk'
$env:JAVA_HOME = 'D:\Dev code\DevEco Studio\jbr'
$env:Path = "$env:JAVA_HOME\bin;$env:Path"

& 'D:\Dev code\DevEco Studio\tools\node\node.exe' `
  'D:\Dev code\DevEco Studio\tools\hvigor\bin\hvigorw.js' `
  --mode module -p product=default -p buildMode=debug assembleHap --no-daemon
```

产物位置：

| 场景 | 产物 |
| --- | --- |
| 有签名配置（或用 `build-check.ps1`） | `entry/build/default/outputs/default/entry-default-signed.hap` |
| 未配置签名（仓库默认） | `entry/build/default/outputs/default/entry-default-unsigned.hap` |

**签名说明**：仓库内的 `build-profile.json5` 不含任何签名口令；本机签名放在被忽略的 `build-profile.local.json5` 中，`build-check.ps1` 构建前临时覆盖、结束后恢复。换机时在 DevEco 重新生成签名即可，不要提交 `sign/`、`.p12`、`.p7b`、`.cer`、`.pem`、`.jks`。

### 2.4 安装与运行

先确认设备在线（模拟器需先启动）：

```powershell
$hdc = 'D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
& $hdc list targets        # 期望输出 127.0.0.1:5555
```

启动模拟器（本机实例名为 `Mate 90 Pro`）：

```powershell
& 'D:\Dev code\DevEco Studio\tools\emulator\Emulator.exe' -start 'Mate 90 Pro'
```

安装并启动（统一使用 `bm install`，签名与未签名产物都适用）：

```powershell
$hdc = 'D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
$hap = 'entry\build\default\outputs\default\entry-default-signed.hap'

& $hdc file send $hap /data/local/tmp/zhiyue.hap
& $hdc shell 'bm install -p /data/local/tmp/zhiyue.hap -r'
& $hdc shell 'aa start -b com.zhiyue.app -a EntryAbility'
```

常用设备命令：

```powershell
# 卸载（签名冲突时先卸载再装）
& $hdc uninstall com.zhiyue.app

# 截图（保存到设备后取回）
& $hdc shell 'snapshot_display -f /data/local/tmp/shot.jpeg'
& $hdc file recv /data/local/tmp/shot.jpeg .\shot.jpeg

# 本机模型端口反向映射（Ollama）
& $hdc rport tcp:11434 tcp:11434
```

### 2.5 不依赖设备的离线自检

`tools/sim/` 下的脚本直接用 Node 加载工程里的**真实算法源码**（只把 `@kit.*` 系统模块替换为空实现），不需要模拟器：

```powershell
node tools/sim/run-sim.mjs              # 97 项算法自检 + 完整诊断→排题→作答仿真
node tools/sim/run-modules.mjs          # 11 个模块的题量、分类与总计（482 题）
node tools/sim/run-import-check.mjs     # 自定义题库校验：示例通过、重复题干/错误知识点被拒
node tools/sim/run-answer-chain.mjs     # 53 项提交链自检（重放、故障注入、重启恢复、并发）
node tools/sim/run-data-pipeline.mjs    # 73 项数据迁移 / 内容包 / 目标筛选 / 检索依据自检
node tools/sim/run-agent.mjs            # 32 项 Agent 编排自检（不依赖网络）
node tools/sim/run-retrieval-eval.mjs   # 知识检索 Top-3 召回率评测（阈值 85%）
```

需要 Node ≥ 22；若 `node` 不在 PATH，用 DevEco 自带 Node 执行：

```powershell
& 'D:\Dev code\DevEco Studio\tools\node\node.exe' tools\sim\run-sim.mjs
```

---

## 3. 使用指南

### 3.1 首次启动

1. **新手引导**：4 步说明今日任务、AI 处方、底部五个入口，可跳过，之后可在「我的」里重看。
2. **选择目标**：四级 / 六级 / 考研 / 日常等目标决定知识点范围与处方候选池。
3. **6 题诊断**：优先测 p≈0.5 的知识点，答完直接写入 BKT；未完成前首页会保留"先诊断"入口。
4. **首页今日处方**：看到"今日主攻 + 逐条理由 + 预计增益"，点「开始练习」进入答题。

### 3.2 五个主入口

底部导航固定为五个入口（`components/BottomNav.ets`）：

| 入口 | 页面 / 组件 | 主要内容 |
| --- | --- | --- |
| 首页 | `pages/Index.ets` | 今日任务、今日处方、自选模块练习、复习提醒横幅 |
| 报告 | `pages/LearningReport.ets`（内嵌） | 学习画像、算法诊断、错因分布、记忆保持与复习队列、错题本入口 |
| 学习 | `pages/LearningHub.ets`（内嵌） | 语法专项、词汇、自由练习、错题本、复习中心、每周计划、长难句、算法实验室、题库工坊 |
| 导师 | `pages/Tutor.ets`（内嵌） | AI 学习 Agent 对话、执行轨迹、来源与动作 |
| 我的 | `pages/Profile.ets`（内嵌） | 目标、头像、学习历程、成就、设置入口 |

> `LearningReport` / `LearningHub` / `Tutor` / `Profile` 通过 `Index` 内嵌渲染；其余页面注册在 `resources/base/profile/main_pages.json`，用 `router` 跳转。

### 3.3 AI 学习 Agent

在「导师」里直接描述需求，例如"我只有 20 分钟，先练什么"、"再来 3 道语法题"。

Agent 一条链：

```text
用户目标 / 追问
   │
   ▼
云端 LLM（JSON 工具计划） ──失败 / 无 Key──► 本地规则规划
   │
   ▼
白名单校验 + 用户约束校正（题量 / 范围）+ 必要工具补齐
   │
   ├─ learning_profile（BKT 画像）
   ├─ wrong_questions（错题本）
   ├─ pending_reviews（到期复习）
   ├─ today_plan（今日焦点）
   ├─ search_questions（题库检索）
   └─ propose_practice（EGS 排题预览）
   │
   ▼
云端回答 → 一致性护栏（题量 / 重点 / 动作） → 必要时用本地结果整理
   │
   ▼
界面展示来源 + 执行轨迹 + 依据 +「开始练习 / 错题重做 / 复习」动作
```

护栏约定：

- 工具白名单固定 6 个，未知工具直接拒绝；
- 模型不能写 BKT、改错题或替用户跳页，"开始练习"必须由用户点击；
- 无 Key、网络错误、非法 JSON、回答与本轮约束不一致时，全部降级为本地工具结果，界面 `source` 标记为 `local` / `hybrid` / `cloud`。

### 3.4 练习闭环

`pages/Practice.ets` 一屏呈现四层信息：处方（headline）→ 依据（rationale）→ 题目（角色标注）→ 结果（掌握度变化）。

| 模式 | 入口 | 特点 |
| --- | --- | --- |
| 智能练习 | 首页今日处方 | 6 题、EGS 排题、可直接看收益与约束 |
| Agent 处方 | 导师对话后的「开始练习」 | 继承用户题量（≤10）与领域约束 |
| 语法专项 | 学习 → 语法专项 | 只从语法知识点排题，复用同一闭环 |
| 到期复习 | 复习中心 →「只排到期复习」 | 仅排已到期知识点 |
| 错题重做 | 错题本 → 一键重做 | 复用练习页，答对自动移出错题本 |
| 自由练习 | 学习 → 自由练习 | 模块多选、题量 6/10/15、难度可选 |

答题过程中支持**跳过本题**；每答一题都会落盘会话快照，中途退出重进可**断点续做**。练习结束展示前后掌握度、每题的作用（针对弱项 / 补前置 / 间隔复习）与证据说明。

### 3.5 词汇与语法

- **词汇**：顶部切换 6 本词书（学术 / 校园 / 商务 / 环境 / 短语 / 四级），每词维护独立 BKT；页面同时显示总词汇掌握度与本词书掌握度；点击喇叭用端侧 TTS 朗读。
- **语法**：语法专项入口按前置关系排题；前置未达标时会先补基础（例如退化为"补动词基础"的 4 题左右），这是前置策略的正确行为。

### 3.6 复习中心与每周计划

- **复习中心**：按逾期程度分档（紧急 / 尽快 / 今天），可切换按逾期天数或掌握度排序；显示半衰期、复习间隔、逾期天数；顶部提示"最该先复习"。
- **每周计划**：按弱项、前置、就绪度排 7 天 14 个槽位，今天置顶，可一键开始当天计划。

### 3.7 报告、图谱、长难句与错题本

- **学习报告**：学习天数、连续学习、答题统计、最近一轮练习的掌握度变化、算法诊断、错因分布、记忆保持与到期复习（EGS / EF-BKT 的收敛结论在算法实验室查看）。
- **知识图谱**：12 个知识点按前置深度自动分层，节点颜色表示掌握度，点击查看详情。
- **长难句解析**：粘贴英文长句，离线拆主干 / 从句 / 介词短语并给翻译顺序；配置模型后可追加 AI 讲解，失败自动回退离线结果。
- **错题本**：答错自动收录、答对自动移出，支持查看原题与一键重做。

### 3.8 自由练习与我的题库

1. **自由练习**：首页「自选模块练习」或学习中心「自由练习」→ 勾选模块（可多选）→ 选题量 6/10/15、难度自适应 / 基础 / 进阶 / 挑战 → 开始。
2. **我的题库**：自由练习页「导入题库」→「填入示例」或粘贴 JSON → 校验并导入；导入题先进入**待审核**状态，点「审核通过并启用」后才会出现在「我的题库」模块与智能处方候选池，避免未核对答案的题误导学生。
3. 导入题必须挂在已有 12 个知识点上，不新增知识点，也不改变图谱结构。

### 3.9 服务卡片与系统通知

**服务卡片**（`form_config.json`）：

| 卡片 | 尺寸 | 内容 |
| --- | --- | --- |
| `ZhiyueTodayCard`「今日处方」 | 2×2（默认） | 今日主攻、掌握度、待复习数；点「去练习 / 自选模块」直达 |
| `ZhiyuePlanCard`「学习计划」 | 2×4 | 逐条计划行；点条目进入练习 |

卡片每 1 小时刷新一次，并在每天 08:00 定时刷新；App 回前台与练习结束时也会主动推送。

**到期复习通知**：每天最多一次，按日期去重；首次触发时申请通知授权，被拒绝则静默跳过；可在「设置 → 学习设置」关闭。

### 3.10 算法实验室与题库工坊

- **算法实验室**（`pages/AlgorithmLab.ets`）：手动答对 / 答错观察 BKT 贝叶斯更新轨迹、查看推荐决策解释、对比 EGS / 配额 / 随机基线、查看算法自检与题目生成报告。全部为离线模拟，不修改真实学习数据。
- **题库工坊**（`pages/QuestionStudio.ets`）：知识点覆盖度、题量分布、生成 / 拒绝报告与样本预览。

### 3.11 设置与数据管理

入口：「我的」→「设置」（`pages/Settings.ets`）。

| 功能 | 说明 |
| --- | --- |
| 每日目标 | 与首页"今日已答 N 题"联动 |
| 到期复习通知 | 开关 + 立即测试 |
| 数据备份 / 恢复 | 本地备份、最近一次备份时间、恢复后自动数据体检 |
| 导出作答数据 | 生成 CSV（匿名 ID + 事件流），用于实验分析 |
| 重新做诊断 | 重走 6 题定位，不清空已练掌握度 |
| 演示工具 | 掌握度回溯（`backdateAllBKTStates`），用于演示到期复习 |
| 清除学习数据 | 按分组清除 BKT / 错题 / 事件 / 内容包等 |

### 3.12 核心模块 API

以下为应用内部模块的稳定入口（ArkTS 源码直接 import，不是 HTTP 接口）。

**算法 `entry/src/main/ets/algorithms/`**

| 函数 | 签名 / 说明 |
| --- | --- |
| `planSession` | `planSession(states: BKTState[], exposures: Record<string, ItemExposure>, options?: PlanOptions): PracticePlan`；`options.strategy` 为 `'expected-gain'`（EGS）或 `'quota'` |
| `diagnoseWeaknesses` | `diagnoseWeaknesses(...)`：输出 `WeaknessReport[]`（gap / confidence / readiness / priority） |
| `predictCorrectProbability` / `estimateItemGain` | 单题答对概率与期望掌握度增益 |
| `reviewIntervalDays` / `isReviewDue` / `reviewReason` | 复习间隔（1/3/7/14 天）、到期判定与可读理由 |
| `withDecay` / `stateHalfLifeDays` | 个体遗忘衰减与半衰期 |
| `getBKTStates(context, ids)` | 读取（含衰减后的）知识点状态 |
| `updateAndSaveBKT(context, knowledgePointId, isCorrect, evidence?, isReview?, eventId?, eventTimestamp?)` | 证据融合更新 + 落盘 |
| `updateVocabularyWord(context, word, isCorrect, evidence?, eventId?, eventTimestamp?)` | 词级 BKT 更新 |
| `aggregateVocabularyMastery(...)` | 已见词 + 未见词先验聚合 |
| `selectPlacementExercise(...)` / `placementUncertainty` | 冷启动诊断选题与信息量 |
| `buildWeeklyPlan(reports, todayIndex)` | 7 天 14 槽位计划 |
| `classifyError(...)` / `errorCauseLabel(...)` | 错因归类 |
| `parseLongSentence(input)` | 离线长难句结构 |
| `buildAnswersCsv(events, options)` / `summarizeEvents(events)` | CSV 导出与统计 |
| `computeLogOddsShift(...)` / `applyLogOddsShift(...)` | EF-BKT 对数几率修正 |
| `runSelfTests()` | 97 项算法自检 |

**服务 `entry/src/main/ets/services/`**

| 模块 | 关键导出 |
| --- | --- |
| `PracticeService` | `buildPracticePlan(context, itemCount?, goal?)`、`buildAgentPracticePlan(context, request)`、`buildGrammarPlan`、`buildReviewPlan`、`buildFreePracticePlan(context, request)`、`buildWrongBookPlan`、`savePracticeRecord`、`savePracticeSessionState` / `loadPracticeSessionState`、`recordWrongAnswer` / `clearWrongAnswer`、`requestPracticeMode` / `consumePracticeMode`、`requestFreePractice` / `consumeFreePracticeRequest`、`requestAgentPractice` / `consumeAgentPracticeRequest` |
| `AgentService` | `runAgentTurn(context, question, history?): Promise<AgentReply>`（`source` = `cloud` / `hybrid` / `local`，含 `steps` / `references` / `evidences` / `action`） |
| `AgentTools` | `runAgentTool(...)`：6 个本地工具 |
| `AgentPlanner` | `planAgentLocally`、`parseAgentPlanJson`、`extractAgentConstraints`、`guardAgentPlan`、`isAllowedAgentTool`、`isActionAnswerConsistent` |
| `LearningDataService` | `saveLearningEvent`、`getLearningEvents`、`getLearningEventsByDate`、`getLearningDays`、`getLearningStreak`、`getLearningStatistics`、`clearLearningData` / `clearAllLearningData`、`getLearningDataKeys` |
| `AnswerSubmissionService` | `submitAnswer`、`recoverPendingAnswers`、`loadQuarantinedAnswers`、`loadRawAnswerEvents`、`pendingAnswerCount`、`loadAnswerProgress`、`classifyFailure` |
| `ContentPackService` | `validatePack(text)`、`importPack(context, text)`、`approveImportedPack`、`rollbackImportedPack`、`verifyImportedPacks`、`getActivePackMeta`、`clearImported`、`samplePack()` |
| `LlmConfigService` | `loadLlmConfig`、`saveLlmConfig`、`testLlmConnection`、`getLlmConfig`、`isLlmConfigured` |
| `LlmGuard` | `classifyHttpStatus`、`classifyErrorMessage`、`clampInput` / `clampOutput`、`sanitizeLog`、`tryAcquireRequestSlot`、`resetRateLimit` |
| `TutorService` | `retrieveCandidates(question, limit?)`、`askTutor(question)`、`isRemoteTutorEnabled()` |
| `LlmClient` | `explainLongSentence(...)`、`offlineExplanation(...)` |
| `DataMigrationService` | `migrateLearningData`、`createBackup`、`restoreLatestBackup`、`restoreBackupByKey`、`recoverInterruptedRestore`、`getDataHealth`、`latestBackupAt` |
| `StartupCoordinator` | `startDataInitialization(context)`、`getStartupResult()` |
| `WidgetSync` | `buildSnapshot`、`buildPlanLines`、`persist`、`pushUpdate`、`refresh`、`cacheFormId` / `uncacheFormId` |
| `DataExportService` | `exportAnswersCsv`、`ensureAnonymousId` |
| `GoalService` | `loadLearningGoal`、`saveLearningGoal`、`hasLearningGoal`、`goalDisplayName` |
| `PlacementService` | 诊断进度、完成判定与重置 |
| `OnboardingService` | 引导完成状态 |
| `ProfileService` | 头像选项（`AVATAR_OPTIONS` / `getAvatarOption`） |
| `DataWriteLock` | `runDataExclusive(task)` |

**模型 `entry/src/main/ets/models/`**

| 模块 | 关键导出 |
| --- | --- |
| `KnowledgeCatalog` | `KNOWLEDGE_POINTS`（12）、`getKnowledgePointById`、`getKnowledgePointName`、`getAllKnowledgePointIds`、`getKnowledgePointIdsByGoal`、`LEARNING_GOALS` |
| `ExerciseBank` | `getExerciseBankSize`、`getExercisesForKnowledgePoint`、`getExerciseById`、`getVocabularyExercisesByTopic`、`getGenerationReport`、`registerExternalExercises`、`getExternalExercises`、`getPendingReviewCount`、`isApprovedForPractice` |
| `ModuleCatalog` | `LEARNING_MODULES`（11）、`getModuleById`、`getModuleExercises`、`getModuleExerciseCount` |
| `VocabularyData` | `VOCAB_TOPICS`（6 本词书）、`ALL_VOCABULARY_WORDS`（130）、`getTodayString` |
| `LearningModels` | `LearningEvent`、`PracticeRecord`、`SavedPracticeSession`、`WrongRecord`、`AnswerEvent`、`DATA_VERSION = 3` 等数据模型与上限常量 |

### 3.13 目录结构

```text
zhiyueAI2_pro/
├── AppScope/                       # 应用级配置与资源（bundleName com.zhiyue.app）
├── entry/
│   └── src/main/
│       ├── module.json5            # entry 模块、权限、Ability / ExtensionAbility
│       ├── ets/
│       │   ├── algorithms/         # 纯算法（可被 Node 直接加载做仿真）
│       │   │   ├── AdaptiveExerciseScheduler.ets  # 诊断 + 处方 + 选题 + 解释（核心）
│       │   │   ├── AlgorithmSelfTest.ets          # 97 项算法断言
│       │   │   ├── BKTService.ets                 # BKT 四参数 + 衰减 + 持久化 + 词级 BKT
│       │   │   ├── ErrorDiagnosis.ets             # 错因归类
│       │   │   ├── EvidenceModel.ets              # 证据融合（时长 / 难度）
│       │   │   ├── ExportFormat.ets               # CSV 导出格式
│       │   │   ├── GraphLayout.ets                # 12 节点按前置深度分层
│       │   │   ├── HashUtil.ets                   # 内容包 SHA-256 摘要
│       │   │   ├── LongSentenceParser.ets         # 离线长难句结构
│       │   │   ├── PlacementSelector.ets          # 冷启动诊断选题
│       │   │   ├── QuestionGenerator.ets          # 模板生成 + 三层校验
│       │   │   ├── ReviewPriority.ets             # 逾期分档与排序
│       │   │   └── WeeklyPlanner.ets              # 7 天 14 槽位
│       │   ├── models/
│       │   │   ├── ExerciseBank.ets               # 482 题（118 语法 + 364 词汇）
│       │   │   ├── ExperimentHighlights.ets       # 实验结论卡文案
│       │   │   ├── GeneratedBank.ets              # 大模型生成题库入口（默认空）
│       │   │   ├── KnowledgeCatalog.ets           # 12 知识点、前置关系、BKT 参数、目标
│       │   │   ├── LearningModels.ets             # 统一数据模型与版本
│       │   │   ├── ModuleCatalog.ets              # 11 个练习模块
│       │   │   └── VocabularyData.ets             # 6 本词书 / 130 词 / 主题聚合
│       │   ├── services/
│       │   │   ├── AgentPlanner.ets               # 意图 / 工具计划 / 护栏（纯函数）
│       │   │   ├── AgentService.ets               # Agent 回合编排与降级
│       │   │   ├── AgentTools.ets                 # 6 个本地工具
│       │   │   ├── AnswerSubmissionService.ets    # 幂等提交链、待提交队列、隔离区
│       │   │   ├── ContentPackService.ets         # 自定义题库校验 / 导入 / 审核 / 回滚
│       │   │   ├── DataExportService.ets          # CSV 导出
│       │   │   ├── DataMigrationService.ets       # 版本迁移、备份 / 恢复、数据体检
│       │   │   ├── DataWriteLock.ets              # 数据写互斥
│       │   │   ├── GoalService.ets                # 学习目标
│       │   │   ├── LearningDataService.ets        # 学习事件流与统计
│       │   │   ├── LlmClient.ets                  # 长难句 LLM 适配
│       │   │   ├── LlmConfigService.ets           # 运行时模型配置 + AssetStoreKit 密钥
│       │   │   ├── LlmGuard.ets                   # 限流、错误分类、日志脱敏
│       │   │   ├── OnboardingService.ets          # 新手引导状态
│       │   │   ├── PlacementService.ets           # 诊断测评状态
│       │   │   ├── PracticeService.ets            # 处方 / 曝光 / 历史 / 断点续做 / 错题
│       │   │   ├── ProfileService.ets             # 头像选项
│       │   │   ├── StartupCoordinator.ets         # 启动数据屏障（迁移→续传→体检）
│       │   │   ├── TutorService.ets               # 题库检索与答疑回退
│       │   │   └── WidgetSync.ets                 # 卡片快照与推送
│       │   ├── common/
│       │   │   ├── Breakpoints.ets                # compact / medium / expanded 断点
│       │   │   ├── Feedback.ets                   # 作答震动反馈
│       │   │   └── ReviewNotifier.ets             # 到期复习通知
│       │   ├── components/
│       │   │   ├── BottomNav.ets                  # 底部五入口导航
│       │   │   └── Onboarding.ets                 # 四步新手引导
│       │   ├── config/
│       │   │   ├── ModelConfig.ets                # 默认模型配置 + URL 白名单
│       │   │   └── TrustedPublishers.ets          # 内容包可信发布者
│       │   ├── entryability/EntryAbility.ets      # 启动、卡片路由白名单、数据屏障
│       │   ├── entrybackupability/EntryBackupAbility.ets
│       │   ├── entryformability/EntryFormAbility.ets
│       │   ├── widget/pages/                      # WidgetCard（2×2）/ WidgetPlanCard（2×4）
│       │   └── pages/
│       │       ├── Index.ets                      # 首页（内嵌 报告 / 学习 / 导师 / 我的）
│       │       ├── LearningReport.ets             # 学习报告（内嵌）
│       │       ├── LearningHub.ets                # 学习中心（内嵌）
│       │       ├── Tutor.ets                      # AI 导师（内嵌）
│       │       ├── Profile.ets                    # 个人主页（内嵌）
│       │       ├── Practice.ets                   # 练习闭环
│       │       ├── Placement.ets                  # 6 题诊断
│       │       ├── ModulePractice.ets             # 自由练习 + 导入题库
│       │       ├── Vocabulary.ets                 # 词书 + TTS + 词级 BKT
│       │       ├── Grammar.ets                    # 语法专项入口
│       │       ├── WrongBook.ets                  # 错题本
│       │       ├── ReviewCenter.ets               # 复习中心
│       │       ├── WeeklyPlan.ets                 # 每周计划
│       │       ├── KnowledgeGraph.ets             # 知识图谱
│       │       ├── LongSentence.ets               # 长难句解析
│       │       ├── AlgorithmLab.ets               # 算法实验室
│       │       ├── QuestionStudio.ets             # 题库工坊
│       │       ├── Settings.ets                   # 设置与数据管理
│       │       └── AiSettings.ets                 # 模型连接设置
│       └── resources/                             # 资源、页面清单、卡片配置、备份配置
├── tools/
│   ├── sim/                        # 离线自检与仿真（Node ≥ 22）
│   ├── experiment/                 # 实验数据模板与分析脚本
│   ├── llm/                        # 题库生成流水线（配置不入库）
│   ├── build-check.ps1             # 自检 + 构建
│   ├── defense-preflight.ps1       # 答辩上场前环境自检
│   ├── secret-scan.ps1             # 凭据扫描
│   └── package-delivery.ps1        # 交付包打包
├── docs/                           # 需求、设计、实验、测试、答辩材料与截图
├── release/                        # 签名 HAP 与交付压缩包（不入库）
├── build-profile.json5             # 产品 / 模块 / SDK 版本（不含签名）
├── build-profile.local.json5       # 本机签名配置（忽略，不入库）
├── oh-package.json5                # 依赖与 modelVersion
├── code-linter.json5               # Code Linter 规则
└── hvigorfile.ts                   # hvigor 插件入口
```

### 3.14 算法与数据流

```text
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

```text
gap        = max(0, target - mastery)
confidence = 1 - 1 / (attempts + 1)
readiness  = min(1, 前置掌握度 / 0.5)
priority   = gap × (0.55 + 0.45 × confidence) × (0.35 + 0.65 × readiness)
（前置未达标时 priority × 0.5，把机会让给前置知识点）
```

遗忘与复习：

```text
长时间不练：P(L) ← P0 + (P(L) - P0) · 0.5^(Δt / 7)      // 向初始值回落，7 天半衰期
个体半衰期：3 ~ 21 天，复习结果会拉长或缩短
复习间隔：掌握度 <0.5 → 1 天，<0.7 → 3 天，<0.85 → 7 天，否则 14 天
到期知识点占用每日处方 1~2 题（排除本轮主攻目标）
```

证据融合（EF-BKT）：

```text
logit P(L|作答) = logit P(L|对错) + β · z(t) + η · (d - 2)
z(t) = clamp(log2(实际时长 / 预期时长), -1, 1)
β = 0.7（用时每翻一倍，掌握几率 ×0.50），η = 0.15（难度每级）
```

---

### 3.15 已知边界

- EF-BKT 的 β=0.7 目前由仿真标定，时长—掌握度的真实关系仍需真人小样本验证；若真实数据不支持，β 可降到 0.3 或关闭，模型会退回标准 BKT。
- 词汇已扩到 6 本词书 / 130 词 / 364 道词汇题，但未按 CET-4 词频扩到千级；词书掌握度是聚合值，不是官方词汇量。
- 题库为内置题 + 本地模板生成 + 自定义导入（482 道）；题目生成器仍是模板 / 可插拔实现，**Agent 的真实 LLM 用于意图规划、工具选择和回答，不直接生成入库题目**。
- 自定义题库必须挂在已有 12 个知识点上；导入题不新增知识点，也不改变图谱结构。
- 服务卡片/TTS 已在模拟器登记证据；卡片点击的等价路由已验证，真机手点和纯英文音色仍建议答辩前确认一次，通知为系统能力主验收项。
- 自由练习不替用户做前置替换；若所选模块题量不足，会按实际题量生成并在理由中说明。
- 学习状态、BKT、错题、计划保存在本机；启用云端模型后，当前提问和必要的工具结果会发送给模型提供方，**不是"所有数据都不出设备"**。
- 本版本没有跨设备流转 / 分布式数据对象；这是主动范围取舍，完整论证见 [选题论证](docs/选题论证.md)。
- EGS 的收益受题库规模限制：语法点各 14 题（含生成）时冷启动平均掌握度提升有限；难度修正是经验值，需要用实测 p 值替换。
- PF 的收益依赖"个体遗忘速度确实不同"：仿真里用更高复习量换取少量掌握度提升，半衰期估计本身并不比固定 7 天更准；真实数据不支持时应关闭 PF。
- 掌握度上下限取 1%~99%，避免出现"100% 已掌握"的误导性表述。

---

## 4. 配置说明

### 4.1 构建与签名

| 文件 | 作用 | 是否入库 |
| --- | --- | --- |
| `build-profile.json5` | 产品、SDK 版本、模块、构建模式（`debug` / `release`）；**提交版本不含签名** | 是 |
| `build-profile.local.json5` | 本机签名配置（`signingConfigs` + `signingConfig` 绑定），`build-check.ps1` 构建时临时启用 | 否（`.gitignore`） |
| `build-profile.local.example.json5` | 本机签名配置示例，只含占位符，不含真实口令/路径 | 是 |
| `build-profile.template.json5` | 交付包/新机器使用的脱敏构建模板（不含签名） | 是 |
| `local.properties` | IDE 生成的本地 SDK 路径 | 否 |
| `code-linter.json5` | Code Linter 规则（含安全类规则） | 是 |

签名做法（任选其一）：

1. **IDE 与脚本统一签名（推荐）**：把 `build-profile.local.json5` 的内容复制到 `build-profile.json5`，然后在本地执行 `git update-index --skip-worktree build-profile.json5`——此后 DevEco Run 与 `build-check.ps1` 产出同一证书的 HAP，`git status` 也不会出现该文件，不会误提交口令。若哪天 IDE 又开始产出 `entry-default-unsigned.hap`，说明本机签名被还原，重做一次即可（需要恢复跟踪时执行 `git update-index --no-skip-worktree build-profile.json5`）。
2. 只用脚本签名：保持仓库里的 `build-profile.json5` 不含签名，DevEco Run 部署未签名 HAP；此时不要在同一台设备上混装脚本产出的签名 HAP，否则会触发签名不一致。
3. 只用未签名产物：`powershell -ExecutionPolicy Bypass -File tools\build-check.ps1 -AllowUnsigned`，并确保设备上没有同 bundleName 的签名版本。

> 签名材料（`.p12` / `.p7b` / `.cer`）与口令不要提交；`build-profile.json5` 里的口令是 DevEco 加密串，泄露后仍应视为敏感信息。

### 4.2 模型服务配置

模型地址与模型名在 App 内配置，**不要写入源码**：

1. 启动应用 → 底部「导师」→ 右上角「配置」，或「我的 → 设置 → AI 模型与连接」；
2. **云端**：填 Base URL（如 `https://api.deepseek.com/v1`）、模型名（如 `deepseek-chat`）、自己的 API Key；服务需兼容 OpenAI `/chat/completions`；
3. **本机模型**：电脑运行 Ollama 后执行 `hdc rport tcp:11434 tcp:11434`，Base URL 用 `http://127.0.0.1:11434/v1`，模型名以 `ollama list` 为准；
4. 点「测试连接」，再点「保存」。Key 写入 AssetStoreKit；清除 Key 即回本地工具模式。

地址校验规则（`config/ModelConfig.ets`）：

- 生产地址必须是 `https://`；
- 仅额外允许 `http://127.0.0.1`、`http://localhost`、`http://10.0.2.2`（课堂演示 / Ollama）；
- 输入完整 `/chat/completions` 地址会自动还原成 Base URL。

> 本地 1.5B 模型只用于验证链路，规划 / 回答质量可能弱于 DeepSeek。无论用哪种模型，无 Key、断网、非法 JSON、回答与工具约束不一致时都会走本地降级 / 护栏。

### 4.3 权限与系统能力

`entry/src/main/module.json5` 声明的权限：

| 权限 | 用途 |
| --- | --- |
| `ohos.permission.INTERNET` | 调用云端模型 / 检索 |
| `ohos.permission.VIBRATE` | 答对答错震动反馈 |

运行时申请：通知授权（到期复习提醒，可拒绝，拒绝后其它功能不受影响）。

使用的系统能力：服务卡片（`FormExtensionAbility` + 两张卡）、通知（`@kit.NotificationKit`）、端侧 TTS（`@hms.ai.textToSpeech`，不可用时静默降级）、安全存储（`@kit.AssetStoreKit`）、备份（`BackupExtensionAbility`）、文件选择与导出（`@kit.CoreFileKit`）。

### 4.4 数据存储与版本

- 存储介质：`Preferences`（存储名 `learning_prefs`），键值分组见 `LearningDataService.getLearningDataKeys()`。
- 学习数据版本：`DATA_VERSION = 3`（`models/LearningModels.ets`）；启动时 `StartupCoordinator` 依次执行「恢复中断的恢复 → 版本迁移 → 续传待提交作答 → 数据体检」，页面读取核心数据前会等待该屏障，失败时显示明确提示而不是伪装成空数据。
- 作答提交链：事件带幂等 ID，先进的原始事件日志（上限 4000）、待提交队列（上限 500）、已应用 ID、进度与隔离区，异常可重放与恢复。
- API Key：优先存 AssetStoreKit（别名固定，`Accessibility.DEVICE_FIRST_UNLOCKED`），不写入源码、日志或 HAP。
- 内容包：JSON 经 `validatePack` 校验后写入 Preferences，审核通过才注册进题库；单个包最多 200 题；内容包协议要求 App ≥ `1.1.0`（`ContentPackService.APP_VERSION`），包内 `minAppVersion` 高于当前版本时拒绝导入。

### 4.5 环境变量与路径

`build-check.ps1` 会自动设置下列变量；手动构建时需要自己设置：

| 变量 | 示例值 | 说明 |
| --- | --- | --- |
| `DEVECO_SDK_HOME` | `D:\Dev code\DevEco Studio\sdk` | HarmonyOS SDK 根目录 |
| `JAVA_HOME` | `D:\Dev code\DevEco Studio\jbr` | 构建依赖的 JDK |
| `NODE_HOME` | `D:\Dev code\DevEco Studio\tools\node` | hvigor 使用的 Node |
| `PATH` | `%JAVA_HOME%\bin;...` | 保证 `java` 可被 hvigor 调用 |

常用工具路径（本机）：

| 工具 | 路径 |
| --- | --- |
| hvigor | `D:\Dev code\DevEco Studio\tools\hvigor\bin\hvigorw.js` |
| Node | `D:\Dev code\DevEco Studio\tools\node\node.exe` |
| hdc | `D:\Dev code\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe` |
| 模拟器 | `D:\Dev code\DevEco Studio\tools\emulator\Emulator.exe` |

### 4.6 脚本工具箱

| 脚本 | 用途 |
| --- | --- |
| `tools\build-check.ps1` | 7 组自检 + 构建 HAP（`-SkipSim` / `-AllowUnsigned` / `-DevEcoHome`） |
| `tools\defense-preflight.ps1` | 答辩上场前自检：设备在线、应用已装、Ollama 模型可预热并建立 `rport`、应用可启动；可用 `-Model` 指定本机模型 |
| `tools\secret-scan.ps1` | 凭据与敏感信息扫描（HIGH 退出码 1；`-All` 含构建产物，`-FailOnWarn` 严格模式） |
| `tools\package-delivery.ps1` | 生成不含秘密的交付 ZIP（排除 `.git`、HAP、签名材料与 `build-profile.local.json5`） |
| `node tools/sim/run-sim.mjs` | 97 项算法自检 + 仿真 |
| `node tools/sim/run-modules.mjs` | 模块题量与题库总计 |
| `node tools/sim/run-import-check.mjs` | 自定义题库校验 |
| `node tools/sim/run-answer-chain.mjs` | 提交链（53 项） |
| `node tools/sim/run-data-pipeline.mjs` | 数据迁移 / 内容包 / 目标筛选（73 项） |
| `node tools/sim/run-agent.mjs` | Agent 编排（32 项，HTTP 响应由替身注入） |
| `node tools/sim/run-retrieval-eval.mjs` | 知识检索 Top-3 召回率（阈值 85%） |
| `node tools/sim/run-storage-bench.mjs` | 存储容量与读写开销基线（1000 / 5000 / 10000 条事件） |
| `node tools/sim/run-efbkt.mjs` | 证据融合实验（正信号 / 无信号 / 反向信号） |
| `node tools/sim/run-egs.mjs` | 期望收益排题 vs 配额启发式 |
| `node tools/sim/run-pf.mjs` | 个性化遗忘 vs 固定 7 天 |
| `node tools/sim/run-experiment.mjs` | 调度策略对照（随机 / 最低掌握度 / 本方案） |
| `tools/sim/auto-practice.ps1`、`tap-text.ps1`、`tap-first-option.ps1` | 设备端自动点按辅助 |
| `tools/llm/gen-questions.mjs` | 离线题库生成流水线（读取 `tools/llm/config.json`，该文件不入库） |

实验结论与效度威胁见 [EF-BKT 实验报告](docs/EF-BKT实验报告.md)、[EGS 实验报告](docs/EGS实验报告.md)、[PF 实验报告](docs/PF实验报告.md)、[实验报告](docs/实验报告.md)。

### 4.7 自定义题库格式

「自由练习 → 导入题库」使用如下 JSON（最多 200 题，逐题校验）：

```json
{
  "name": "我的四级冲刺",
  "version": "1.0.0",
  "questions": [
    {
      "knowledgePointId": "grammar-past-simple",
      "difficulty": 2,
      "stem": "He ___ to Beijing last year.",
      "options": ["goes", "went", "gone", "going"],
      "answerIndex": 1,
      "explanation": "last year 提示一般过去时，go 的过去式是 went。"
    }
  ]
}
```

| 字段 | 约束 |
| --- | --- |
| `knowledgePointId` | 必须是 `KnowledgeCatalog` 中已存在的 12 个知识点 ID 之一 |
| `difficulty` | 1 / 2 / 3 |
| `stem` | 非空，且不能与内置题库或已导入题目重复 |
| `options` | 恰好 4 个非空选项 |
| `answerIndex` | 0 ~ 3，指向 `options` |
| `explanation` | 解析文本（建议填写） |

校验通过后题目进入**待审核**状态，点「审核通过并启用」后才参与练习；也可回滚或清除已导入内容。

---

## 5. 常见问题

### 5.1 安装报 `9568332 install sign info inconsistent`

**原因**：设备上已有同 bundleName、但签名证书不同的旧版本。常见来源是「DevEco Run 部署未签名 HAP」与「脚本 `bm install` 部署签名 HAP」混用。
**现象**：`bm install` 失败但 `aa start` 仍显示成功——启动的其实是旧版本。
**一次性处理**：先卸载再安装。

```powershell
& $hdc uninstall com.zhiyue.app
& $hdc file send entry\build\default\outputs\default\entry-default-signed.hap /data/local/tmp/zhiyue.hap
& $hdc shell 'bm install -p /data/local/tmp/zhiyue.hap -r'
```

**彻底解决**：让 IDE 与脚本使用同一份证书，见 [4.1 构建与签名](#41-构建与签名) 的「IDE 与脚本统一签名」。

**本机最常见场景**：如果执行过 `git checkout -- build-profile.json5`（或刚克隆仓库），IDE 会重新构建 **未签名** HAP——日志里能看到它推送的是 `...\entry-default-unsigned.hap`，装到已有签名版本的设备上就报 9568332。处理：

1. 把 `build-profile.local.json5` 的 `signingConfigs` 与 `products[].signingConfig` 复制回 `build-profile.json5`（或在 Project Structure → Signing Configs 勾选自动签名）；
2. 执行 `git update-index --skip-worktree build-profile.json5`，让本机签名不进 Git；
3. DevEco **Sync Project** 后重新 Run，日志应显示 `SignHap` 并推送 `entry-default-signed.hap`。

### 5.2 构建报 `spawn java ENOENT`

**原因**：未设置 `JAVA_HOME`，hvigor 找不到 JDK。
**处理**：设置 `JAVA_HOME` 并把 `jbr\bin` 加进 `PATH`（见 [4.5](#45-环境变量与路径)），或直接用 `tools\build-check.ps1`（脚本已处理）。

### 5.3 `hdc file send` 卡住 / 传输无响应

**原因**：模拟器或 hdc 服务假死。
**处理**：`& $hdc list targets` 确认设备在线；重启模拟器（`Emulator.exe -start 'Mate 90 Pro'`）后重试；必要时重启 hdc 服务或用 `bm install` 直接安装设备上已有的 HAP。

### 5.4 模拟器离线，`hdc list targets` 为空

**处理**：先启动模拟器并等待桌面出现；确认实例名与端口（默认 `127.0.0.1:5555`）；多设备时用 `-t 127.0.0.1:5555` 指定目标。

### 5.5 `build-check.ps1` 报"未发现签名配置"

**原因**：仓库内 `build-profile.json5` 不含 `signingConfigs`，且没有 `build-profile.local.json5`。
**处理**：在 DevEco 生成签名（会写入 `build-profile.local.json5`），或加 `-AllowUnsigned` 只产未签名 HAP。

### 5.6 自检脚本报 Node 版本过低

**要求 Node ≥ 22**（脚本使用 Node 原生 TypeScript 类型擦除）。升级 Node，或改用 DevEco 自带 Node：

```powershell
& 'D:\Dev code\DevEco Studio\tools\node\node.exe' tools\sim\run-sim.mjs
```

### 5.7 模型"测试连接"失败

按顺序排查：

1. Base URL 是否以 `https://` 开头（或使用 `http://127.0.0.1` / `http://localhost` / `http://10.0.2.2`）；
2. 服务是否兼容 OpenAI `/chat/completions`（可先填完整地址，保存时会自动还原 Base URL）；
3. API Key 是否正确、是否欠费 / 被限流（401 / 429 会给出对应提示）；
4. 本机 Ollama 是否已执行 `hdc rport tcp:11434 tcp:11434`，模型名是否与 `ollama list` 一致；
5. 模拟器是否允许访问网络（`ohos.permission.INTERNET` 已声明）。

### 5.8 Agent 回答显示"本地降级"

这是设计行为，不是故障：无 Key、断网、模型返回非法 JSON、或回答与本轮题量 / 重点 / 动作约束不一致时，会回退到本地工具结果。界面 `source` 为 `local` / `hybrid` 即表示发生了降级。

### 5.9 服务卡片不显示或不刷新

- 卡片需要手动添加：长按桌面 → 服务卡片 → 知跃 AI → 选择「今日处方」（2×2）或「学习计划」（2×4）；
- 刷新周期为每 1 小时与每天 08:00，App 回前台、练习结束也会主动推送；
- 若长时间不更新，重新添加卡片或重启应用。

### 5.10 到期复习通知不弹

- 首次触发时会申请通知授权，拒绝后需到系统设置里手动开启；
- 检查「设置 → 学习设置 → 到期复习通知」开关；
- 通知每天最多一次，当天已提醒过不会重复。

### 5.11 首页一直提示"先做诊断"

6 题诊断未完成或诊断状态被重置时会保留该入口。完成 6 题即可消失；「设置 → 重新做诊断」只重置诊断，不清空已练掌握度。

### 5.12 数据看起来"变空"或启动提示 degraded / failed

启动屏障会先迁移、续传待提交作答并做数据体检。`degraded` 表示部分能力降级但仍可进入；`failed` 会明确提示而不是显示空数据。可在「设置」查看数据体检结果、用最近备份恢复，或导出 CSV 留档。

### 5.13 自由练习的题量少于所选数量

所选模块题量不足时会按实际题量生成，并在处方理由中说明；自由练习不做前置替换，需要前置补强请用智能练习或语法专项。

---

## 6. 贡献指南

### 6.1 分支与提交

- 从 `main` 切功能分支：`feat/xxx`、`fix/xxx`、`docs/xxx`；
- 提交信息说明"改了什么 + 为什么"，涉及算法参数变更需附自检 / 实验数据；
- 不要提交：`build/`、`oh_modules/`、`.hvigor/`、`local.properties`、`build-profile.local.json5`、签名材料、`tools/llm/config.json`、任何 API Key。

### 6.2 代码规范

- 统一 ArkTS / ArkUI 写法，保持 Stage 模型结构；
- 遵循 `code-linter.json5`（`@performance/recommended`、`@typescript-eslint/recommended` 与安全类规则），提交前在 IDE 里跑一次 Code Linter；
- 算法与纯函数放 `algorithms/`，可被 `tools/sim` 直接加载；页面只做状态与渲染，不写算法；
- 新增知识点需同时更新 `KnowledgeCatalog`（前置关系 / 目标掌握度 / BKT 参数）、图谱分层与自检断言；
- 新增题目走 `ContentPackService` 的校验路径，或补进 `ExerciseBank` / `GeneratedBank` 后更新题量断言；
- 中文注释解释"为什么"，不复述"做了什么"。

### 6.3 提交前检查清单

```powershell
# 1) 自检 + 构建
powershell -ExecutionPolicy Bypass -File tools\build-check.ps1

# 2) 凭据扫描（发现 HIGH 必须清除或轮换）
powershell -ExecutionPolicy Bypass -File tools\secret-scan.ps1

# 3) 需要交付包时
powershell -ExecutionPolicy Bypass -File tools\package-delivery.ps1
```

逐项确认：

- [ ] 7 组自检全部通过（97 / 482 题 / 导入校验 / 53 / 73 / 检索 85% / 32）；
- [ ] `assembleHap` 构建成功，模拟器可安装并启动；
- [ ] 核心链路手测：诊断 → 智能练习 → 掌握度变化 → 错题本 → 复习中心 → 报告；
- [ ] Agent：有 Key 与无 Key 各走一次，确认 `source` 与动作一致；
- [ ] 新增 / 修改的截图与文档链接有效；
- [ ] 无密钥、无本机绝对路径进入交付物。

### 6.4 文档索引

**交付文档（优先阅读）**

| 文档 | 内容 |
| --- | --- |
| [需求文档](docs/需求文档.md) | 用户画像、场景、MVP / 加分项、验收标准 |
| [选题论证](docs/选题论证.md) | 为什么是鸿蒙：分布式取舍、系统级 AI 契合度、生态形态 |
| [技术实现说明](docs/技术实现说明.md) | 架构图、Agent 链路图、状态管理 |
| [测试与验证](docs/测试与验证.md) | 设备测试用例、截图、异常边界、复跑命令 |
| [发布准备](docs/发布准备.md) | 签名配置、上架文案、图标 / 截图、权限 / 隐私清单 |
| [答辩演示脚本](docs/演示脚本.md) / [答辩速查卡](docs/答辩速查卡.md) | 5 分钟主线与关键数字 |
| [课程命题与交付要求](docs/期末大作业-从需求到发布.md) | 题目、交付物清单、评分细则、红线与阅卷提示 |
| [答辩 PPT](docs/知跃AI答辩.pptx) / [PDF](docs/知跃AI答辩.pdf) | 演示材料 |

**支撑文档**

| 文档 | 内容 |
| --- | --- |
| [整改执行记录 2026-12-12](docs/整改执行记录_2026-12-12_v2.md) | 阶段检查点 / 幂等、启动屏障、快照恢复、RDB 方案、检索评测 |
| [整改执行记录 2026-12-11](docs/整改执行记录_2026-12-11.md) | P0 提交链、凭据安全、证据分层 |
| [数据存储与 RDB 演进方案](docs/数据存储与RDB演进方案.md) | 数据字典、容量基线、表结构与迁移回滚 |
| [算法验证证据分层](docs/算法验证证据分层.md) | L0–L3 证据等级与表述红线 |
| [安全与签名配置说明](docs/安全与签名配置说明.md) | 凭据扫描、交付包、换机复现 |
| [真人实验执行包](docs/真人实验执行包.md) | 招募、知情同意、测试脚本、数据导出与分析 |
| [项目诊断与升级方案](docs/项目诊断与升级方案.md) | 现状、断点、三层证据链、修订路线图 |
| [技术方案](docs/技术方案.md) / [六周路线图](docs/六周路线图.md) | 设计取舍与计划 |
| [v1.1.0 升级说明](docs/升级说明_2026-12-09.md) | 历史版本：482 题库 / 11 模块 / 服务卡片 / 导入题库 |
| [EF-BKT](docs/EF-BKT实验报告.md) / [EGS](docs/EGS实验报告.md) / [PF](docs/PF实验报告.md) / [调度对照](docs/实验报告.md) | 实验设计与结论 |

### 6.5 AI 使用说明

- **v1.2.0** 新增的 Agent 编排、运行时 LLM 配置、安全存储、AI 设置页、Agent 对话界面、相关测试脚本，以及 `docs/需求文档.md`、`docs/选题论证.md`、`docs/技术实现说明.md`、`docs/测试与验证.md`、`docs/发布准备.md`、演示材料和 PPT 修订，由 AI 编程助手辅助完成；
- 原有 BKT / EF-BKT / EGS / PF、题库、图谱、提交链、数据迁移与多数历史实验结果来自工程既有实现；
- 2026-12-24 的 build-profile 可复现修复、模型超时/预热、答辩预检、文档与 PPT 同步由 AI 编程助手辅助完成；提交者需复核关键代码与数字；
- 提交前请保留 AI 使用范围说明，并逐项复核关键代码，确保能解释 Agent 规划、工具白名单、LLM 配置、安全存储与本地降级；
- 工程 Git 历史从基线整理开始记录；更早的开发过程如果另有仓库，应合并保留原始记录，不要用补造的提交时间替代。

