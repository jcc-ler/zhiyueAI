export interface WordItem {
  word: string
  phonetic: string
  meaning: string
  example: string
  translation: string
}

export interface VocabResult {
  date: string
  total: number
  known: number
  unknown: number
  unknownWords: string[]
}

export const VOCAB_PREFS_NAME: string = 'learning_prefs'
export const VOCAB_DONE_DATE_KEY: string = 'vocab_done_date'
export const VOCAB_LAST_RESULT_KEY: string = 'vocab_last_result'

export function getTodayString(): string {
  const now = new Date()
  const month = now.getMonth() + 1
  const day = now.getDate()
  const monthText = month < 10 ? '0' + month : '' + month
  const dayText = day < 10 ? '0' + day : '' + day
  return now.getFullYear() + '-' + monthText + '-' + dayText
}

export const VOCABULARY_WORDS: WordItem[] = [
  {
    word: 'abandon',
    phonetic: '/əˈbændən/',
    meaning: 'v. 放弃；抛弃',
    example: 'He had to abandon the plan because of the storm.',
    translation: '由于暴风雨，他不得不放弃这个计划。'
  },
  {
    word: 'accurate',
    phonetic: '/ˈækjərət/',
    meaning: 'adj. 准确的；精确的',
    example: 'The data is accurate and easy to understand.',
    translation: '这些数据准确且易于理解。'
  },
  {
    word: 'achieve',
    phonetic: '/əˈtʃiːv/',
    meaning: 'v. 实现；达到',
    example: 'She worked hard to achieve her goal.',
    translation: '她努力工作以实现自己的目标。'
  },
  {
    word: 'benefit',
    phonetic: '/ˈbenɪfɪt/',
    meaning: 'n. 好处；v. 使受益',
    example: 'Regular exercise brings great benefits to your health.',
    translation: '经常锻炼对你的健康大有益处。'
  },
  {
    word: 'challenge',
    phonetic: '/ˈtʃælɪndʒ/',
    meaning: 'n. 挑战；v. 向……挑战',
    example: 'Learning a new language is a challenge worth taking.',
    translation: '学习一门新语言是值得接受的挑战。'
  },
  {
    word: 'confident',
    phonetic: '/ˈkɒnfɪdənt/',
    meaning: 'adj. 自信的；有把握的',
    example: 'He feels confident about the coming interview.',
    translation: '他对即将到来的面试很有信心。'
  },
  {
    word: 'contribute',
    phonetic: '/kənˈtrɪbjuːt/',
    meaning: 'v. 贡献；促成',
    example: 'Everyone can contribute to a cleaner city.',
    translation: '每个人都能为建设更清洁的城市出力。'
  },
  {
    word: 'determine',
    phonetic: '/dɪˈtɜːmɪn/',
    meaning: 'v. 决定；确定',
    example: 'Your attitude determines how far you can go.',
    translation: '你的态度决定你能走多远。'
  },
  {
    word: 'efficient',
    phonetic: '/ɪˈfɪʃnt/',
    meaning: 'adj. 高效的；效率高的',
    example: 'This method is simple and efficient.',
    translation: '这个方法简单而高效。'
  },
  {
    word: 'essential',
    phonetic: '/ɪˈsenʃl/',
    meaning: 'adj. 必不可少的；本质的',
    example: 'Sleep is essential for good health.',
    translation: '睡眠对健康必不可少。'
  },
  {
    word: 'establish',
    phonetic: '/ɪˈstæblɪʃ/',
    meaning: 'v. 建立；确立',
    example: 'They plan to establish a new research center.',
    translation: '他们计划建立一个新研究中心。'
  },
  {
    word: 'evidence',
    phonetic: '/ˈevɪdəns/',
    meaning: 'n. 证据；迹象',
    example: 'There is no evidence that he was there.',
    translation: '没有证据表明他在场。'
  },
  {
    word: 'familiar',
    phonetic: '/fəˈmɪliə/',
    meaning: 'adj. 熟悉的；常见的',
    example: 'The song sounds familiar to me.',
    translation: '这首歌我听着很熟悉。'
  },
  {
    word: 'generate',
    phonetic: '/ˈdʒenəreɪt/',
    meaning: 'v. 产生；引起',
    example: 'The new policy will generate more jobs.',
    translation: '新政策将创造更多就业机会。'
  },
  {
    word: 'impact',
    phonetic: '/ˈɪmpækt/',
    meaning: 'n. 影响；v. 冲击',
    example: 'Technology has a huge impact on our daily life.',
    translation: '科技对我们的日常生活影响巨大。'
  },
  {
    word: 'maintain',
    phonetic: '/meɪnˈteɪn/',
    meaning: 'v. 维持；保养',
    example: 'It is important to maintain a healthy routine.',
    translation: '保持健康的作息很重要。'
  },
  {
    word: 'opportunity',
    phonetic: '/ˌɒpəˈtjuːnəti/',
    meaning: 'n. 机会；时机',
    example: 'Don\'t miss this opportunity to learn.',
    translation: '不要错过这次学习的机会。'
  },
  {
    word: 'participate',
    phonetic: '/pɑːˈtɪsɪpeɪt/',
    meaning: 'v. 参与；参加',
    example: 'All students are encouraged to participate in the activity.',
    translation: '鼓励所有学生参与这项活动。'
  },
  {
    word: 'previous',
    phonetic: '/ˈpriːviəs/',
    meaning: 'adj. 先前的；以前的',
    example: 'Please review the previous lesson before class.',
    translation: '上课前请复习上一课的内容。'
  },
  {
    word: 'significant',
    phonetic: '/sɪɡˈnɪfɪkənt/',
    meaning: 'adj. 重要的；显著的',
    example: 'There has been a significant change in his attitude.',
    translation: '他的态度有了显著变化。'
  },
  {
    word: 'analyze',
    phonetic: '/ˈænəlaɪz/',
    meaning: 'v. 分析；解析',
    example: 'We need to analyze the data before drawing a conclusion.',
    translation: '我们需要先分析数据，再下结论。'
  },
  {
    word: 'approach',
    phonetic: '/əˈprəʊtʃ/',
    meaning: 'n. 方法；v. 接近',
    example: 'This approach works well for beginners.',
    translation: '这种方法对初学者很有效。'
  },
  {
    word: 'assess',
    phonetic: '/əˈses/',
    meaning: 'v. 评估；评定',
    example: "Teachers assess students' progress every month.",
    translation: '老师每月评估学生的学习进展。'
  },
  {
    word: 'assume',
    phonetic: '/əˈsjuːm/',
    meaning: 'v. 假设；认为',
    example: "Let's assume the test will be easy.",
    translation: '我们假设这次考试会比较简单。'
  },
  {
    word: 'concept',
    phonetic: '/ˈkɒnsept/',
    meaning: 'n. 概念；观念',
    example: 'The concept is hard to explain in one sentence.',
    translation: '这个概念很难用一句话讲清楚。'
  },
  {
    word: 'consist',
    phonetic: '/kənˈsɪst/',
    meaning: 'v. 由……组成',
    example: 'The course consists of ten lessons.',
    translation: '这门课程由十节课组成。'
  },
  {
    word: 'context',
    phonetic: '/ˈkɒntekst/',
    meaning: 'n. 上下文；语境',
    example: 'You can guess the meaning from the context.',
    translation: '你可以根据上下文猜出意思。'
  },
  {
    word: 'define',
    phonetic: '/dɪˈfaɪn/',
    meaning: 'v. 定义；界定',
    example: 'Please define the term before using it.',
    translation: '使用这个术语前请先给出定义。'
  },
  {
    word: 'demonstrate',
    phonetic: '/ˈdemənstreɪt/',
    meaning: 'v. 演示；证明',
    example: 'She demonstrated how the machine works.',
    translation: '她演示了这台机器如何运转。'
  },
  {
    word: 'derive',
    phonetic: '/dɪˈraɪv/',
    meaning: 'v. 获得；源自',
    example: 'Many English words derive from Latin.',
    translation: '许多英语单词源自拉丁语。'
  }
]

// ---------------------------------------------------------------------------
// 词书与主题：一个知识点下挂多本词书，题库与页面按主题筛选。
// BKT 仍然聚合到 VOCAB_ACADEMIC_CORE 一个知识点，避免知识点图谱被词书撑爆；
// 每本词书的掌握度由词级状态单独计算，页面展示"本词书"与"总词汇"两个口径。
// ---------------------------------------------------------------------------

export interface VocabTopic {
  id: string
  name: string
  shortName: string
  description: string
  color: string
  words: WordItem[]
}

export const VOCAB_CAMPUS_WORDS: WordItem[] = [
  {
    word: 'campus',
    phonetic: '/ˈkæmpəs/',
    meaning: 'n. 校园；校区',
    example: 'The new library is in the center of campus.',
    translation: '新图书馆位于校园中心。'
  },
  {
    word: 'dormitory',
    phonetic: '/ˈdɔːmətri/',
    meaning: 'n. 宿舍',
    example: 'Freshmen usually live in the dormitory.',
    translation: '新生通常住宿舍。'
  },
  {
    word: 'semester',
    phonetic: '/sɪˈmestə/',
    meaning: 'n. 学期',
    example: 'She took five courses this semester.',
    translation: '这学期她选了五门课。'
  },
  {
    word: 'curriculum',
    phonetic: '/kəˈrɪkjələm/',
    meaning: 'n. 课程体系；全部课程',
    example: 'The school updated its curriculum last year.',
    translation: '学校去年更新了课程体系。'
  },
  {
    word: 'assignment',
    phonetic: '/əˈsaɪnmənt/',
    meaning: 'n. 作业；任务',
    example: 'Please submit the assignment before Friday.',
    translation: '请在周五前提交作业。'
  },
  {
    word: 'deadline',
    phonetic: '/ˈdedlaɪn/',
    meaning: 'n. 截止日期',
    example: 'The deadline for the essay is next Monday.',
    translation: '论文截止日期是下周一。'
  },
  {
    word: 'lecture',
    phonetic: '/ˈlektʃə/',
    meaning: 'n. 讲座；课',
    example: 'The lecture on climate change was packed.',
    translation: '那场关于气候变化的讲座座无虚席。'
  },
  {
    word: 'seminar',
    phonetic: '/ˈsemɪnɑː/',
    meaning: 'n. 研讨会',
    example: 'Each student must present at the seminar.',
    translation: '每个学生都要在研讨会上做展示。'
  },
  {
    word: 'tutorial',
    phonetic: '/tjuːˈtɔːriəl/',
    meaning: 'n. 辅导课',
    example: 'The tutorial helps students review difficult concepts.',
    translation: '辅导课帮助学生复习难点。'
  },
  {
    word: 'scholarship',
    phonetic: '/ˈskɒləʃɪp/',
    meaning: 'n. 奖学金',
    example: 'He won a scholarship to study abroad.',
    translation: '他获得了出国留学的奖学金。'
  },
  {
    word: 'graduate',
    phonetic: '/ˈɡrædʒuət/',
    meaning: 'v. 毕业；n. 毕业生',
    example: 'She will graduate from college next June.',
    translation: '她明年六月大学毕业。'
  },
  {
    word: 'undergraduate',
    phonetic: '/ˌʌndəˈɡrædʒuət/',
    meaning: 'n. 本科生',
    example: 'The course is designed for undergraduates.',
    translation: '这门课面向本科生。'
  },
  {
    word: 'faculty',
    phonetic: '/ˈfækəlti/',
    meaning: 'n. 全体教员；学院',
    example: 'The faculty voted to change the grading policy.',
    translation: '全体教员投票决定修改评分政策。'
  },
  {
    word: 'library',
    phonetic: '/ˈlaɪbrəri/',
    meaning: 'n. 图书馆',
    example: 'I borrowed three books from the library.',
    translation: '我从图书馆借了三本书。'
  },
  {
    word: 'laboratory',
    phonetic: '/ləˈbɒrətri/',
    meaning: 'n. 实验室',
    example: 'The experiment must be done in the laboratory.',
    translation: '实验必须在实验室完成。'
  },
  {
    word: 'presentation',
    phonetic: '/ˌpreznˈteɪʃn/',
    meaning: 'n. 展示；报告',
    example: 'Her presentation impressed the whole class.',
    translation: '她的展示给全班留下深刻印象。'
  },
  {
    word: 'attendance',
    phonetic: '/əˈtendəns/',
    meaning: 'n. 出勤；出席',
    example: 'Attendance is required for this course.',
    translation: '这门课要求出勤。'
  },
  {
    word: 'elective',
    phonetic: '/ɪˈlektɪv/',
    meaning: 'n. 选修课；adj. 选修的',
    example: 'He chose photography as his elective.',
    translation: '他选了摄影作为选修课。'
  },
  {
    word: 'transcript',
    phonetic: '/ˈtrænskrɪpt/',
    meaning: 'n. 成绩单',
    example: 'You need to send your transcript with the application.',
    translation: '你需要随申请寄送成绩单。'
  },
  {
    word: 'internship',
    phonetic: '/ˈɪntɜːnʃɪp/',
    meaning: 'n. 实习',
    example: 'She got an internship at a tech company.',
    translation: '她在一家科技公司实习。'
  }
]

export const VOCAB_BUSINESS_WORDS: WordItem[] = [
  {
    word: 'negotiate',
    phonetic: '/nɪˈɡəʊʃieɪt/',
    meaning: 'v. 谈判；协商',
    example: 'We need to negotiate the price before signing.',
    translation: '签约前我们需要谈价格。'
  },
  {
    word: 'contract',
    phonetic: '/ˈkɒntrækt/',
    meaning: 'n. 合同',
    example: 'Both sides signed the contract yesterday.',
    translation: '双方昨天签了合同。'
  },
  {
    word: 'revenue',
    phonetic: '/ˈrevənjuː/',
    meaning: 'n. 收入；营收',
    example: 'The company\'s revenue grew by 20 percent.',
    translation: '公司营收增长了 20%。'
  },
  {
    word: 'budget',
    phonetic: '/ˈbʌdʒɪt/',
    meaning: 'n. 预算',
    example: 'The project is over budget.',
    translation: '这个项目超预算了。'
  },
  {
    word: 'client',
    phonetic: '/ˈklaɪənt/',
    meaning: 'n. 客户',
    example: 'The client asked for a new design.',
    translation: '客户要求重新设计。'
  },
  {
    word: 'proposal',
    phonetic: '/prəˈpəʊzl/',
    meaning: 'n. 提案；建议',
    example: 'The proposal was approved by the board.',
    translation: '董事会批准了提案。'
  },
  {
    word: 'strategy',
    phonetic: '/ˈstrætədʒi/',
    meaning: 'n. 战略；策略',
    example: 'Our strategy focuses on young customers.',
    translation: '我们的策略聚焦年轻客户。'
  },
  {
    word: 'investment',
    phonetic: '/ɪnˈvestmənt/',
    meaning: 'n. 投资',
    example: 'The investment will pay off in five years.',
    translation: '这项投资五年内会有回报。'
  },
  {
    word: 'profit',
    phonetic: '/ˈprɒfɪt/',
    meaning: 'n. 利润',
    example: 'The company reported a small profit this quarter.',
    translation: '公司本季度报告了小幅利润。'
  },
  {
    word: 'stakeholder',
    phonetic: '/ˈsteɪkhəʊldə/',
    meaning: 'n. 利益相关者',
    example: 'All stakeholders were invited to the meeting.',
    translation: '所有利益相关者都被邀请参会。'
  },
  {
    word: 'merger',
    phonetic: '/ˈmɜːdʒə/',
    meaning: 'n. 合并；并购',
    example: 'The merger created the largest bank in the region.',
    translation: '合并造就了该地区最大的银行。'
  },
  {
    word: 'retail',
    phonetic: '/ˈriːteɪl/',
    meaning: 'n. 零售',
    example: 'Retail sales rose during the holiday season.',
    translation: '假日期间零售额上升。'
  },
  {
    word: 'invoice',
    phonetic: '/ˈɪnvɔɪs/',
    meaning: 'n. 发票',
    example: 'Please send the invoice to our finance department.',
    translation: '请把发票发给财务部。'
  },
  {
    word: 'logistics',
    phonetic: '/ləˈdʒɪstɪks/',
    meaning: 'n. 物流',
    example: 'Good logistics can reduce delivery time.',
    translation: '良好的物流能缩短送货时间。'
  },
  {
    word: 'brand',
    phonetic: '/brænd/',
    meaning: 'n. 品牌',
    example: 'The brand is known for its reliable service.',
    translation: '这个品牌以可靠服务著称。'
  },
  {
    word: 'campaign',
    phonetic: '/kæmˈpeɪn/',
    meaning: 'n. 活动；营销活动',
    example: 'The marketing campaign attracted many new users.',
    translation: '营销活动吸引了很多新用户。'
  },
  {
    word: 'recruit',
    phonetic: '/rɪˈkruːt/',
    meaning: 'v. 招聘',
    example: 'We plan to recruit ten engineers this year.',
    translation: '我们计划今年招聘十名工程师。'
  },
  {
    word: 'resign',
    phonetic: '/rɪˈzaɪn/',
    meaning: 'v. 辞职',
    example: 'He decided to resign from his position.',
    translation: '他决定辞去职务。'
  },
  {
    word: 'promotion',
    phonetic: '/prəˈməʊʃn/',
    meaning: 'n. 晋升；促销',
    example: 'She got a promotion after the project succeeded.',
    translation: '项目成功后她获得了晋升。'
  },
  {
    word: 'colleague',
    phonetic: '/ˈkɒliːɡ/',
    meaning: 'n. 同事',
    example: 'My colleague helped me prepare the report.',
    translation: '我同事帮我准备了报告。'
  }
]

export const VOCAB_ENVIRONMENT_WORDS: WordItem[] = [
  {
    word: 'sustainable',
    phonetic: '/səˈsteɪnəbl/',
    meaning: 'adj. 可持续的',
    example: 'We need a sustainable way to produce energy.',
    translation: '我们需要可持续的能源生产方式。'
  },
  {
    word: 'emission',
    phonetic: '/ɪˈmɪʃn/',
    meaning: 'n. 排放',
    example: 'The city aims to cut carbon emissions by 30 percent.',
    translation: '该市目标是将碳排放减少 30%。'
  },
  {
    word: 'renewable',
    phonetic: '/rɪˈnjuːəbl/',
    meaning: 'adj. 可再生的',
    example: 'Solar power is a renewable energy source.',
    translation: '太阳能是可再生能源。'
  },
  {
    word: 'conservation',
    phonetic: '/ˌkɒnsəˈveɪʃn/',
    meaning: 'n. 保护；节约',
    example: 'Wildlife conservation requires long-term effort.',
    translation: '野生动物保护需要长期努力。'
  },
  {
    word: 'biodiversity',
    phonetic: '/ˌbaɪəʊdaɪˈvɜːsəti/',
    meaning: 'n. 生物多样性',
    example: 'The forest is rich in biodiversity.',
    translation: '这片森林生物多样性丰富。'
  },
  {
    word: 'pollution',
    phonetic: '/pəˈluːʃn/',
    meaning: 'n. 污染',
    example: 'Air pollution is a serious health risk.',
    translation: '空气污染是严重的健康风险。'
  },
  {
    word: 'recycle',
    phonetic: '/ˌriːˈsaɪkl/',
    meaning: 'v. 回收利用',
    example: 'We should recycle paper and plastic.',
    translation: '我们应该回收纸和塑料。'
  },
  {
    word: 'climate',
    phonetic: '/ˈklaɪmət/',
    meaning: 'n. 气候',
    example: 'Climate change affects every country.',
    translation: '气候变化影响每个国家。'
  },
  {
    word: 'ecosystem',
    phonetic: '/ˈiːkəʊsɪstəm/',
    meaning: 'n. 生态系统',
    example: 'Coral reefs are fragile ecosystems.',
    translation: '珊瑚礁是脆弱的生态系统。'
  },
  {
    word: 'carbon',
    phonetic: '/ˈkɑːbən/',
    meaning: 'n. 碳',
    example: 'Trees absorb carbon from the air.',
    translation: '树木吸收空气中的碳。'
  },
  {
    word: 'innovation',
    phonetic: '/ˌɪnəˈveɪʃn/',
    meaning: 'n. 创新',
    example: 'Innovation drives economic growth.',
    translation: '创新推动经济增长。'
  },
  {
    word: 'algorithm',
    phonetic: '/ˈælɡərɪðəm/',
    meaning: 'n. 算法',
    example: 'The algorithm recommends the next question.',
    translation: '算法推荐下一道题。'
  },
  {
    word: 'automation',
    phonetic: '/ˌɔːtəˈmeɪʃn/',
    meaning: 'n. 自动化',
    example: 'Automation has changed the way we work.',
    translation: '自动化改变了我们的工作方式。'
  },
  {
    word: 'digital',
    phonetic: '/ˈdɪdʒɪtl/',
    meaning: 'adj. 数字的',
    example: 'Digital tools make learning more flexible.',
    translation: '数字工具让学习更灵活。'
  },
  {
    word: 'artificial',
    phonetic: '/ˌɑːtɪˈfɪʃl/',
    meaning: 'adj. 人工的；人造的',
    example: 'Artificial intelligence can analyze large data sets.',
    translation: '人工智能可以分析大数据集。'
  },
  {
    word: 'device',
    phonetic: '/dɪˈvaɪs/',
    meaning: 'n. 设备',
    example: 'This device can run the model offline.',
    translation: '这个设备可以离线运行模型。'
  },
  {
    word: 'network',
    phonetic: '/ˈnetwɜːk/',
    meaning: 'n. 网络',
    example: 'The network connection is not stable.',
    translation: '网络连接不稳定。'
  },
  {
    word: 'energy',
    phonetic: '/ˈenədʒi/',
    meaning: 'n. 能源；能量',
    example: 'Wind energy is clean and abundant.',
    translation: '风能清洁且充足。'
  },
  {
    word: 'resource',
    phonetic: '/rɪˈsɔːs/',
    meaning: 'n. 资源',
    example: 'Water is a precious resource.',
    translation: '水是宝贵的资源。'
  },
  {
    word: 'urban',
    phonetic: '/ˈɜːbən/',
    meaning: 'adj. 城市的',
    example: 'Urban planning should include more green space.',
    translation: '城市规划应该包含更多绿地。'
  }
]

export const VOCAB_PHRASAL_WORDS: WordItem[] = [
  {
    word: 'account for',
    phonetic: '/əˈkaʊnt fɔː/',
    meaning: '解释；占比',
    example: 'Women account for half of the workforce.',
    translation: '女性占劳动力的一半。'
  },
  {
    word: 'carry out',
    phonetic: '/ˈkæri aʊt/',
    meaning: '执行；实施',
    example: 'The team carried out a survey last week.',
    translation: '团队上周做了一项调查。'
  },
  {
    word: 'come up with',
    phonetic: '/kʌm ʌp wɪð/',
    meaning: '想出；提出',
    example: 'She came up with a clever solution.',
    translation: '她想出了一个巧妙的解决办法。'
  },
  {
    word: 'figure out',
    phonetic: '/ˈfɪɡə aʊt/',
    meaning: '弄明白；算出',
    example: 'I finally figured out how the app works.',
    translation: '我终于弄明白这个应用怎么用了。'
  },
  {
    word: 'give up',
    phonetic: '/ɡɪv ʌp/',
    meaning: '放弃',
    example: 'Don\'t give up when the task gets hard.',
    translation: '任务变难时不要放弃。'
  },
  {
    word: 'look into',
    phonetic: '/lʊk ˈɪntuː/',
    meaning: '调查；研究',
    example: 'The company is looking into the complaint.',
    translation: '公司正在调查这起投诉。'
  },
  {
    word: 'make up',
    phonetic: '/meɪk ʌp/',
    meaning: '编造；组成；补足',
    example: 'He made up an excuse for being late.',
    translation: '他为迟到编了个借口。'
  },
  {
    word: 'put off',
    phonetic: '/pʊt ɒf/',
    meaning: '推迟',
    example: 'We had to put off the meeting until Friday.',
    translation: '我们不得不把会议推迟到周五。'
  },
  {
    word: 'take on',
    phonetic: '/teɪk ɒn/',
    meaning: '承担；雇佣',
    example: 'She took on more responsibilities this year.',
    translation: '她今年承担了更多责任。'
  },
  {
    word: 'turn down',
    phonetic: '/tɜːn daʊn/',
    meaning: '拒绝；调低',
    example: 'He turned down the job offer.',
    translation: '他拒绝了那份工作邀请。'
  },
  {
    word: 'bring about',
    phonetic: '/brɪŋ əˈbaʊt/',
    meaning: '带来；导致',
    example: 'The new policy brought about real change.',
    translation: '新政策带来了真正的变化。'
  },
  {
    word: 'break down',
    phonetic: '/breɪk daʊn/',
    meaning: '出故障；分解',
    example: 'The car broke down on the way home.',
    translation: '车在回家路上抛锚了。'
  },
  {
    word: 'call off',
    phonetic: '/kɔːl ɒf/',
    meaning: '取消',
    example: 'They called off the match because of the rain.',
    translation: '他们因雨取消了比赛。'
  },
  {
    word: 'get along with',
    phonetic: '/ɡet əˈlɒŋ wɪð/',
    meaning: '与……相处',
    example: 'She gets along well with her classmates.',
    translation: '她和同学相处得很好。'
  },
  {
    word: 'look forward to',
    phonetic: '/lʊk ˈfɔːwəd tuː/',
    meaning: '期待',
    example: 'I look forward to hearing from you.',
    translation: '期待你的回复。'
  },
  {
    word: 'run out of',
    phonetic: '/rʌn aʊt ɒv/',
    meaning: '用完',
    example: 'We ran out of time before finishing the test.',
    translation: '我们没做完测试就没时间了。'
  },
  {
    word: 'set up',
    phonetic: '/set ʌp/',
    meaning: '建立；设置',
    example: 'They set up a study group last month.',
    translation: '他们上个月成立了一个学习小组。'
  },
  {
    word: 'take over',
    phonetic: '/teɪk ˈəʊvə/',
    meaning: '接管',
    example: 'A new manager will take over next week.',
    translation: '新经理下周接管。'
  },
  {
    word: 'work out',
    phonetic: '/wɜːk aʊt/',
    meaning: '解决；锻炼；算出',
    example: 'We worked out a plan that suits everyone.',
    translation: '我们制定了一个适合所有人的计划。'
  },
  {
    word: 'put up with',
    phonetic: '/pʊt ʌp wɪð/',
    meaning: '忍受',
    example: 'I can\'t put up with the noise any longer.',
    translation: '我再也受不了这噪音了。'
  }
]

export const VOCAB_CET_WORDS: WordItem[] = [
  {
    word: 'allocate',
    phonetic: '/ˈæləkeɪt/',
    meaning: 'v. 分配',
    example: 'The school allocated more funds to research.',
    translation: '学校将更多资金分配给研究。'
  },
  {
    word: 'ambiguous',
    phonetic: '/æmˈbɪɡjuəs/',
    meaning: 'adj. 模棱两可的',
    example: 'The instructions were ambiguous and confusing.',
    translation: '说明模棱两可，令人困惑。'
  },
  {
    word: 'anticipate',
    phonetic: '/ænˈtɪsɪpeɪt/',
    meaning: 'v. 预期；预料',
    example: 'We anticipate a rise in demand next year.',
    translation: '我们预计明年需求会上升。'
  },
  {
    word: 'arbitrary',
    phonetic: '/ˈɑːbɪtrəri/',
    meaning: 'adj. 任意的；武断的',
    example: 'The decision seemed arbitrary to the students.',
    translation: '学生们觉得这个决定很武断。'
  },
  {
    word: 'coherent',
    phonetic: '/kəʊˈhɪərənt/',
    meaning: 'adj. 连贯的',
    example: 'A good essay needs a coherent structure.',
    translation: '好文章需要连贯的结构。'
  },
  {
    word: 'compensate',
    phonetic: '/ˈkɒmpenseɪt/',
    meaning: 'v. 补偿',
    example: 'The company compensated him for the loss.',
    translation: '公司赔偿了他的损失。'
  },
  {
    word: 'comprehensive',
    phonetic: '/ˌkɒmprɪˈhensɪv/',
    meaning: 'adj. 全面的',
    example: 'The report gives a comprehensive review.',
    translation: '这份报告做了全面回顾。'
  },
  {
    word: 'controversial',
    phonetic: '/ˌkɒntrəˈvɜːʃl/',
    meaning: 'adj. 有争议的',
    example: 'The new policy is highly controversial.',
    translation: '新政策争议很大。'
  },
  {
    word: 'crucial',
    phonetic: '/ˈkruːʃl/',
    meaning: 'adj. 关键的',
    example: 'Practice is crucial for language learning.',
    translation: '练习对语言学习至关重要。'
  },
  {
    word: 'diminish',
    phonetic: '/dɪˈmɪnɪʃ/',
    meaning: 'v. 减少；削弱',
    example: 'Interest in the topic did not diminish.',
    translation: '对这个话题的兴趣没有减弱。'
  },
  {
    word: 'diverse',
    phonetic: '/daɪˈvɜːs/',
    meaning: 'adj. 多样的',
    example: 'The city has a diverse population.',
    translation: '这座城市人口多样。'
  },
  {
    word: 'eliminate',
    phonetic: '/ɪˈlɪmɪneɪt/',
    meaning: 'v. 消除',
    example: 'We must eliminate waste in the process.',
    translation: '我们必须消除流程中的浪费。'
  },
  {
    word: 'enhance',
    phonetic: '/ɪnˈhɑːns/',
    meaning: 'v. 提升；增强',
    example: 'Regular reading enhances vocabulary.',
    translation: '经常阅读能提升词汇量。'
  },
  {
    word: 'evaluate',
    phonetic: '/ɪˈvæljueɪt/',
    meaning: 'v. 评估',
    example: 'Teachers evaluate students\' progress each month.',
    translation: '老师每月评估学生进步。'
  },
  {
    word: 'inevitable',
    phonetic: '/ɪnˈevɪtəbl/',
    meaning: 'adj. 不可避免的',
    example: 'Some mistakes are inevitable when learning.',
    translation: '学习中有些错误不可避免。'
  },
  {
    word: 'integrate',
    phonetic: '/ˈɪntɪɡreɪt/',
    meaning: 'v. 整合；融入',
    example: 'The app integrates practice and feedback.',
    translation: '这个应用整合了练习与反馈。'
  },
  {
    word: 'modify',
    phonetic: '/ˈmɒdɪfaɪ/',
    meaning: 'v. 修改；调整',
    example: 'We modified the plan to save time.',
    translation: '我们修改计划以节省时间。'
  },
  {
    word: 'perceive',
    phonetic: '/pəˈsiːv/',
    meaning: 'v. 察觉；认为',
    example: 'Students perceive the task as difficult.',
    translation: '学生认为这项任务很难。'
  },
  {
    word: 'pursue',
    phonetic: '/pəˈsjuː/',
    meaning: 'v. 追求；从事',
    example: 'She decided to pursue a career in design.',
    translation: '她决定从事设计职业。'
  },
  {
    word: 'retain',
    phonetic: '/rɪˈteɪn/',
    meaning: 'v. 保留；记住',
    example: 'Review helps you retain what you learn.',
    translation: '复习帮助你记住所学内容。'
  }
]

export const VOCAB_TOPICS: VocabTopic[] = [
  {
    id: 'academic',
    name: '学术高频词',
    shortName: '学术',
    description: '阅读与写作高频学术词，四六级阅读的地基。',
    color: '#0EA5E9',
    words: VOCABULARY_WORDS
  },
  {
    id: 'campus',
    name: '校园生活词',
    shortName: '校园',
    description: '选课、作业、讲座、实习等校园场景高频词。',
    color: '#10B981',
    words: VOCAB_CAMPUS_WORDS
  },
  {
    id: 'business',
    name: '商务职场词',
    shortName: '商务',
    description: '合同、预算、谈判、营销等职场场景高频词。',
    color: '#F59E0B',
    words: VOCAB_BUSINESS_WORDS
  },
  {
    id: 'environment',
    name: '环境科技词',
    shortName: '环境',
    description: '气候、能源、生物多样性与数字科技高频词。',
    color: '#22C55E',
    words: VOCAB_ENVIRONMENT_WORDS
  },
  {
    id: 'phrasal',
    name: '短语动词',
    shortName: '短语',
    description: '四六级听力与阅读高频短语动词，按搭配记忆。',
    color: '#8B5CF6',
    words: VOCAB_PHRASAL_WORDS
  },
  {
    id: 'cet',
    name: '四级核心词',
    shortName: '四级',
    description: '四级真题高频核心词，覆盖阅读与翻译。',
    color: '#EF4444',
    words: VOCAB_CET_WORDS
  }
]

function mergeVocabularyWords(topics: VocabTopic[]): WordItem[] {
  const result: WordItem[] = []
  for (let i = 0; i < topics.length; i++) {
    for (let j = 0; j < topics[i].words.length; j++) {
      result.push(topics[i].words[j])
    }
  }
  return result
}

/** 全部词书合并后的词表：题库与总词汇掌握度使用这一份 */
export const ALL_VOCABULARY_WORDS: WordItem[] = mergeVocabularyWords(VOCAB_TOPICS)

/** 按 id 取词书，找不到时回退到学术词书 */
export function getVocabTopic(topicId: string): VocabTopic {
  for (let i = 0; i < VOCAB_TOPICS.length; i++) {
    if (VOCAB_TOPICS[i].id === topicId) {
      return VOCAB_TOPICS[i]
    }
  }
  return VOCAB_TOPICS[0]
}

/** 全部词书总词数，报告与卡片使用 */
export function getVocabularyWordCount(): number {
  return ALL_VOCABULARY_WORDS.length
}

