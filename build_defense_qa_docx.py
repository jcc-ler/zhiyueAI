# -*- coding: utf-8 -*-
"""Build the polished ZhiYue AI defense Q&A Word document."""

from docx import Document
from docx.enum.table import WD_ALIGN_VERTICAL, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_TAB_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

FONT = "微软雅黑"
BLUE = RGBColor(0x1D, 0x4E, 0xD8)
ACCENT = "2563EB"
DARK = RGBColor(0x0F, 0x17, 0x2A)
BODY = RGBColor(0x1F, 0x29, 0x37)
GRAY = RGBColor(0x64, 0x74, 0x8B)
LIGHT_GRAY = RGBColor(0x94, 0xA3, 0xB8)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)
CONTENT_WIDTH = 16.2
OUTPUT = r"D:\zhiyueAI2_pro\知跃AI-答辩问题库.docx"


def clean(text):
    return "".join(line.strip() for line in text.strip().splitlines())


# ---------------------------------------------------------------------------
# Content
# ---------------------------------------------------------------------------

SECTIONS = []

SECTIONS.append({
    "title": "一、项目背景与目标",
    "intro": "评委通常先用 1—2 个问题确认“为什么做、为谁做、值不值得”。这一节不要先讲算法。",
    "questions": [
        {
            "id": "Q1",
            "priority": "必答",
            "rubric": "创新性 30% / 实用价值 10%",
            "title": "用一句话说清：你们解决什么问题，和普通刷题 App 有什么不同？",
            "focus": "能否用 30 秒讲清问题定义与价值；是否把“做了很多功能”讲成“解决了什么”。",
            "answer": clean("""
                目标用户是有四六级备考需求、手里有题但不知道先练什么的大学生。普通产品大多停在“告诉你该学哪个知识点”或“给你多少题”；我们补的是后半段：结合掌握度、前置关系和遗忘状态，排出今天这一轮 6 道题，每题给理由，练完用前后掌握度验证。当前载体有 482 题、11 个模块、12 个知识点，核心不是题库更大，而是“诊断—处方—执行—验证”的闭环。
            """),
        },
        {
            "id": "Q2",
            "priority": "高概率",
            "rubric": "实用价值 10% / 创新性 30%",
            "title": "“市面 App 只给知识点”有依据吗？你们和作业帮、猿辅导到底差在哪？",
            "focus": "市场判断是否扎实；是否清楚自己的竞争位置；会不会过度贬低对手。",
            "answer": clean("""
                “市面 App 只给知识点”是我们对典型刷题、背词产品的概括，不是严格的全行业结论；系统的竞品测评、市场份额和专利检索我们没有做，需补充。和作业帮、猿辅导这类产品比，对方在题库规模、师资和品牌上更强；我们不比“资源更多”，差异在“同样题目下按状态排题、解释理由、验证本轮效果”，以及端侧闭环。严格说，差异化主张成立，但不能说其他产品都做不到。
            """),
        },
        {
            "id": "Q3",
            "priority": "高概率",
            "rubric": "实用价值 10%",
            "title": "为什么先做四六级语法和词汇？为什么不是完整英语学习？",
            "focus": "目标用户和产品边界是否清楚；有没有“小切口、可验证”的意识。",
            "answer": clean("""
                先做四六级语法与词汇，是因为考点相对封闭，可以建成 12 个知识点的前置图，适合把“调度 + 验证”跑通；6 本词书、130 词、482 题先保证可练完。它是方法论的第一个落点，不是完整英语学习产品。迁移到考研、专升本、职业考证理论上只需换题库和知识目录，但这条迁移我们还没有实测，需补充。
            """),
        },
        {
            "id": "Q4",
            "priority": "高概率",
            "rubric": "完成度 20% / 实用价值 10%",
            "title": "你们怎么定义“项目成功”？目标量化了吗？",
            "focus": "目标是否可检验；是否分得清“能跑”“有效”“能上线”。",
            "answer": clean("""
                分三层。作品层要能装、能跑、能复现：安装包、18 页加 2 张卡片、482 题、97 项断言；算法层要证明在明确假设下策略有效：四组对照实验；学习层要证明学生真的更省时间、保持更好：这需要 L2 小样本和 L3 对照。前两层已做到可验证，第三层目前只有 L1 仿真、没有真实学生，因此不能宣称提分。当前目标是“可安装、可复跑、可讲清的竞赛作品”，不是“已上线的商业产品”。
            """),
        },
    ],
})

SECTIONS.append({
    "title": "二、方案设计",
    "intro": "先讲闭环，再讲分层；不要把 18 个页面逐个报一遍。",
    "questions": [
        {
            "id": "Q5",
            "priority": "必答",
            "rubric": "技术实现 25% / 完成度 20%",
            "title": "整体方案是什么？为什么一轮是 6 道题？“五步闭环”怎么落？",
            "focus": "系统思维；是否理解“6 题”背后的产品约束，而非只记一个数字。",
            "answer": clean("""
                五步：6 题冷启动诊断→生成今日处方→逐题作答并实时更新→收尾看前后掌握度→报告与复习。智能练习、语法专项、错题重做共用同一个 PracticePlan，区别只是题从哪来，所以答题、记录、错因只有一套流程；自由练习走同一套练习页和记录，但由用户决定模块。默认一轮 6 题、约 3 分钟，是为了碎片化完成和现场演示；6 题不是实验证明的最优值，题量对照还需补充。
            """),
        },
        {
            "id": "Q6",
            "priority": "高概率",
            "rubric": "技术实现 25%",
            "title": "四层架构怎么分？为什么强调“算法只管算，不管界面”？",
            "focus": "有没有真正的分层设计；算法可测试性从哪来。",
            "answer": clean("""
                界面层 18 页加 2 张卡片；业务层 16 个服务，负责出题、记录、测评、错题、导入、卡片同步；算法层是 BKT、EF-BKT、诊断、EGS、PF 和自检；数据层是知识目录、482 题、模块和词书。硬边界是算法只接收纯数据、返回纯数据、不碰 UI，所以能用 Node 直接加载工程里的真实 ArkTS 源码跑仿真，不需要靠手机复现。三条原则是：记录只存一份、答题走同一套流程、数据和界面分开，加词书不用改练习页。
            """),
        },
        {
            "id": "Q7",
            "priority": "高概率",
            "rubric": "技术实现 25% / 创新性 30%",
            "title": "12 个知识点和前置关系怎么来的？怎么证明它是对的？",
            "focus": "知识图谱的证据来源；是否知道“前置感知”的前提性。",
            "answer": clean("""
                当前 12 个知识点和前置边是配置在知识目录里的，不是从真实学习数据里学出来的；材料里未见专家评审或大规模学习曲线验证，来源与正确性需补充。我们能保证的是：题库全部挂到这 12 个点、导入题不能新增点、图谱布局和前置替换有断言覆盖。EGS“补前置”的收益依赖于“前置确实影响后续学习”这个前提；它在仿真里成立，真人仍需验证。
            """),
        },
        {
            "id": "Q8",
            "priority": "高概率",
            "rubric": "技术实现 25% / 创新性 30%",
            "title": "难度怎么自适应？推荐理由怎么保证不是“事后编的”？",
            "focus": "自适应机制；可解释性到底是真溯源还是文案包装。",
            "answer": clean("""
                难度先按掌握度区间粗分：低于 0.40 用难度 1，低于 0.65 用难度 2，否则用难度 3；EGS 再叠加前置就绪、曝光次数、离目标远近和难度偏离惩罚。每道题的推荐理由在排题时就写入处方，字段来自实际决策：缺口、补前置、难度、去重、复习、期望增益，不是练完让 LLM 事后写。局限是难度 1—3 为人工标注，不是实测 p 值或 IRT 标定，这一点需补充。
            """),
        },
        {
            "id": "Q9",
            "priority": "高概率",
            "rubric": "创新性 30% / 技术实现 25%",
            "title": "为什么必须做鸿蒙？端侧特性具体体现在哪？",
            "focus": "是否只是在鸿蒙上跑了一个普通 App；软硬件特性是否真的进入产品闭环。",
            "answer": clean("""
                体现在三件事：桌面服务卡片（2×2 今日、2×4 本周）把学习入口前移到系统桌面；CoreSpeechKit 端侧英文 TTS，发音不依赖网络；Preferences 和本地校验让核心学习数据、题库和校验尽量留在端侧。算法、校验、卡片快照都跑在 HarmonyOS 端侧，不是把 Android UI 换个壳。鸿蒙的 FormKit、端侧语音、端侧存储组合更贴合“轻入口、重端侧”的学习场景；跨平台和平板实测尚未完成，需补充。
            """),
        },
    ],
})

SECTIONS.append({
    "title": "三、关键实现",
    "intro": "这一节是技术分主战场：公式、约束、故障测试，至少讲透一个。",
    "questions": [
        {
            "id": "Q10",
            "priority": "必答",
            "rubric": "技术实现 25% / 创新性 30%",
            "title": "BKT 很成熟，你们的 EF-BKT 到底改了什么？公式和参数怎么解释？",
            "focus": "BKT 基础是否扎实；证据融合的符号、方向和边界是否讲得清。",
            "answer": clean("""
                标准 BKT 每次作答先按对错做贝叶斯更新，再按学习率转移；我们每个知识点单独配置先验、T/G/S，掌握度夹在 [0.01, 0.99]。EF-BKT 在贝叶斯后验和学习转移之间加一次对数几率修正：实际用时越慢，z 越大，修正项是负的，所以慢答会降低掌握几率；实现上为 logit P(L|答) = logit P(L|对错) − β·z(t) + η·(d−2)，其中 z = clamp(log2(实际/预期), −1, 1)，β = 0.7、η = 0.15，单次最多 ±1.2。β = 0.7 的含义是用时翻倍、掌握几率约 ×0.50；不用 1.5 是因为无信号或反向时付出的代价更大。中性证据严格退化为标准 BKT；β、η 来自仿真，真实数据校准需补充。
            """),
            "math": [
                "z(t) = clamp(log2(实际时长 ÷ 预期时长), −1, 1)",
                "shift = −β·z(t) + η·(d − 2)",
                "logit P(L | 作答) = logit P(L | 对错) + shift",
                "β = 0.7，η = 0.15；单次 |shift| ≤ 1.2。用时翻倍，掌握几率约 ×0.50。",
            ],
            "warning": "技术方案和 EF-BKT 报告里把 β 项写成 +βz；代码与产品行为使用 −βz（z 为实际/预期），否则慢答会反而加分。答辩前建议统一文档符号；若被问，按实现解释。",
        },
        {
            "id": "Q11",
            "priority": "必答",
            "rubric": "创新性 30% / 技术实现 25%",
            "title": "EGS 到底怎么“排题”？不是先按知识点分题量吗？",
            "focus": "是否理解期望收益、约束和边际递减；能否说清和配额启发式的区别。",
            "answer": clean("""
                配额启发式是先按 50%/30% 分题量；EGS 是逐题算期望收益：先由 BKT 算预测答对概率 p 以及答对/答错后的掌握度增量 Δ+/Δ−，得到 E[Δ] = pΔ+ + (1−p)Δ−；再叠加前置就绪、曝光衰减、目标接近奖励、难度偏离惩罚和复习紧迫度，同一知识点每多选一题按 0.82 递减。约束是单点 ≤4 题、复习 ≤2 题、同轮不重复、前置未达标不直接考并沿前置链递归补。仿真冷启动平均掌握度从 46.2% 升到 46.6%（+0.4pt），重复率从 21.2% 降到 12.0%，代价是目标达成率下降；这是 L1 仿真，不是真人效果。配额版本保留作对照。
            """),
        },
        {
            "id": "Q12",
            "priority": "高概率",
            "rubric": "技术实现 25%",
            "title": "新用户没有数据，6 道诊断题怎么选？怎么避免“掌握度不可信”？",
            "focus": "冷启动设计；是否理解信息量和置信度。",
            "answer": clean("""
                没有作答记录时，先验不能当诊断。6 道题按 p(1−p) 选知识点，p 越接近 0.5 信息量越大，再乘覆盖惩罚；已测过的点按 0.45/0.15 降权，避免 6 题都测一个点；难度按最近发展区匹配，排除已问题，种子固定可复现。结果直接写入 BKT 和事件流，首页、报告、图谱读同一份画像。练习次数少时用 confidence = 1 − 1/(attempts + 1) 在推荐里提示“置信度低”，不假装估计很准。
            """),
        },
        {
            "id": "Q13",
            "priority": "必答",
            "rubric": "技术实现 25%",
            "title": "答一道题时崩溃、重试，会不会重复计分或丢数据？",
            "focus": "系统一致性；有没有真正处理过故障，而不是只测正常路径。",
            "answer": clean("""
                一次作答不是直接改五六个地方。先把原始事件保存到本地，再按 BKT、曝光、错题、统计分阶段派生，每个阶段成功就写检查点；队列用 FIFO 保序，记录和记录级 lastEventId 做幂等，错题用墓碑标记防止旧“答对”删掉新“答错”；失败可恢复且不重复计分。自检覆盖 100 题、重放 3 次、阶段故障、并发、1000 条随机事件注入故障，当前 53/53。现在基于端侧 Preferences 加单写入锁，规模扩大要迁 RDB；多设备同步还没做。
            """),
        },
        {
            "id": "Q14",
            "priority": "高概率",
            "rubric": "技术实现 25% / 完成度 20%",
            "title": "老师粘贴 JSON 导入题库，坏题怎么防？会不会污染图谱？",
            "focus": "内容治理；校验、审核、回滚是否成体系。",
            "answer": clean("""
                导入不是信任粘贴内容：逐题校验知识点存在、题干/解析非空、恰好 4 个选项、答案下标 0—3、题干与内置题库和同包题目不重复，单包最多 200 题；导入题默认待审核，人工审核通过后才进练习池。写入走两阶段：写待生效区→回读校验→备份旧包→切换，可回滚；内容包还有版本、SHA-256 和发布者策略。自检覆盖示例通过、重复题和错误知识点拒绝、篡改与未签名拒绝。边界是只能挂在现有 12 个知识点上，不新增图谱；发布者公钥验签的真机接入还需补充。
            """),
        },
        {
            "id": "Q15",
            "priority": "高概率",
            "rubric": "创新性 30% / 技术实现 25%",
            "title": "你们的 AI 导师用了什么大模型？离线能用吗？怎么防瞎编？",
            "focus": "AI 是否真的进入系统；大模型的使用边界和可信性。",
            "answer": clean("""
                AI 不只是一个聊天框。导师先用关键词和图谱关联检索题库，回答最多带 3 条可核验依据，页面能展开原题和解析；检索不到就明确说没有依据。代码预留了 DeepSeek 的 OpenAI 兼容接口，但 API Key 默认为空，所以现场默认走本地检索式问答，不是生成式大模型；配置 Key 后才调用云端，LlmGuard 做限流、重试退避、长度上限和日志脱敏，失败按网络、超时、HTTP、格式分类回退。生成侧是模板生成加结构、语法、去重三层校验，坏题会被拒。云端是默认关闭的可选项；启用时会发送当前问题和检索片段，隐私说明需补充。
            """),
        },
    ],
})

SECTIONS.append({
    "title": "四、创新点",
    "intro": "BKT 是底座，创新要落在证据、决策、记忆三层和工程闭环。",
    "questions": [
        {
            "id": "Q16",
            "priority": "必答",
            "rubric": "创新性 30%",
            "title": "BKT 是现成模型，你们的真正创新是什么？",
            "focus": "能否区分“用了什么模型”和“系统做出了什么增量”；是否过度包装。",
            "answer": clean("""
                BKT 是成熟底座，不是我们的创新。增量有三层：证据层把对错、相对用时、难度放进同一对数几率更新，且无信号可退化；决策层做前置感知加期望收益的逐题排题，不是按知识点配额；记忆层做个性化半衰期和复习中心。外加可解释、可复现的工程闭环。严格说，“市面少见”目前没有系统竞品或专利检索支撑，需补充；我们不宣称模型首创。
            """),
        },
        {
            "id": "Q17",
            "priority": "高概率",
            "rubric": "创新性 30%",
            "title": "PPT 里“同一份数据用两次”具体指什么？是不是重复计数？",
            "focus": "是否理解事件流和状态复用；能否把概念说具体。",
            "answer": clean("""
                “同一份数据用两次”不是重复计数：一次作答先写一条事件，更新 BKT、证据、错题、曝光；随后同一份状态又被 EGS 用来算下一轮题单、被复习中心用来判断到期、被报告和卡片复用。一次采集、多处消费。背单词、语法和智能练习也写同一条学习事件流，所以报告不会出现两套口径。
            """),
        },
        {
            "id": "Q18",
            "priority": "高概率",
            "rubric": "创新性 30%",
            "title": "每条推荐都给理由，这是不是给推荐结果“补一句解释”？",
            "focus": "可解释性是否来自决策过程；是否知道其局限。",
            "answer": clean("""
                不是。推荐理由在排题时就写入 PracticePlan，字段是实际决策痕迹：缺口、前置替换、难度匹配、去重与间隔、期望增益；页面直接展开。这样学生能问“为什么是这道”，老师能审。它属于规则级可解释和数据溯源，不是因果解释；给出理由是否能提升学习效果，仍需真人实验，需补充。
            """),
        },
        {
            "id": "Q19",
            "priority": "高概率",
            "rubric": "创新性 30% / 完成度 20%",
            "title": "“可复现”为什么算产品能力？97 项自检能证明什么、不能证明什么？",
            "focus": "工程可信度；是否分得清自检和效果证据。",
            "answer": clean("""
                97 项是算法断言，覆盖手算 BKT、200 次极端更新不越界、EF 中性退化为 BKT、冷启动覆盖、EGS 约束、PF、生成校验、图谱和词书聚合等；脚本用 Node 加载工程真实源码，只替换 @kit 系统模块，固定种子，同输入同输出。当前包另有 53 项提交链、73 项数据管线、70 条检索评测。它们是内部 L0 一致性和回归证据，失败会阻断构建；不能替代第三方独立验证，更不能证明学习更有效，后者要 L2/L3 真人。
            """),
        },
        {
            "id": "Q20",
            "priority": "高概率",
            "rubric": "技术实现 25% / 创新性 30%",
            "title": "这算 AI 吗？为什么用 BKT，不用 IRT、DKT 或大模型？",
            "focus": "技术选型是否有依据；是否知道不同模型的代价。",
            "answer": clean("""
                选 BKT 是因为它在当前约束下性价比最高：参数少、单题即可更新、掌握度可解释、能端侧离线运行、冷启动可用。IRT 需要较大的题目样本做参数标定，DKT 需要大量作答序列和推理框架，LLM 不能稳定保证前置约束、可复现和离线。我们不是否定它们，后续可以把 DKT、LLM 作为增强；当前没有在真实数据上做模型对比，需补充。这里的“AI”更准确说是自适应学习算法加可选的生成式增强。
            """),
        },
    ],
})

SECTIONS.append({
    "title": "五、难点与解决过程",
    "intro": "不要答“没遇到什么大问题”；讲一个真实的症状—原因—方案—验证。",
    "questions": [
        {
            "id": "Q21",
            "priority": "必答",
            "rubric": "技术实现 25%",
            "title": "你们遇到的最大技术难点是什么？怎么解决的？",
            "focus": "是否真的做过工程；能否讲清“症状—原因—方案—验证”。",
            "answer": clean("""
                最大的难点是让一次作答在 BKT、错题本、曝光、统计这些派生状态之间保持一致，不只是公式。早期会出现“BKT 成功但错题本失败”、同一事件重放造成二次计分、旧“答对”把新“答错”删掉。我们改成原始事件先保存、分阶段写检查点、FIFO 队列、记录和记录级幂等、错题墓碑标记，最后用 1000 条随机事件加故障注入验证状态和顺序重放完全一致。
            """),
        },
        {
            "id": "Q22",
            "priority": "高概率",
            "rubric": "技术实现 25%",
            "title": "掌握度会不会一题打穿、出现 0% 或 100%？",
            "focus": "概率模型的稳定性；是否有边界意识。",
            "answer": clean("""
                掌握度是估计值，我们做了四道约束：每个知识点单独先验和参数；保持在 [0.01, 0.99]；EF 单次最多修正 ±1.2 对数几率；跳过不更新，证据不足用 confidence 提示。自检覆盖 200 次极端证据不出现 NaN 或越界、中性证据退化成标准 BKT。上下限和 β 等仍是工程先验，真实数据校准需补充，我们不把它当事实。
            """),
        },
        {
            "id": "Q23",
            "priority": "必答",
            "rubric": "创新性 30% / 完成度 20%",
            "title": "模拟实验不是自证吗？负结果是怎么回事？",
            "focus": "是否懂证据等级；是否诚实；能否解释“为什么负结果反而增加可信度”。",
            "answer": clean("""
                我们自己先分层：L0 断言只证明公式和边界；L1 仿真是合成学习者，只能证明在假设下策略占优；L2 小样本、L3 对照才算真人。EF-BKT 做了正、无、反向三场景，反向时 Brier 会变差 0.0064，说明模型确实在使用时长信号；调度里前置感知在宽松场景本方案比随机低 1.4pt、严格场景高 1.6pt，宽松场景输在覆盖率，我们把负结果保留。因此对外只说“仿真显示……”，不说“真人提分”。
            """),
        },
        {
            "id": "Q24",
            "priority": "高概率",
            "rubric": "技术实现 25% / 创新性 30%",
            "title": "项目过程中有没有试错或推翻重来的地方？",
            "focus": "是否有真实的迭代过程，而不是一次性堆功能。",
            "answer": clean("""
                有两次关键调整。第一，最早用配额分题量，容易把题堆给第一名，后来改成 EGS 逐题算边际收益，配额保留作对照。第二，答题提交链最初只有失败队列，阶段成功但检查点没保存就会重放，后来加了阶段检查点、FIFO、记录和记录级幂等，并把 1000 条故障注入变成回归测试。另外 PF 的个性化半衰期估计误差反而变大，我们就把它的价值定位成“复习时机决策收益”，而不是“估得更准”。
            """),
        },
    ],
})

SECTIONS.append({
    "title": "六、成果验证",
    "intro": "所有数字都要带证据等级；自检通过不等于学习有效。",
    "questions": [
        {
            "id": "Q25",
            "priority": "必答",
            "rubric": "完成度 20%",
            "title": "到底跑了多少测试？能证明什么？",
            "focus": "测试是否真实、是否可复现；能否区分“自检通过”和“学习有效”。",
            "answer": clean("""
                最终包内复跑：算法 97/97；答题提交链 53/53；数据迁移、内容包、目标、检索等数据管线 73/73；知识检索评测 70/70，Top-3 召回 100%。这些脚本加载真实 ArkTS 源码、固定种子，覆盖幂等、故障注入、迁移、坏包、检索依据，失败会阻断构建。它们证明实现一致、可复现、坏数据进不来，属于 L0/L1，不能替代真人 L2/L3。
            """),
        },
        {
            "id": "Q26",
            "priority": "必答",
            "rubric": "创新性 30% / 完成度 20%",
            "title": "四组实验分别说明什么？你们的数字怎么读？",
            "focus": "能否把实验结果讲成因果链；是否会把“仿真”说成“真人”。",
            "answer": clean("""
                四组实验分别回答四个问题：EF-BKT 验证多一路证据是否预测更准，正信号 Brier 下降 3.2%、无信号几乎不变、反向变差；EGS 验证逐题期望收益是否比配额好，冷启动平均掌握度 +0.4pt、重复率从 21.2% 降到 12.0%，代价是目标达成率下降；PF 验证个性化复习时机值不值，最终掌握度 +3.2pt 但复习量 +6.6%，半衰期估计本身还更不准；调度验证前置感知什么时候有用，宽松 −1.4pt、严格 +1.6pt，是条件性收益。四组全是 L1 仿真，不能写成真人效果。
            """),
        },
        {
            "id": "Q27",
            "priority": "高概率",
            "rubric": "创新性 30%",
            "title": "Brier 只降 3.2%，这个创新有意义吗？β 为什么取 0.7 而不是 1.5？",
            "focus": "是否理解效应量和风险取舍；有没有为了指标好看而调参。",
            "answer": clean("""
                0.1214→0.1175 是 Brier 绝对降 0.0039、相对降 3.2%，不是“正确率提高 3.2%”；95% 区间不含 0，说明在固定仿真设置下稳定，但效应量本身不大。β = 0.7 不是正信号下最优的 1.5，是风险选择：无信号时几乎不增加成本，反向时的代价约为 1.5 的三分之一。拿到真人数据后应按知识点重新拟合，而不是继续凭经验设定。
            """),
        },
        {
            "id": "Q28",
            "priority": "必答",
            "rubric": "完成度 20%",
            "title": "PPT 说“不是 demo”，实际做到什么程度？真机测过吗？",
            "focus": "是否分得清“可运行作品”和“已上线产品”；是否敢于承认验收缺口。",
            "answer": clean("""
                它不是只会跑一段流程的 demo：有可构建、可签名的安装包，18 页加 2 张服务卡片、482 题、可复跑自检，主流程在 Mate 90 Pro 模拟器、HarmonyOS 7.0/API 26 上逐页走过。但真机完整走查、平板和横屏、部分新增页面截图、TTS 个别模拟器无声还没补齐，所以我不说“生产可用”或“真机验证完成”。上线还需要真人数据、内容审核和隐私合规；当前定位是可安装、可复跑、可讲清的竞赛作品。
            """),
        },
    ],
})

SECTIONS.append({
    "title": "七、不足与改进",
    "intro": "主动承认短板，再给出优先级和下一步，比硬撑更容易得分。",
    "questions": [
        {
            "id": "Q29",
            "priority": "必答",
            "rubric": "完成度 20% / 实用价值 10%",
            "title": "如果只能说一个最大短板，是什么？",
            "focus": "自我认知；会不会把仿真当真实效果。",
            "answer": clean("""
                最大短板是学习效果证据只到 L1，还没有真实学生。其次是题库规模、难度标注、β/η/半衰期等参数大多来自仿真或人工先验，真机与平板验收不完整，Preferences 在数据变大时要迁 RDB。这些我们主动公开，所以不承诺“用了就提分”。
            """),
        },
        {
            "id": "Q30",
            "priority": "高概率",
            "rubric": "技术实现 25% / 完成度 20%",
            "title": "如果再多一个月，你们优先做什么？",
            "focus": "路线是否具体；能否区分“值得做的”和“容易做的”。",
            "answer": clean("""
                先补真人证据：先做 5—10 人可用性试验，再做每组至少 30 人的 A/B/C 对照；同时用真实数据校准 β、η、难度 p 值和复习半衰期。产品上补“重新测评”入口，现在只能靠清除学习数据重置；按 CET-4 词频扩题并人工审核。工程上后续再迁 RDB、支持多设备同步。比赛周期内优先前两项，不先堆功能。
            """),
        },
        {
            "id": "Q31",
            "priority": "中概率",
            "rubric": "实用价值 10%",
            "title": "实用价值怎么成立？谁愿意为它付费？",
            "focus": "是否理解用户价值和商业闭环；会不会夸大市场。",
            "answer": clean("""
                价值主张是“同样半小时，练更该练的题”，老师能看到学生是前置没会还是粗心，方法论可迁移到考研、职考。但材料里没有市场规模、付费意愿、学校采购数据，需补充；短期更像面向学生的工具加面向教师、机构的题库服务，不是完整商业产品。变现前应先有真实效果证据。
            """),
        },
    ],
})

SECTIONS.append({
    "title": "八、评分标准对应与展示答辩",
    "intro": "回答要主动贴回评分表；演示只证明主线，不追求功能全覆盖。",
    "questions": [
        {
            "id": "Q32",
            "priority": "必答",
            "rubric": "展示答辩 15%",
            "title": "如果只有 30 秒让评委记住你们，怎么说？",
            "focus": "能否把技术点压缩成一句有记忆点的话。",
            "answer": clean("""
                先用一句话：“别家告诉你该学什么，我们告诉你今天这 6 道题、为什么是这 6 道、做完到底会不会。”再用闭环图收束，最后三个数：97/97、Brier −3.2%（L1 仿真）、四组对照；末尾主动补一句“真人效果在下一步”。目标是让评委记住“可执行、可解释、可验证”，而不是记住某个模型名字。
            """),
        },
        {
            "id": "Q33",
            "priority": "高概率",
            "rubric": "展示答辩 15%",
            "title": "30 秒现场演示走哪条路径？为什么不把所有功能都翻一遍？",
            "focus": "演示是否服务主线；时间控制；是否知道该藏什么。",
            "answer": clean("""
                演示前用演示账号提前完成 6 题冷启动诊断，现场从首页“开始”走：答 2 题→展开“为什么这样排题”和掌握度变化→打开 AI 导师问“我的错题怎么办”。只演这一条，是因为它同时覆盖诊断/处方、逐题理由、实时 BKT、可核验 AI 四个得分点；不全功能翻页，也不现场从零诊断。页面显示一轮约 3 分钟，30 秒演示只取主干，不强行答完 6 题。
            """),
        },
        {
            "id": "Q34",
            "priority": "高概率",
            "rubric": "展示答辩 15% / 完成度 20%",
            "title": "模拟器、网络或 TTS 坏了怎么办？",
            "focus": "现场风险预案；是否依赖单点。",
            "answer": clean("""
                三步兜底：设备异常先播提前录好的 30 秒静音录屏，材料里没有确认是否已经录好，需补充；还不行，用第 5 页五张实拍讲完闭环；最后投影跑算法自检，用 97/97 和控制台输出兜底。原则是不在现场修设备、不依赖网络和 TTS；如果 TTS 无声，就说明它是端侧能力之一，文字学习与算法不受影响。
            """),
        },
        {
            "id": "Q35",
            "priority": "必答",
            "rubric": "创新性 30% / 技术实现 25%",
            "title": "按评分表，凭什么给你们高分？特别是怎么和“大模型队”比？",
            "focus": "能否把材料翻译成评分语言；是否过度包装。",
            "answer": clean("""
                五项都有对应：创新用 EF/EGS/PF 与负结果，技术用分层、一致性和故障注入，完成度用可安装包与可复跑自检，答辩用 30 秒闭环，价值用少刷题和教师可解释。和大模型队比，我们比的不是模型规模，而是约束下的决策、端侧闭环和验证证据；也不会把仿真说成真人效果。
            """),
        },
    ],
})


SCORING_ROWS = [
    (
        "创新性",
        "30%",
        "EF-BKT 证据融合；EGS 期望收益 + 前置链；PF 个性化遗忘；推荐理由可追溯；负结果和敏感性公开",
        "Q10、Q11、Q16—Q20、Q27",
    ),
    (
        "技术实现",
        "25%",
        "四层分工；算法不依赖 UI；事件链幂等、恢复、1000 条故障注入；内容包校验、审核、回滚；端侧实现",
        "Q5—Q9、Q12—Q15、Q21、Q22",
    ),
    (
        "完成度",
        "20%",
        "可构建 HAP；18 页 + 2 张服务卡片；482 题/11 模块；97 项算法断言；一命令复跑；模拟器走查",
        "Q24、Q25、Q28",
    ),
    (
        "展示答辩",
        "15%",
        "3 分钟主线；30 秒闭环演示；故障兜底；回答贴回评分项",
        "Q32—Q34",
    ),
    (
        "实用价值",
        "10%",
        "少刷题、可解释；教师定位“前置没会”还是“粗心”；方法论可迁移；市场与付费证据待补",
        "Q1—Q4、Q31",
    ),
]

EVIDENCE_ROWS = [
    ("L0", "固定输入 / 断言", "公式、边界、幂等、可复现", "学习效果"),
    ("L1", "离线仿真 / 合成学习者", "假设下策略占优、参数敏感性", "真人学习效果、满意度"),
    ("L2", "小样本可用性试验", "流程能走通、数据能采到、指标能算", "效果显著性"),
    ("L3", "真实用户对照", "组间差异及置信区间", "超出样本范围的推广"),
]

MAP_ROWS = [
    ("一、项目背景与目标", "Q1—Q4"),
    ("二、方案设计", "Q5—Q9"),
    ("三、关键实现", "Q10—Q15"),
    ("四、创新点", "Q16—Q20"),
    ("五、难点与解决过程", "Q21—Q24"),
    ("六、成果验证", "Q25—Q28"),
    ("七、不足与改进", "Q29—Q31"),
    ("八、评分标准对应与展示答辩", "Q32—Q35"),
    ("附：赛前必须核对的 7 个口径", "—"),
]

APPENDIX_ITEMS = [
    (
        "调度实验数字有版本差异",
        "演示文稿“四处对比”页写的是方案相对随机 −1.4pt（宽松）/ +1.6pt（严格）；我在最终包里复跑调度实验脚本，输出是 +6.6pt / +7.8pt，覆盖率还显示“x/6”（知识目录实际是 12 个点），与 PPT 明显不一致。答辩前请确认脚本、报告、PPT 哪个是最终口径；未统一前，建议只讲“前置感知是条件性收益，宽松场景会输在覆盖率”，先不要报这两个具体数字。",
        "以现场要用的演示文稿为准，先核实脚本版本；未统一前只讲定性结论。",
    ),
    (
        "测试数",
        "演示文稿写“26 个单测用例”；当前包复跑是 97 项算法断言 + 53 项提交链 + 73 项数据管线 + 70 条检索评测，材料里没有找到 26 项的对应清单。",
        "现场按最终包口径回答；赛前更新 PPT，或补充 26 项的原始清单。",
    ),
    (
        "安装包大小",
        "PPT 写 2.9MB；包内 unsigned HAP 是 2,838,228 字节，最后构建日志中的 signed HAP 是 2,512,920 字节。",
        "以现场携带的最终 HAP 文件属性为准，赛前统一为一个数字。",
    ),
    (
        "真机与新增页面",
        "材料明确主流程在模拟器；自由练习、我的题库、服务卡片的真机截图，平板/横屏实测，发布者公钥验签的真机接入还没完成。",
        "可用“可安装、可复跑”来表述；不要用“真机全量验证”或“已上线”。",
    ),
    (
        "“数据不出设备”要加限定",
        "核心学习数据和题库默认端侧，AI Key 默认空；但配置云端 LLM 后，AI 导师和长难句会发送当前问题与检索片段。",
        "对外说“默认端侧、核心数据端侧，云端模型可选”，并补隐私说明。",
    ),
    (
        "AI 导师的口径",
        "默认无 Key 时是本地检索式问答，不是生成式大模型；配置后才是云端模型。演示文稿里“AI 导师离线问答”容易被理解成离线大模型。",
        "统一表述为“离线检索式问答，可选云端增强”。",
    ),
    (
        "10 分钟与 3 分钟",
        "PPT 用“给定 10 分钟”定义问题，产品默认一轮 6 题约 3 分钟；材料没有 10 分钟模式的对照实测。",
        "把 10 分钟说成设计窗口，不是已验形态；10 分钟模式实验需补充。",
    ),
]


# ---------------------------------------------------------------------------
# Low-level docx helpers
# ---------------------------------------------------------------------------

def set_run_font(run, size=None, bold=None, color=None, italic=None, name=FONT):
    run.font.name = name
    run._element.get_or_add_rPr().rFonts.set(qn("w:eastAsia"), name)
    if size is not None:
        run.font.size = Pt(size)
    if bold is not None:
        run.bold = bold
    if color is not None:
        run.font.color.rgb = color
    if italic is not None:
        run.italic = italic


def add_text_runs(paragraph, text, size=10.5, color=BODY, bold=False, italic=False):
    """Add text, visually highlighting the phrase '需补充'."""
    parts = text.split("需补充")
    for index, part in enumerate(parts):
        if part:
            run = paragraph.add_run(part)
            set_run_font(run, size=size, bold=bold, color=color, italic=italic)
        if index < len(parts) - 1:
            run = paragraph.add_run("需补充")
            set_run_font(run, size=size, bold=True, color=RGBColor(0x92, 0x40, 0x0E), italic=False)


def set_paragraph_border(paragraph, color="D9E2F3", size=8, edge="bottom", space=4):
    p_pr = paragraph._p.get_or_add_pPr()
    borders = p_pr.find(qn("w:pBdr"))
    if borders is None:
        borders = OxmlElement("w:pBdr")
        p_pr.append(borders)
    element = borders.find(qn("w:" + edge))
    if element is None:
        element = OxmlElement("w:" + edge)
        borders.append(element)
    element.set(qn("w:val"), "single")
    element.set(qn("w:sz"), str(size))
    element.set(qn("w:space"), str(space))
    element.set(qn("w:color"), color)


def shade_cell(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    for old in tc_pr.findall(qn("w:shd")):
        tc_pr.remove(old)
    shd = OxmlElement("w:shd")
    shd.set(qn("w:fill"), fill)
    tc_pr.append(shd)


def set_table_borders(table, color="D9E2F3", size=4, none=False):
    tbl_pr = table._tbl.tblPr
    existing = tbl_pr.find(qn("w:tblBorders"))
    if existing is not None:
        tbl_pr.remove(existing)
    borders = OxmlElement("w:tblBorders")
    for edge in ("top", "left", "bottom", "right", "insideH", "insideV"):
        element = OxmlElement("w:" + edge)
        if none:
            element.set(qn("w:val"), "nil")
        else:
            element.set(qn("w:val"), "single")
            element.set(qn("w:sz"), str(size))
            element.set(qn("w:space"), "0")
            element.set(qn("w:color"), color)
        borders.append(element)
    tbl_pr.append(borders)


def set_table_layout(table, widths, margins=(60, 80, 60, 80)):
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    try:
        table.style = "Table Normal"
    except KeyError:
        pass
    table.autofit = False
    table.allow_autofit = False
    tbl_pr = table._tbl.tblPr
    existing_layout = tbl_pr.find(qn("w:tblLayout"))
    if existing_layout is not None:
        tbl_pr.remove(existing_layout)
    layout = OxmlElement("w:tblLayout")
    layout.set(qn("w:type"), "fixed")
    tbl_pr.append(layout)
    for old in tbl_pr.findall(qn("w:tblCellMar")):
        tbl_pr.remove(old)
    margins_el = OxmlElement("w:tblCellMar")
    for edge, value in zip(("top", "left", "bottom", "right"), margins):
        element = OxmlElement("w:" + edge)
        element.set(qn("w:w"), str(value))
        element.set(qn("w:type"), "dxa")
        margins_el.append(element)
    tbl_pr.append(margins_el)
    for index, width in enumerate(widths):
        table.columns[index].width = Cm(width)
    for row in table.rows:
        for index, width in enumerate(widths):
            row.cells[index].width = Cm(width)


def set_cell_content(cell, text, size=8.5, bold=False, color=DARK, center=False):
    cell.text = ""
    cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
    paragraph = cell.paragraphs[0]
    paragraph.paragraph_format.space_before = Pt(0)
    paragraph.paragraph_format.space_after = Pt(0)
    paragraph.paragraph_format.line_spacing = 1.12
    paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER if center else WD_ALIGN_PARAGRAPH.LEFT
    add_text_runs(paragraph, str(text), size=size, color=color, bold=bold)


def mark_header_row(table):
    tr_pr = table.rows[0]._tr.get_or_add_trPr()
    header = OxmlElement("w:tblHeader")
    header.set(qn("w:val"), "true")
    tr_pr.append(header)


def prevent_row_split(row):
    tr_pr = row._tr.get_or_add_trPr()
    no_split = OxmlElement("w:cantSplit")
    no_split.set(qn("w:val"), "true")
    tr_pr.append(no_split)


def add_caption(paragraph_text):
    paragraph = document.add_paragraph()
    paragraph.paragraph_format.space_before = Pt(8)
    paragraph.paragraph_format.space_after = Pt(3)
    paragraph.paragraph_format.keep_with_next = True
    run = paragraph.add_run(paragraph_text)
    set_run_font(run, size=8.5, bold=True, color=GRAY)


def add_spacer(height=2):
    paragraph = document.add_paragraph()
    paragraph.paragraph_format.space_before = Pt(0)
    paragraph.paragraph_format.space_after = Pt(0)
    paragraph.paragraph_format.line_spacing = Pt(height)
    return paragraph


def add_data_table(headers, rows, widths, center_cols=(), first_col_bold=False, font_size=8.5):
    table = document.add_table(rows=1, cols=len(headers))
    set_table_layout(table, widths)
    set_table_borders(table, color="D9E2F3", size=4)
    mark_header_row(table)
    for index, header in enumerate(headers):
        cell = table.rows[0].cells[index]
        shade_cell(cell, ACCENT)
        set_cell_content(cell, header, size=font_size, bold=True, color=WHITE, center=True)
    for row_index, row_data in enumerate(rows):
        row = table.add_row()
        prevent_row_split(row)
        for col_index, value in enumerate(row_data):
            cell = row.cells[col_index]
            if row_index % 2 == 1:
                shade_cell(cell, "F8FAFF")
            bold = first_col_bold and col_index == 0
            set_cell_content(
                cell,
                value,
                size=font_size,
                bold=bold,
                color=DARK,
                center=col_index in center_cols,
            )
    add_spacer(2)
    return table


def add_callout(title, lines, fill="F1F5FF", bar=ACCENT, title_color=BLUE):
    table = document.add_table(rows=1, cols=1)
    set_table_layout(table, [CONTENT_WIDTH], margins=(100, 180, 100, 140))
    set_table_borders(table, none=True)
    cell = table.cell(0, 0)
    shade_cell(cell, fill)
    # Only a left accent border; the other three sides stay unboxed.
    tc_pr = cell._tc.get_or_add_tcPr()
    tc_borders = OxmlElement("w:tcBorders")
    for edge in ("top", "left", "bottom", "right"):
        element = OxmlElement("w:" + edge)
        if edge == "left":
            element.set(qn("w:val"), "single")
            element.set(qn("w:sz"), "24")
            element.set(qn("w:space"), "0")
            element.set(qn("w:color"), bar)
        else:
            element.set(qn("w:val"), "nil")
        tc_borders.append(element)
    tc_pr.append(tc_borders)
    prevent_row_split(table.rows[0])

    first = cell.paragraphs[0]
    first.paragraph_format.space_before = Pt(0)
    first.paragraph_format.space_after = Pt(2)
    first.paragraph_format.line_spacing = 1.1
    run = first.add_run(title)
    set_run_font(run, size=9.5, bold=True, color=title_color)

    for line in lines:
        paragraph = cell.add_paragraph()
        paragraph.paragraph_format.space_before = Pt(0)
        paragraph.paragraph_format.space_after = Pt(0)
        paragraph.paragraph_format.line_spacing = 1.25
        add_text_runs(paragraph, line, size=9.5, color=BODY)

    add_spacer(2)
    return table


def add_page_number_field(paragraph, field_code):
    run = paragraph.add_run()
    set_run_font(run, size=8.5, color=GRAY)
    begin = OxmlElement("w:fldChar")
    begin.set(qn("w:fldCharType"), "begin")
    run._r.append(begin)
    run = paragraph.add_run()
    set_run_font(run, size=8.5, color=GRAY)
    instr = OxmlElement("w:instrText")
    instr.set(qn("xml:space"), "preserve")
    instr.text = " " + field_code + " "
    run._r.append(instr)
    run = paragraph.add_run()
    set_run_font(run, size=8.5, color=GRAY)
    separate = OxmlElement("w:fldChar")
    separate.set(qn("w:fldCharType"), "separate")
    run._r.append(separate)
    run = paragraph.add_run("1")
    set_run_font(run, size=8.5, color=GRAY)
    run = paragraph.add_run()
    set_run_font(run, size=8.5, color=GRAY)
    end = OxmlElement("w:fldChar")
    end.set(qn("w:fldCharType"), "end")
    run._r.append(end)


def add_badge(paragraph, text, kind):
    palette = {
        "必答": ("FEE2E2", "B91C1C"),
        "高概率": ("DBEAFE", "1D4ED8"),
        "中概率": ("E5E7EB", "4B5563"),
    }
    fill, color = palette.get(kind, ("E5E7EB", "4B5563"))
    run = paragraph.add_run(" " + text + " ")
    set_run_font(run, size=8.5, bold=True, color=RGBColor.from_string(color))
    r_pr = run._element.get_or_add_rPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:fill"), fill)
    r_pr.append(shd)


def add_section_heading(title, intro, page_break=True):
    paragraph = document.add_paragraph(style="Heading 1")
    paragraph.paragraph_format.page_break_before = page_break
    paragraph.paragraph_format.space_before = Pt(0 if page_break else 18)
    paragraph.paragraph_format.space_after = Pt(6)
    run = paragraph.add_run(title)
    set_run_font(run, size=17, bold=True, color=RGBColor(0x1E, 0x3A, 0x8A))
    set_paragraph_border(paragraph, color="BFDBFE", size=12, edge="bottom", space=5)
    intro_paragraph = document.add_paragraph()
    intro_paragraph.paragraph_format.space_before = Pt(0)
    intro_paragraph.paragraph_format.space_after = Pt(5)
    intro_paragraph.paragraph_format.keep_with_next = True
    run = intro_paragraph.add_run(intro)
    set_run_font(run, size=9.5, italic=True, color=GRAY)


def add_question(question):
    paragraph = document.add_paragraph(style="Heading 3")
    paragraph.paragraph_format.space_before = Pt(12)
    paragraph.paragraph_format.space_after = Pt(2)
    paragraph.paragraph_format.keep_with_next = True
    prefix = paragraph.add_run(question["id"])
    set_run_font(prefix, size=11.5, bold=True, color=BLUE)
    rest = paragraph.add_run("｜" + question["title"])
    set_run_font(rest, size=11.5, bold=True, color=DARK)

    meta = document.add_paragraph()
    meta.paragraph_format.space_before = Pt(0)
    meta.paragraph_format.space_after = Pt(3)
    meta.paragraph_format.keep_with_next = True
    meta.paragraph_format.line_spacing = 1.0
    add_badge(meta, question["priority"], question["priority"])
    rubric = meta.add_run("   " + question["rubric"])
    set_run_font(rubric, size=8.5, color=GRAY)

    focus = document.add_paragraph()
    focus.paragraph_format.space_before = Pt(0)
    focus.paragraph_format.space_after = Pt(1)
    focus.paragraph_format.keep_with_next = True
    label = focus.add_run("考察点  ")
    set_run_font(label, size=9.5, bold=True, color=BLUE)
    add_text_runs(focus, question["focus"], size=10, color=RGBColor(0x47, 0x55, 0x69))

    answer = document.add_paragraph()
    answer.paragraph_format.space_before = Pt(0)
    answer.paragraph_format.space_after = Pt(4)
    answer.paragraph_format.line_spacing = 1.34
    answer.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
    answer.paragraph_format.widow_control = True
    label = answer.add_run("参考回答  ")
    set_run_font(label, size=9.5, bold=True, color=BLUE)
    add_text_runs(answer, question["answer"], size=10.3, color=BODY)

    if question.get("math"):
        add_callout("Q10｜实现公式（以代码为准）", question["math"])
    if question.get("warning"):
        add_callout(
            "答辩提醒：文档公式符号需统一",
            [question["warning"]],
            fill="FFF7ED",
            bar="D97706",
            title_color=RGBColor(0x9A, 0x34, 0x12),
        )


# ---------------------------------------------------------------------------
# Document setup
# ---------------------------------------------------------------------------

document = Document()
section = document.sections[0]
section.page_width = Cm(21.0)
section.page_height = Cm(29.7)
section.top_margin = Cm(2.2)
section.bottom_margin = Cm(2.0)
section.left_margin = Cm(2.4)
section.right_margin = Cm(2.4)
section.header_distance = Cm(1.1)
section.footer_distance = Cm(1.0)
section.different_first_page_header_footer = True

styles = document.styles
normal = styles["Normal"]
normal.font.name = FONT
normal.font.size = Pt(10.5)
normal.font.color.rgb = BODY
normal.paragraph_format.line_spacing = 1.3
normal.paragraph_format.space_after = Pt(3)
normal.element.rPr.rFonts.set(qn("w:eastAsia"), FONT)

for style_name, size, color, before, after in (
    ("Heading 1", 17, RGBColor(0x1E, 0x3A, 0x8A), 0, 6),
    ("Heading 2", 12.5, RGBColor(0x1E, 0x3A, 0x8A), 12, 4),
    ("Heading 3", 11.5, DARK, 12, 2),
):
    style = styles[style_name]
    style.font.name = FONT
    style.font.size = Pt(size)
    style.font.bold = True
    style.font.color.rgb = color
    style.paragraph_format.space_before = Pt(before)
    style.paragraph_format.space_after = Pt(after)
    style.paragraph_format.keep_with_next = True
    style.element.rPr.rFonts.set(qn("w:eastAsia"), FONT)

# Document metadata
document.core_properties.title = "知跃 AI 答辩问题库"
document.core_properties.subject = "按评分标准与考察点整理的模拟评委问答"
document.core_properties.author = "一闪一闪亮晶晶"
document.core_properties.last_modified_by = "一闪一闪亮晶晶"
document.core_properties.keywords = "知跃AI, 答辩, 问题库, EF-BKT, EGS, 鸿蒙"
document.core_properties.comments = "内部备赛材料；依据 15 页演示文稿及随附项目包整理。"

# Header / footer (not on cover)
header = section.header
header_paragraph = header.paragraphs[0]
header_paragraph.style = styles["Normal"]
header_paragraph.paragraph_format.space_after = Pt(0)
header_paragraph.paragraph_format.tab_stops.add_tab_stop(Cm(CONTENT_WIDTH), WD_TAB_ALIGNMENT.RIGHT)
header_run = header_paragraph.add_run("■  ")
set_run_font(header_run, size=7, bold=True, color=BLUE)
header_run = header_paragraph.add_run("知跃 AI｜答辩问题库")
set_run_font(header_run, size=8.5, bold=True, color=GRAY)
header_run = header_paragraph.add_run("\t内部备赛材料")
set_run_font(header_run, size=8.5, color=LIGHT_GRAY)
set_paragraph_border(header_paragraph, color="E2E8F0", size=4, edge="bottom", space=2)

footer = section.footer
footer_paragraph = footer.paragraphs[0]
footer_paragraph.style = styles["Normal"]
footer_paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
footer_paragraph.paragraph_format.space_before = Pt(0)
set_paragraph_border(footer_paragraph, color="E2E8F0", size=4, edge="top", space=2)
run = footer_paragraph.add_run("第 ")
set_run_font(run, size=8.5, color=GRAY)
add_page_number_field(footer_paragraph, "PAGE")
run = footer_paragraph.add_run(" 页 / 共 ")
set_run_font(run, size=8.5, color=GRAY)
add_page_number_field(footer_paragraph, "NUMPAGES")
run = footer_paragraph.add_run(" 页")
set_run_font(run, size=8.5, color=GRAY)

# Ensure Word refreshes PAGE/NUMPAGES fields when opening.
settings = document.settings.element
update_fields = OxmlElement("w:updateFields")
update_fields.set(qn("w:val"), "true")
settings.append(update_fields)


# ---------------------------------------------------------------------------
# Cover
# ---------------------------------------------------------------------------

cover_top = document.add_paragraph()
cover_top.paragraph_format.space_before = Pt(42)
cover_top.paragraph_format.space_after = Pt(18)
run = cover_top.add_run("ZHIYUE AI  /  DEFENSE PREP")
set_run_font(run, size=9.5, bold=True, color=RGBColor(0x60, 0xA5, 0xFA))

cover_project = document.add_paragraph()
cover_project.paragraph_format.space_before = Pt(0)
cover_project.paragraph_format.space_after = Pt(0)
run = cover_project.add_run("知跃 AI")
set_run_font(run, size=27, bold=True, color=BLUE)

cover_title = document.add_paragraph()
cover_title.paragraph_format.space_before = Pt(2)
cover_title.paragraph_format.space_after = Pt(14)
run = cover_title.add_run("答辩问题库")
set_run_font(run, size=38, bold=True, color=DARK)

cover_subtitle = document.add_paragraph()
cover_subtitle.paragraph_format.space_before = Pt(0)
cover_subtitle.paragraph_format.space_after = Pt(18)
run = cover_subtitle.add_run("按评分标准 × 考察点的模拟评委问答")
set_run_font(run, size=15, bold=True, color=RGBColor(0x33, 0x41, 0x55))
run = cover_subtitle.add_run("　｜　英语针对性练习 · 每一道题都有理由")
set_run_font(run, size=10.5, color=GRAY)

cover_line = document.add_paragraph()
cover_line.paragraph_format.space_before = Pt(0)
cover_line.paragraph_format.space_after = Pt(18)
cover_line.paragraph_format.line_spacing = Pt(2)
set_paragraph_border(cover_line, color=ACCENT, size=18, edge="bottom", space=0)

quote = document.add_paragraph()
quote.paragraph_format.space_before = Pt(0)
quote.paragraph_format.space_after = Pt(8)
quote.paragraph_format.line_spacing = 1.5
run = quote.add_run("市面上的学习 App 告诉你“该学什么”；")
set_run_font(run, size=12.5, italic=True, color=RGBColor(0x33, 0x41, 0x55))
quote.add_run("\n")
run = quote.add_run("我们告诉你：今天做哪 6 道题、为什么是它们、做完到底会不会。")
set_run_font(run, size=12.5, italic=True, color=RGBColor(0x1D, 0x4E, 0xD8))

cover_stats = document.add_table(rows=1, cols=3)
set_table_layout(cover_stats, [5.4, 5.4, 5.4], margins=(40, 80, 40, 80))
set_table_borders(cover_stats, color="FFFFFF", size=4)
stat_values = [("97/97", "算法断言通过"), ("−3.2%", "EF-BKT Brier 降幅"), ("4 组", "对照实验")]
for index, (value, label) in enumerate(stat_values):
    cell = cover_stats.cell(0, index)
    cell.text = ""
    p = cell.paragraphs[0]
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_before = Pt(6)
    p.paragraph_format.space_after = Pt(1)
    run = p.add_run(value)
    set_run_font(run, size=25, bold=True, color=BLUE)
    p2 = cell.add_paragraph()
    p2.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p2.paragraph_format.space_before = Pt(0)
    p2.paragraph_format.space_after = Pt(6)
    run = p2.add_run(label)
    set_run_font(run, size=8.5, color=GRAY)

# Push the meta block toward the lower part of the cover.
space = document.add_paragraph()
space.paragraph_format.space_before = Pt(0)
space.paragraph_format.space_after = Pt(0)
space.paragraph_format.line_spacing = Pt(32)

meta_table = document.add_table(rows=4, cols=2)
set_table_layout(meta_table, [3.0, 13.2], margins=(30, 0, 30, 0))
set_table_borders(meta_table, color="FFFFFF", size=4)
meta_rows = [
    ("参赛队伍", "一闪一闪亮晶晶"),
    ("材料依据", "15 页演示文稿 + 项目包说明、技术方案、四份实验报告、整改记录与源码"),
    ("适用场景", "3 分钟展示 + 3—5 分钟答辩"),
    ("文档用途", "内部备赛；不替代正式提交材料"),
]
for row_index, (label, value) in enumerate(meta_rows):
    set_cell_content(meta_table.cell(row_index, 0), label, size=9, bold=True, color=GRAY)
    set_cell_content(meta_table.cell(row_index, 1), value, size=9.5, color=BODY)

cover_footer_note = document.add_paragraph()
cover_footer_note.paragraph_format.space_before = Pt(16)
run = cover_footer_note.add_run("2026 年 12 月  ·  内部备赛版  ·  答辩前请先阅读“赛前必须核对的 7 个口径”")
set_run_font(run, size=8.5, color=LIGHT_GRAY)

document.add_page_break()

# ---------------------------------------------------------------------------
# Quick guide
# ---------------------------------------------------------------------------

quick_heading = document.add_paragraph(style="Heading 1")
quick_heading.paragraph_format.space_before = Pt(0)
quick_heading.paragraph_format.space_after = Pt(6)
run = quick_heading.add_run("使用说明")
set_run_font(run, size=17, bold=True, color=RGBColor(0x1E, 0x3A, 0x8A))
set_paragraph_border(quick_heading, color="BFDBFE", size=12, edge="bottom", space=5)

intro = document.add_paragraph()
intro.paragraph_format.space_after = Pt(5)
run = intro.add_run(
    "本文件共 35 个问题，按八个考察主题组织，每题均按“问题—考察点—参考回答”给出。"
    "问题前的【必答】【高概率】【中概率】按答辩出现概率和评分权重标注；"
    "考察点后的百分比对应该题主要影响的评分项。"
)
set_run_font(run, size=10.3, color=BODY)

intro2 = document.add_paragraph()
intro2.paragraph_format.space_after = Pt(5)
run = intro2.add_run(
    "回答原则：先给结论，再给证据，最后说明边界。带有“需补充”标记的内容，是现有材料无法确认、"
    "不能在现场当作事实陈述的部分；直接说“这一点还没有验证”，比硬编一个数字更安全。"
)
set_run_font(run, size=10.3, color=BODY)

intro3 = document.add_paragraph()
intro3.paragraph_format.space_after = Pt(8)
run = intro3.add_run(
    "材料范围：15 页演示文稿，以及项目包中的说明、技术方案、四份实验报告、整改记录与源码。"
    "我在项目包内复跑了算法 97/97、提交链 53/53、数据管线 73/73、检索 70/70；"
    "最终包与 PPT 之间仍有个别口径差异，见文末附页。"
)
set_run_font(run, size=10.3, color=BODY)

add_callout(
    "时间紧，先背这 12 题",
    [
        "Q1、Q5、Q10、Q11、Q13、Q16、Q21、Q23、Q25、Q26、Q28、Q32。",
        "它们覆盖背景与目标、方案、关键实现、创新、难点、验证与展示主线；其余问题按自己的薄弱项补。",
    ],
)

add_callout(
    "现场答题节奏",
    [
        "结论（一句话）→ 证据（一个机制或一个数字）→ 边界（一句话）。",
        "遇到不确定的问题：“这一点材料里没有验证，需补充；我们的验证方案是……”",
    ],
    fill="FFFBEB",
    bar="D97706",
    title_color=RGBColor(0x92, 0x40, 0x0E),
)

heading2 = document.add_paragraph(style="Heading 2")
run = heading2.add_run("证据等级：不要把所有数字说成同一种证据")
set_run_font(run, size=12.5, bold=True, color=RGBColor(0x1E, 0x3A, 0x8A))
add_caption("表 1｜证据等级（L0—L3）")
add_data_table(
    ["等级", "性质", "能支持", "不能支持"],
    EVIDENCE_ROWS,
    [1.2, 3.4, 6.0, 5.6],
    center_cols=(0,),
    first_col_bold=True,
    font_size=8.5,
)
add_callout(
    "当前状态",
    [
        "所有算法结论最高只到 L1；L2 小样本和 L3 对照实验尚未开展。"
        "任何“真人提分”“学习效果提升”的说法都不能出现在现场表述中。",
    ],
    fill="FFFBEB",
    bar="D97706",
    title_color=RGBColor(0x92, 0x40, 0x0E),
)

heading3 = document.add_paragraph(style="Heading 2")
run = heading3.add_run("评分标准对应：每一分都要有材料支撑")
set_run_font(run, size=12.5, bold=True, color=RGBColor(0x1E, 0x3A, 0x8A))
add_caption("表 2｜评分标准与答题重点对应")
add_data_table(
    ["评分项", "权重", "材料里可用的得分证据", "对应问题"],
    SCORING_ROWS,
    [1.8, 1.2, 9.6, 3.6],
    center_cols=(1,),
    first_col_bold=True,
    font_size=8.2,
)

heading4 = document.add_paragraph(style="Heading 2")
run = heading4.add_run("内容地图")
set_run_font(run, size=12.5, bold=True, color=RGBColor(0x1E, 0x3A, 0x8A))
add_caption("表 3｜内容地图")
add_data_table(
    ["章节", "题号"],
    MAP_ROWS,
    [11.2, 5.0],
    center_cols=(1,),
    first_col_bold=True,
    font_size=8.6,
)

# ---------------------------------------------------------------------------
# Sections and questions
# ---------------------------------------------------------------------------

for section_data in SECTIONS:
    add_section_heading(section_data["title"], section_data["intro"], page_break=False)
    for question_data in section_data["questions"]:
        add_question(question_data)

# ---------------------------------------------------------------------------
# Appendix
# ---------------------------------------------------------------------------

add_section_heading(
    "附：赛前必须核对的 7 个口径",
    "这一节不进入现场作答，但直接决定追问时的可信度。建议在打印前逐项确认。",
    page_break=False,
)

appendix_intro = document.add_paragraph()
appendix_intro.paragraph_format.space_after = Pt(8)
run = appendix_intro.add_run(
    "以下差异来自演示文稿、项目包文档与最终代码之间的版本不同。"
    "现场评委未必会注意，但一旦注意到，最好有一个统一、诚实的说法。"
)
set_run_font(run, size=10.2, color=BODY)

for index, (label, detail, suggestion) in enumerate(APPENDIX_ITEMS, start=1):
    p = document.add_paragraph()
    p.paragraph_format.left_indent = Cm(0.62)
    p.paragraph_format.first_line_indent = Cm(-0.62)
    p.paragraph_format.space_after = Pt(4)
    p.paragraph_format.line_spacing = 1.24
    run = p.add_run(f"{index}.  ")
    set_run_font(run, size=10.3, bold=True, color=BLUE)
    run = p.add_run(label)
    set_run_font(run, size=10.3, bold=True, color=DARK)
    run = p.add_run("：")
    set_run_font(run, size=10.3, color=BODY)
    add_text_runs(p, detail, size=10.3, color=BODY)
    if "需补充" in detail:
        # Text highlighting is handled by add_text_runs.
        pass

    tip = document.add_paragraph()
    tip.paragraph_format.left_indent = Cm(0.62)
    tip.paragraph_format.space_before = Pt(0)
    tip.paragraph_format.space_after = Pt(5)
    run = tip.add_run("赛前建议：")
    set_run_font(run, size=9.2, bold=True, color=GRAY)
    add_text_runs(tip, suggestion, size=9.2, color=GRAY)

document.save(OUTPUT)
print("saved", OUTPUT)
