/**
 * 知跃 AI - 练习题库
 *
 * 题库分两类：
 * 1. 语法题：人工编写，带难度标注与解析，便于算法做"难度匹配"；
 * 2. 词汇题：由词汇表按固定规则动态生成（看词辨义 / 看义辨词），
 *    保证同一批单词每次生成的题目与选项顺序一致，方便演示复现。
 */

import {
  ALL_VOCABULARY_WORDS,
  VOCAB_TOPICS,
  VocabTopic,
  WordItem
} from './VocabularyData'
import {
  GRAMMAR_VERB_BASE,
  GRAMMAR_THIRD_PERSON,
  GRAMMAR_PRESENT_CONTINUOUS,
  GRAMMAR_PAST_SIMPLE,
  GRAMMAR_PRESENT_PERFECT,
  GRAMMAR_SENTENCE_STRUCTURE,
  GRAMMAR_NON_FINITE,
  GRAMMAR_RELATIVE_CLAUSE,
  GRAMMAR_NOUN_CLAUSE,
  GRAMMAR_ADVERBIAL_CLAUSE,
  GRAMMAR_SUBJUNCTIVE,
  VOCAB_ACADEMIC_CORE
} from './KnowledgeCatalog'
import {
  GenerationReport,
  generateGrammarExercises
} from '../algorithms/QuestionGenerator'
import { LLM_GENERATED_EXERCISES } from './GeneratedBank'

// 一道练习题
export interface Exercise {
  id: string
  knowledgePointId: string
  // 难度 1~3，数字越大越难
  difficulty: number
  stem: string
  options: string[]
  answerIndex: number
  explanation: string
  estimatedSeconds: number
  // 词汇题所属词书（academic / campus / business / environment / phrasal / cet）
  // 语法题没有该字段；自由练习按模块筛选时使用
  topicId?: string
  // ---------------------------------------------------------------------------
  // P1-03 题库审核字段
  //
  // 内置题库在发版时整批人工审核（记录见 docs/题库审核记录.md），因此缺省视为已审核；
  // 导入题与生成题必须显式标记。未审核（pending）的题不进默认练习池。
  // ---------------------------------------------------------------------------
  auditStatus?: string
  source?: string
  packId?: string
  version?: string
  reviewedBy?: string
  reviewedAt?: number
}

// 语法题原始定义（不含 id 与知识点，避免重复书写）
interface GrammarSeed {
  difficulty: number
  stem: string
  options: string[]
  answerIndex: number
  explanation: string
}

function toExercises(kpId: string, seeds: GrammarSeed[], prefix: string): Exercise[] {
  const result: Exercise[] = []
  for (let i = 0; i < seeds.length; i++) {
    const seed = seeds[i]
    result.push({
      id: prefix + '-' + (i + 1),
      knowledgePointId: kpId,
      difficulty: seed.difficulty,
      stem: seed.stem,
      options: seed.options,
      answerIndex: seed.answerIndex,
      explanation: seed.explanation,
      estimatedSeconds: 20 + seed.difficulty * 10
    })
  }
  return result
}

const VERB_BASE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 1,
    stem: 'I ___ a student.',
    options: ['am', 'is', 'are', 'be'],
    answerIndex: 0,
    explanation: '主语 I 搭配 be 动词只能用 am。'
  },
  {
    difficulty: 1,
    stem: 'They ___ very happy today.',
    options: ['is', 'am', 'are', 'be'],
    answerIndex: 2,
    explanation: '主语 They 是复数，be 动词用 are。'
  },
  {
    difficulty: 1,
    stem: 'My brother ___ a doctor.',
    options: ['am', 'is', 'are', 'be'],
    answerIndex: 1,
    explanation: 'My brother 是第三人称单数，be 动词用 is。'
  },
  {
    difficulty: 2,
    stem: 'We ___ English every day.',
    options: ['studies', 'study', 'studying', 'studied'],
    answerIndex: 1,
    explanation: '主语 We 是复数，一般现在时动词用原形 study。'
  },
  {
    difficulty: 2,
    stem: '___ you like coffee?',
    options: ['Do', 'Does', 'Is', 'Are'],
    answerIndex: 0,
    explanation: '实义动词 like 的疑问句用助动词 Do，主语 you 用 Do。'
  },
  {
    difficulty: 1,
    stem: 'You ___ my best friend.',
    options: ['am', 'is', 'are', 'be'],
    answerIndex: 2,
    explanation: '主语 You 无论单复数，be 动词都用 are。'
  },
  {
    difficulty: 2,
    stem: 'The books ___ on the desk.',
    options: ['is', 'am', 'are', 'be'],
    answerIndex: 2,
    explanation: '主语 The books 是复数，be 动词用 are。'
  },
  {
    difficulty: 2,
    stem: '___ he a student?',
    options: ['Am', 'Is', 'Are', 'Do'],
    answerIndex: 1,
    explanation: '含 be 动词的疑问句把 be 提前，主语 he 用 Is。'
  }
]

const THIRD_PERSON_SEEDS: GrammarSeed[] = [
  {
    difficulty: 1,
    stem: 'She ___ to school every day.',
    options: ['go', 'goes', 'going', 'gone'],
    answerIndex: 1,
    explanation: '主语 She 是第三人称单数，一般现在时动词需要加 -es，go 变为 goes。'
  },
  {
    difficulty: 1,
    stem: 'Tom ___ his homework at 7 p.m.',
    options: ['do', 'does', 'doing', 'done'],
    answerIndex: 1,
    explanation: 'Tom 是第三人称单数，一般现在时用 does。'
  },
  {
    difficulty: 1,
    stem: 'My sister ___ in Beijing.',
    options: ['live', 'lives', 'living', 'lived'],
    answerIndex: 1,
    explanation: 'My sister 是第三人称单数，动词 live 加 -s 变为 lives。'
  },
  {
    difficulty: 2,
    stem: 'He ___ TV after dinner.',
    options: ['watch', 'watchs', 'watches', 'watching'],
    answerIndex: 2,
    explanation: '以 -ch 结尾的动词加 -es：watch 变为 watches（watchs 是错误拼写）。'
  },
  {
    difficulty: 2,
    stem: 'The dog ___ loudly at night.',
    options: ['bark', 'barks', 'barking', 'barked'],
    answerIndex: 1,
    explanation: 'The dog 是第三人称单数，一般现在时动词加 -s：bark 变为 barks。'
  },
  {
    difficulty: 3,
    stem: '___ she speak English?',
    options: ['Do', 'Does', 'Is', 'Are'],
    answerIndex: 1,
    explanation: '实义动词 speak 的疑问句需要助动词，主语 she 是第三人称单数，用 Does。'
  },
  {
    difficulty: 2,
    stem: 'Amy ___ English every morning.',
    options: ['read', 'reads', 'reading', 'readed'],
    answerIndex: 1,
    explanation: 'Amy 是第三人称单数，一般现在时动词加 -s：reads。'
  },
  {
    difficulty: 3,
    stem: 'Everyone ___ a hobby.',
    options: ['have', 'has', 'having', 'had'],
    answerIndex: 1,
    explanation: 'Everyone 形式上是单数，谓语用 has，这是容易被忽略的考点。'
  }
]

const PRESENT_CONTINUOUS_SEEDS: GrammarSeed[] = [
  {
    difficulty: 1,
    stem: 'I ___ watching TV now.',
    options: ['am', 'is', 'are', 'be'],
    answerIndex: 0,
    explanation: '现在进行时结构为 be + 动词 -ing，主语 I 用 am。'
  },
  {
    difficulty: 2,
    stem: 'They ___ football at the moment.',
    options: ['play', 'plays', 'are playing', 'is playing'],
    answerIndex: 2,
    explanation: 'at the moment 表示此刻，用现在进行时；主语 They 用 are playing。'
  },
  {
    difficulty: 2,
    stem: 'Look! The baby ___.',
    options: ['sleep', 'sleeps', 'is sleeping', 'are sleeping'],
    answerIndex: 2,
    explanation: 'Look! 提示动作正在发生，The baby 是单数，用 is sleeping。'
  },
  {
    difficulty: 2,
    stem: 'She ___ a book right now.',
    options: ['read', 'reads', 'is reading', 'are reading'],
    answerIndex: 2,
    explanation: 'right now 表示此刻正在做，主语 She 用 is reading。'
  },
  {
    difficulty: 3,
    stem: 'We ___ dinner now.',
    options: ['have', 'has', 'are having', 'is having'],
    answerIndex: 2,
    explanation: 'now 表示正在进行，主语 We 用 are having。'
  },
  {
    difficulty: 3,
    stem: 'He ___ his car at the moment.',
    options: ['is washing', 'are washing', 'washes', 'wash'],
    answerIndex: 0,
    explanation: '主语 He 是第三人称单数，现在进行时为 is washing。'
  },
  {
    difficulty: 1,
    stem: 'He ___ a song now.',
    options: ['sing', 'sings', 'is singing', 'are singing'],
    answerIndex: 2,
    explanation: 'now 提示动作正在进行，主语 He 用 is singing。'
  },
  {
    difficulty: 3,
    stem: 'Listen! Someone ___ at the door.',
    options: ['knock', 'knocks', 'is knocking', 'are knocking'],
    answerIndex: 2,
    explanation: 'Listen! 提示此刻正在发生，someone 作主语视为单数，用 is knocking。'
  }
]

const PAST_SIMPLE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 1,
    stem: 'They ___ football yesterday.',
    options: ['play', 'plays', 'played', 'playing'],
    answerIndex: 2,
    explanation: 'yesterday 表示过去，应该使用动词过去式 played。'
  },
  {
    difficulty: 2,
    stem: 'She ___ to the museum last weekend.',
    options: ['go', 'goes', 'went', 'gone'],
    answerIndex: 2,
    explanation: 'last weekend 表示过去，go 的不规则过去式是 went。'
  },
  {
    difficulty: 2,
    stem: 'I ___ my keys this morning.',
    options: ['lose', 'lost', 'loses', 'losing'],
    answerIndex: 1,
    explanation: 'this morning 若是已经过去的时间，用过去式 lost。'
  },
  {
    difficulty: 3,
    stem: 'He ___ a new bike last month.',
    options: ['buy', 'buys', 'bought', 'buying'],
    answerIndex: 2,
    explanation: 'last month 表示过去，buy 的不规则过去式是 bought。'
  },
  {
    difficulty: 1,
    stem: 'We ___ TV last night.',
    options: ['watch', 'watched', 'watching', 'watches'],
    answerIndex: 1,
    explanation: 'last night 表示过去，规则动词 watch 加 -ed 变为 watched。'
  },
  {
    difficulty: 3,
    stem: '___ you finish the report yesterday?',
    options: ['Do', 'Did', 'Was', 'Were'],
    answerIndex: 1,
    explanation: '一般过去时的疑问句用助动词 Did，后面动词还原为原形。'
  },
  {
    difficulty: 2,
    stem: 'The film ___ at eight last night.',
    options: ['start', 'starts', 'started', 'starting'],
    answerIndex: 2,
    explanation: 'last night 表示过去，规则动词 start 加 -ed 变为 started。'
  },
  {
    difficulty: 3,
    stem: 'I ___ him two days ago.',
    options: ['see', 'saw', 'seen', 'seeing'],
    answerIndex: 1,
    explanation: 'two days ago 是明确的过去时间，see 的过去式是 saw。'
  }
]

const PRESENT_PERFECT_SEEDS: GrammarSeed[] = [
  {
    difficulty: 2,
    stem: 'I ___ this movie twice.',
    options: ['saw', 'see', 'have seen', 'had seen'],
    answerIndex: 2,
    explanation: 'twice 表示到现在为止的经历，用现在完成时 have seen。'
  },
  {
    difficulty: 3,
    stem: 'She ___ in Shanghai since 2019.',
    options: ['lives', 'lived', 'has lived', 'is living'],
    answerIndex: 2,
    explanation: 'since 2019 表示从过去持续到现在，用 has lived。'
  },
  {
    difficulty: 3,
    stem: 'They have already ___ the work.',
    options: ['finish', 'finished', 'finishing', 'finishes'],
    answerIndex: 1,
    explanation: '现在完成时结构为 have + 过去分词，finish 的过去分词是 finished。'
  },
  {
    difficulty: 3,
    stem: 'He ___ his homework yet.',
    options: ["doesn't finish", "hasn't finished", "didn't finish", "isn't finishing"],
    answerIndex: 1,
    explanation: 'yet 常用于现在完成时的否定句，结构为 hasn\'t + 过去分词。'
  },
  {
    difficulty: 3,
    stem: 'We ___ each other for ten years.',
    options: ['know', 'knew', 'have known', 'are knowing'],
    answerIndex: 2,
    explanation: 'for ten years 表示持续到现在，用现在完成时 have known。'
  },
  {
    difficulty: 3,
    stem: '___ you ever been to Beijing?',
    options: ['Have', 'Has', 'Did', 'Do'],
    answerIndex: 0,
    explanation: 'ever 表示"曾经"，与现在完成时搭配，主语 you 用 Have。'
  },
  {
    difficulty: 2,
    stem: 'I have ___ my lunch.',
    options: ['eat', 'ate', 'eaten', 'eating'],
    answerIndex: 2,
    explanation: 'have + 过去分词构成现在完成时，eat 的过去分词是 eaten。'
  },
  {
    difficulty: 3,
    stem: 'She has ___ her keys.',
    options: ['lose', 'lost', 'losing', 'loses'],
    answerIndex: 1,
    explanation: 'has + 过去分词构成现在完成时，lose 的过去分词是 lost。'
  }
]

// 语法题库
const SENTENCE_STRUCTURE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 2,
    stem: 'The number of students in our class ___ increasing.',
    options: ['is', 'are', 'were', 'be'],
    answerIndex: 0,
    explanation: '主语中心词是 The number，不是 students，谓语用单数 is。'
  },
  {
    difficulty: 2,
    stem: 'Neither the teacher nor the students ___ aware of the change.',
    options: ['is', 'are', 'was', 'be'],
    answerIndex: 1,
    explanation: 'neither...nor 遵循就近原则，靠近 students，谓语用 are。'
  },
  {
    difficulty: 2,
    stem: 'Each of the proposals ___ carefully reviewed.',
    options: ['was', 'were', 'are', 'be'],
    answerIndex: 0,
    explanation: 'each of + 复数名词作主语时，谓语用单数 was。'
  },
  {
    difficulty: 3,
    stem: 'Not only the students but also the teacher ___ interested.',
    options: ['is', 'are', 'were', 'be'],
    answerIndex: 0,
    explanation: 'not only...but also 遵循就近原则，靠近 teacher，谓语用 is。'
  },
  {
    difficulty: 2,
    stem: 'A large amount of money ___ spent on the project.',
    options: ['was', 'were', 'are', 'be'],
    answerIndex: 0,
    explanation: 'a large amount of + 不可数名词，谓语用单数 was。'
  },
  {
    difficulty: 3,
    stem: 'The police ___ investigating the case.',
    options: ['is', 'are', 'was', 'be'],
    answerIndex: 1,
    explanation: 'police 作主语通常表示复数，谓语用 are。'
  },
  {
    difficulty: 2,
    stem: 'Ten years ___ a long time.',
    options: ['is', 'are', 'were', 'be'],
    answerIndex: 0,
    explanation: '时间、距离、金额作整体看时，谓语用单数 is。'
  },
  {
    difficulty: 2,
    stem: 'The books on the desk ___ mine.',
    options: ['is', 'are', 'was', 'be'],
    answerIndex: 1,
    explanation: '主语中心词是 books，介词短语 on the desk 不影响谓语的数。'
  }
]

const NON_FINITE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 3,
    stem: '___ from the top, the city looks beautiful.',
    options: ['Seen', 'Seeing', 'To see', 'See'],
    answerIndex: 0,
    explanation: 'city 与 see 是被动关系，用过去分词 Seen 作状语。'
  },
  {
    difficulty: 2,
    stem: 'He kept ___ about the problem.',
    options: ['to think', 'thinking', 'thought', 'think'],
    answerIndex: 1,
    explanation: 'keep doing sth 是固定搭配，表示“一直做某事”。'
  },
  {
    difficulty: 3,
    stem: 'The book ___ on the desk is mine.',
    options: ['lying', 'lied', 'lay', 'lain'],
    answerIndex: 0,
    explanation: 'book 与 lie（躺）是主动关系，用现在分词 lying 作定语。'
  },
  {
    difficulty: 3,
    stem: 'She is said ___ abroad.',
    options: ['to study', 'studying', 'studied', 'study'],
    answerIndex: 0,
    explanation: 'be said to do 是固定结构，表示“据说……”。'
  },
  {
    difficulty: 2,
    stem: '___ the news, she burst into tears.',
    options: ['Hearing', 'Heard', 'To hear', 'Hear'],
    answerIndex: 0,
    explanation: 'she 与 hear 是主动关系，用现在分词 Hearing 作状语。'
  },
  {
    difficulty: 2,
    stem: 'I have a lot of homework ___ tonight.',
    options: ['to finish', 'finishing', 'finished', 'finish'],
    answerIndex: 0,
    explanation: 'have sth to do 表示“有某事要做”，用不定式作定语。'
  },
  {
    difficulty: 3,
    stem: 'The problem ___ at the meeting is important.',
    options: ['discussed', 'discussing', 'to discuss', 'discuss'],
    answerIndex: 0,
    explanation: 'problem 与 discuss 是被动关系，用过去分词 discussed 作定语。'
  },
  {
    difficulty: 2,
    stem: 'He avoided ___ the same mistake.',
    options: ['to make', 'making', 'made', 'make'],
    answerIndex: 1,
    explanation: 'avoid doing sth 是固定搭配，avoid 后接动名词。'
  }
]

const RELATIVE_CLAUSE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 2,
    stem: 'The man ___ is talking to the teacher is my father.',
    options: ['who', 'which', 'whose', 'whom'],
    answerIndex: 0,
    explanation: '先行词 man 指人，从句缺主语，用 who。'
  },
  {
    difficulty: 2,
    stem: 'This is the book ___ I bought yesterday.',
    options: ['who', 'which', 'whose', 'where'],
    answerIndex: 1,
    explanation: '先行词 book 指物，从句缺宾语，用 which。'
  },
  {
    difficulty: 3,
    stem: 'The house ___ windows face south is warm.',
    options: ['which', 'whose', 'that', 'where'],
    answerIndex: 1,
    explanation: 'windows 与 house 是所属关系，用 whose 作定语。'
  },
  {
    difficulty: 3,
    stem: 'I still remember the day ___ we first met.',
    options: ['which', 'when', 'where', 'that'],
    answerIndex: 1,
    explanation: '先行词 day 是时间，从句不缺主语或宾语，用关系副词 when。'
  },
  {
    difficulty: 3,
    stem: 'This is the reason ___ he was late.',
    options: ['which', 'why', 'when', 'that'],
    answerIndex: 1,
    explanation: '先行词 reason，从句缺原因状语，用关系副词 why。'
  },
  {
    difficulty: 3,
    stem: 'The city ___ I was born is famous.',
    options: ['which', 'where', 'when', 'that'],
    answerIndex: 1,
    explanation: '先行词 city 是地点，从句不缺主语或宾语，用关系副词 where。'
  },
  {
    difficulty: 3,
    stem: 'All ___ can be done has been done.',
    options: ['what', 'that', 'which', 'who'],
    answerIndex: 1,
    explanation: '先行词是 all 等不定代词时，关系代词只能用 that。'
  },
  {
    difficulty: 3,
    stem: 'This is the best film ___ I have ever seen.',
    options: ['that', 'which', 'who', 'what'],
    answerIndex: 0,
    explanation: '先行词被最高级修饰时，关系代词用 that。'
  }
]

const NOUN_CLAUSE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 3,
    stem: '___ he said at the meeting surprised everyone.',
    options: ['What', 'That', 'Which', 'Whether'],
    answerIndex: 0,
    explanation: '从句缺 said 的宾语，用 What 引导主语从句。'
  },
  {
    difficulty: 3,
    stem: "I don't know ___ he will come or not.",
    options: ['whether', 'if', 'that', 'what'],
    answerIndex: 0,
    explanation: '与 or not 直接连用时，只能用 whether。'
  },
  {
    difficulty: 3,
    stem: 'The fact ___ he passed the exam is true.',
    options: ['that', 'which', 'what', 'whether'],
    answerIndex: 0,
    explanation: '同位语从句解释 fact 的内容，用 that 且 that 不作成分。'
  },
  {
    difficulty: 3,
    stem: '___ we should do next is not decided.',
    options: ['What', 'That', 'Which', 'Whether'],
    answerIndex: 0,
    explanation: '从句缺 do 的宾语，用 What 引导主语从句。'
  },
  {
    difficulty: 2,
    stem: 'It is important ___ we keep a balance.',
    options: ['that', 'what', 'which', 'whether'],
    answerIndex: 0,
    explanation: 'It 作形式主语，真正的主语是 that 引导的主语从句。'
  },
  {
    difficulty: 2,
    stem: 'He asked me ___ I had finished the work.',
    options: ['if', 'that', 'what', 'which'],
    answerIndex: 0,
    explanation: '宾语从句表示“是否”，用 if。'
  },
  {
    difficulty: 3,
    stem: '___ she will accept the offer remains unknown.',
    options: ['Whether', 'If', 'That', 'What'],
    answerIndex: 0,
    explanation: '主语从句位于句首时，只能用 Whether，不能用 If。'
  },
  {
    difficulty: 2,
    stem: 'This is ___ I want to say.',
    options: ['what', 'that', 'which', 'how'],
    answerIndex: 0,
    explanation: '表语从句缺 say 的宾语，用 what。'
  }
]

const ADVERBIAL_CLAUSE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 1,
    stem: '___ it rains tomorrow, we will stay at home.',
    options: ['If', 'Although', 'Because', 'Unless'],
    answerIndex: 0,
    explanation: '条件状语从句用 If，表示“如果”。'
  },
  {
    difficulty: 2,
    stem: '___ he is young, he knows a lot.',
    options: ['Although', 'Because', 'If', 'Unless'],
    answerIndex: 0,
    explanation: '前后是让步关系，用 Although 引导让步状语从句。'
  },
  {
    difficulty: 2,
    stem: 'We will start ___ everyone is here.',
    options: ['as soon as', 'although', 'because', 'unless'],
    answerIndex: 0,
    explanation: 'as soon as 引导时间状语从句，表示“一……就……”。'
  },
  {
    difficulty: 2,
    stem: '___ you work harder, you will fail.',
    options: ['Unless', 'If', 'Although', 'Because'],
    answerIndex: 0,
    explanation: 'Unless = if not，表示“除非你更努力”。'
  },
  {
    difficulty: 2,
    stem: 'He was so tired ___ he fell asleep at once.',
    options: ['that', 'because', 'although', 'unless'],
    answerIndex: 0,
    explanation: 'so...that 引导结果状语从句，表示“如此……以至于”。'
  },
  {
    difficulty: 2,
    stem: '___ I was walking home, I met an old friend.',
    options: ['While', 'Although', 'Unless', 'Because'],
    answerIndex: 0,
    explanation: 'While 引导时间状语从句，表示“当……时”。'
  },
  {
    difficulty: 3,
    stem: 'She spoke loudly ___ everyone could hear her.',
    options: ['so that', 'although', 'because', 'unless'],
    answerIndex: 0,
    explanation: 'so that 引导目的状语从句，表示“以便”。'
  },
  {
    difficulty: 3,
    stem: "___ hard he tried, he couldn't open the door.",
    options: ['However', 'Although', 'Because', 'If'],
    answerIndex: 0,
    explanation: 'However + 形容词/副词，引导让步状语从句，表示“无论多么……”。'
  }
]

const SUBJUNCTIVE_SEEDS: GrammarSeed[] = [
  {
    difficulty: 2,
    stem: 'If I ___ you, I would accept the offer.',
    options: ['am', 'was', 'were', 'be'],
    answerIndex: 2,
    explanation: '与现在事实相反，if 从句中 be 动词用 were。'
  },
  {
    difficulty: 3,
    stem: 'If he ___ earlier, he would have caught the train.',
    options: ['left', 'had left', 'leaves', 'leave'],
    answerIndex: 1,
    explanation: '与过去事实相反，if 从句用 had done。'
  },
  {
    difficulty: 3,
    stem: 'I suggest that he ___ the meeting.',
    options: ['attends', 'attend', 'attended', 'attending'],
    answerIndex: 1,
    explanation: 'suggest that + (should) do，从句谓语用动词原形 attend。'
  },
  {
    difficulty: 3,
    stem: 'It is necessary that everyone ___ present.',
    options: ['is', 'be', 'was', 'being'],
    answerIndex: 1,
    explanation: 'It is necessary that + (should) be，从句用动词原形 be。'
  },
  {
    difficulty: 2,
    stem: 'I wish I ___ more time to prepare.',
    options: ['have', 'had', 'have had', 'will have'],
    answerIndex: 1,
    explanation: 'wish 后与现在事实相反，用过去式 had。'
  },
  {
    difficulty: 3,
    stem: 'If it ___ tomorrow, we would cancel the trip.',
    options: ['rains', 'rained', 'were to rain', 'would rain'],
    answerIndex: 2,
    explanation: '与将来事实相反，if 从句可用 were to do。'
  },
  {
    difficulty: 3,
    stem: 'He talks as if he ___ everything.',
    options: ['knows', 'knew', 'know', 'had known'],
    answerIndex: 1,
    explanation: 'as if 从句与现在事实相反，用过去式 knew。'
  },
  {
    difficulty: 3,
    stem: 'But for your help, I ___ the problem.',
    options: ["couldn't solve", "couldn't have solved", "can't solve", "won't solve"],
    answerIndex: 1,
    explanation: 'but for 表示与过去事实相反，主句用 couldn\'t have done。'
  }
]

const GRAMMAR_EXERCISES: Exercise[] = []

function appendExercises(target: Exercise[], items: Exercise[]): void {
  for (let i = 0; i < items.length; i++) {
    target.push(items[i])
  }
}

appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_VERB_BASE, VERB_BASE_SEEDS, 'vb'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_THIRD_PERSON, THIRD_PERSON_SEEDS, 'tps'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_PRESENT_CONTINUOUS, PRESENT_CONTINUOUS_SEEDS, 'pc'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_PAST_SIMPLE, PAST_SIMPLE_SEEDS, 'ps'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_PRESENT_PERFECT, PRESENT_PERFECT_SEEDS, 'pp'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_SENTENCE_STRUCTURE, SENTENCE_STRUCTURE_SEEDS, 'ss'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_NON_FINITE, NON_FINITE_SEEDS, 'nf'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_RELATIVE_CLAUSE, RELATIVE_CLAUSE_SEEDS, 'rc'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_NOUN_CLAUSE, NOUN_CLAUSE_SEEDS, 'nc'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_ADVERBIAL_CLAUSE, ADVERBIAL_CLAUSE_SEEDS, 'ac'))
appendExercises(GRAMMAR_EXERCISES, toExercises(GRAMMAR_SUBJUNCTIVE, SUBJUNCTIVE_SEEDS, 'sj'))

// 生成 + 三层校验：静态题先入题库，生成器以它们为去重基线，
// 通过校验的新题再追加进来。整个流程在模块初始化时完成，确定性、离线可用。
const STATIC_IDS: string[] = []
const STATIC_STEMS: string[] = []
for (let i = 0; i < GRAMMAR_EXERCISES.length; i++) {
  STATIC_IDS.push(GRAMMAR_EXERCISES[i].id)
  STATIC_STEMS.push(GRAMMAR_EXERCISES[i].stem)
}

const GENERATION_RESULT = generateGrammarExercises(STATIC_IDS, STATIC_STEMS)
let generationReport: GenerationReport = GENERATION_RESULT.report

for (let i = 0; i < GENERATION_RESULT.items.length; i++) {
  const item = GENERATION_RESULT.items[i]
  GRAMMAR_EXERCISES.push({
    id: item.id,
    knowledgePointId: item.knowledgePointId,
    difficulty: item.difficulty,
    stem: item.stem,
    options: item.options,
    answerIndex: item.answerIndex,
    explanation: item.explanation,
    estimatedSeconds: item.estimatedSeconds
  })
}

// 供报告页展示"生成了多少、拒了多少、为什么拒"
export function getGenerationReport(): GenerationReport {
  return generationReport
}

/** 取单词所属词书；找不到时回退到学术词书 */
function topicOfWord(word: string): VocabTopic {
  for (let i = 0; i < VOCAB_TOPICS.length; i++) {
    const topic = VOCAB_TOPICS[i]
    for (let j = 0; j < topic.words.length; j++) {
      if (topic.words[j].word === word) {
        return topic
      }
    }
  }
  return VOCAB_TOPICS[0]
}

/** 把正确答案放到指定下标，其余位置依次填干扰项 */
function buildOptions(correct: string, distractors: string[], answerIndex: number): string[] {
  const options: string[] = []
  let cursor: number = 0
  for (let position = 0; position < 4; position++) {
    if (position === answerIndex) {
      options.push(correct)
    } else {
      options.push(distractors[cursor])
      cursor++
    }
  }
  return options
}

function isAsciiLetter(ch: string): boolean {
  return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

/**
 * 构造一道"看词辨义 / 看义辨词"词汇题。
 * 干扰项优先取同一本词书内的词，避免学术词和短语动词混在一起造成送分。
 * 规则固定：全局下标 i % 3 === 0 为"看义辨词"，答案位置为 i % 4，保证可复现。
 */
function buildVocabularyExercise(index: number): Exercise {
  const item: WordItem = ALL_VOCABULARY_WORDS[index]
  const topic: VocabTopic = topicOfWord(item.word)
  const total: number = topic.words.length
  const offsetA: number = (index + 1) % total
  const offsetB: number = (index + 3) % total
  const offsetC: number = (index + 7) % total

  const reverse: boolean = index % 3 === 0
  const correct: string = reverse ? item.word : item.meaning
  const distractors: string[] = reverse
    ? [
      topic.words[offsetA].word,
      topic.words[offsetB].word,
      topic.words[offsetC].word
    ]
    : [
      topic.words[offsetA].meaning,
      topic.words[offsetB].meaning,
      topic.words[offsetC].meaning
    ]

  const answerIndex: number = index % 4
  return {
    id: 'vocab-' + index + (reverse ? '-meaning' : '-word'),
    knowledgePointId: VOCAB_ACADEMIC_CORE,
    topicId: topic.id,
    difficulty: index % 3 === 0 ? 2 : 1,
    stem: reverse
      ? '「' + item.meaning + '」对应的单词是？'
      : '单词「' + item.word + '」最接近的意思是？',
    options: buildOptions(correct, distractors, answerIndex),
    answerIndex: answerIndex,
    explanation: item.word + ' ' + item.phonetic + '：' + item.meaning +
      '\n例句：' + item.example + '\n' + item.translation,
    estimatedSeconds: 25
  }
}

/**
 * 构造一道"例句选词填空"题：把例句中的目标词挖空，四个选项来自同一本词书。
 * 如果例句里找不到完整的目标词（例如只出现变形），则跳过，绝不硬造。
 */
function buildClozeExercise(index: number): Exercise | undefined {
  const item: WordItem = ALL_VOCABULARY_WORDS[index]
  const topic: VocabTopic = topicOfWord(item.word)
  const sentence: string = item.example
  const lowerSentence: string = sentence.toLowerCase()
  const lowerWord: string = item.word.toLowerCase()
  const pos: number = lowerSentence.indexOf(lowerWord)
  if (pos < 0) {
    return undefined
  }
  const before: string = pos === 0 ? ' ' : lowerSentence.charAt(pos - 1)
  const afterPos: number = pos + lowerWord.length
  const after: string = afterPos >= lowerSentence.length ? ' ' : lowerSentence.charAt(afterPos)
  if (isAsciiLetter(before) || isAsciiLetter(after)) {
    return undefined
  }

  const total: number = topic.words.length
  const offsetA: number = (index + 2) % total
  const offsetB: number = (index + 5) % total
  const offsetC: number = (index + 9) % total
  const distractors: string[] = [
    topic.words[offsetA].word,
    topic.words[offsetB].word,
    topic.words[offsetC].word
  ]
  const blanked: string = sentence.substring(0, pos) + '______' + sentence.substring(afterPos)
  const answerIndex: number = (index + 2) % 4

  return {
    id: 'vocab-cloze-' + index,
    knowledgePointId: VOCAB_ACADEMIC_CORE,
    topicId: topic.id,
    difficulty: 3,
    stem: '选词填空：' + blanked,
    options: buildOptions(item.word, distractors, answerIndex),
    answerIndex: answerIndex,
    explanation: item.word + ' ' + item.phonetic + '：' + item.meaning +
      '\n例句：' + item.example + '\n' + item.translation,
    estimatedSeconds: 30
  }
}

/**
 * 构造一道"例句翻译"题：给英文例句，选最接近的中文意思。
 * 与"看词辨义"不同，它考的是把词放回句子后的理解，适合阅读前的热身。
 */
function buildTranslationExercise(index: number): Exercise {
  const item: WordItem = ALL_VOCABULARY_WORDS[index]
  const topic: VocabTopic = topicOfWord(item.word)
  const total: number = topic.words.length
  const offsetA: number = (index + 4) % total
  const offsetB: number = (index + 8) % total
  const offsetC: number = (index + 12) % total
  const distractors: string[] = [
    topic.words[offsetA].translation,
    topic.words[offsetB].translation,
    topic.words[offsetC].translation
  ]
  const answerIndex: number = (index + 1) % 4
  return {
    id: 'vocab-sentence-' + index,
    knowledgePointId: VOCAB_ACADEMIC_CORE,
    topicId: topic.id,
    difficulty: 2,
    stem: '「' + item.example + '」最接近的意思是？',
    options: buildOptions(item.translation, distractors, answerIndex),
    answerIndex: answerIndex,
    explanation: item.word + ' ' + item.phonetic + '：' + item.meaning +
      '\n例句：' + item.example + '\n' + item.translation,
    estimatedSeconds: 30
  }
}

// 惰性生成词汇题，避免每次调用都重新构造
let vocabularyCache: Exercise[] | undefined = undefined

function getVocabularyExercises(): Exercise[] {
  if (vocabularyCache !== undefined) {
    return vocabularyCache
  }
  const list: Exercise[] = []
  for (let i = 0; i < ALL_VOCABULARY_WORDS.length; i++) {
    list.push(buildVocabularyExercise(i))
    list.push(buildTranslationExercise(i))
    const cloze = buildClozeExercise(i)
    if (cloze !== undefined) {
      list.push(cloze)
    }
  }
  vocabularyCache = list
  return list
}

/** 按词书取词汇题；不传 topicId 时返回全部词书 */
export function getVocabularyExercisesByTopic(topicId: string): Exercise[] {
  const all: Exercise[] = getVocabularyExercises()
  if (topicId.length === 0) {
    return all
  }
  const result: Exercise[] = []
  for (let i = 0; i < all.length; i++) {
    if (all[i].topicId === topicId) {
      result.push(all[i])
    }
  }
  return result
}

/* ---------------------------------------------------------------------------
 * 外部题库：用户在"我的题库"里粘贴 JSON 导入的题目
 *
 * 单独放一个数组，不改内置题库：
 *   · 智能处方与自由练习都能取到导入题；
 *   · 清空导入题时只清这个数组，内置题不受影响；
 *   · id 以 ext- 开头，避免和内置题、生成题冲突。
 * ------------------------------------------------------------------------- */

let EXTERNAL_EXERCISES: Exercise[] = []

/** 注册/替换外部题库（启动时从 Preferences 载入，导入后立即刷新） */
export function registerExternalExercises(list: Exercise[]): void {
  EXTERNAL_EXERCISES = list
}

/** 当前导入的外部题目 */
export function getExternalExercises(): Exercise[] {
  return EXTERNAL_EXERCISES
}

/** 外部题库题量 */
export function getExternalExerciseCount(): number {
  return EXTERNAL_EXERCISES.length
}

/**
 * 是否允许进入默认练习池（P1-03）。
 * 内置题没有 auditStatus（发版整批审核）；导入题/生成题必须 reviewed。
 */
export function isApprovedForPractice(exercise: Exercise): boolean {
  return exercise.auditStatus === undefined || exercise.auditStatus === 'reviewed'
}

/** 待审核题量：导入题 + 生成题中未审核的部分 */
export function getPendingReviewCount(): number {
  let pending = 0
  for (let i = 0; i < LLM_GENERATED_EXERCISES.length; i++) {
    if (!isApprovedForPractice(LLM_GENERATED_EXERCISES[i])) {
      pending++
    }
  }
  for (let i = 0; i < EXTERNAL_EXERCISES.length; i++) {
    if (!isApprovedForPractice(EXTERNAL_EXERCISES[i])) {
      pending++
    }
  }
  return pending
}

/** 取某个知识点下的全部题目（内置题 + 大模型离线生成的题） */
export function getExercisesForKnowledgePoint(knowledgePointId: string): Exercise[] {
  const result: Exercise[] = []
  if (knowledgePointId === VOCAB_ACADEMIC_CORE) {
    const vocab: Exercise[] = getVocabularyExercises()
    for (let i = 0; i < vocab.length; i++) {
      result.push(vocab[i])
    }
  } else {
    for (let i = 0; i < GRAMMAR_EXERCISES.length; i++) {
      if (GRAMMAR_EXERCISES[i].knowledgePointId === knowledgePointId) {
        result.push(GRAMMAR_EXERCISES[i])
      }
    }
  }

  for (let i = 0; i < LLM_GENERATED_EXERCISES.length; i++) {
    const item = LLM_GENERATED_EXERCISES[i]
    // 未审核的生成题不进入正式练习池
    if (item.knowledgePointId === knowledgePointId && isApprovedForPractice(item)) {
      result.push(item)
    }
  }
  for (let i = 0; i < EXTERNAL_EXERCISES.length; i++) {
    const item = EXTERNAL_EXERCISES[i]
    // 未审核的导入题不进入正式练习池
    if (item.knowledgePointId === knowledgePointId && isApprovedForPractice(item)) {
      result.push(item)
    }
  }
  return result
}

// 按 id 查询题目
export function getExerciseById(exerciseId: string): Exercise | undefined {
  for (let i = 0; i < GRAMMAR_EXERCISES.length; i++) {
    if (GRAMMAR_EXERCISES[i].id === exerciseId) {
      return GRAMMAR_EXERCISES[i]
    }
  }
  const vocab: Exercise[] = getVocabularyExercises()
  for (let i = 0; i < vocab.length; i++) {
    if (vocab[i].id === exerciseId) {
      return vocab[i]
    }
  }
  for (let i = 0; i < LLM_GENERATED_EXERCISES.length; i++) {
    if (LLM_GENERATED_EXERCISES[i].id === exerciseId) {
      return LLM_GENERATED_EXERCISES[i]
    }
  }
  for (let i = 0; i < EXTERNAL_EXERCISES.length; i++) {
    if (EXTERNAL_EXERCISES[i].id === exerciseId) {
      return EXTERNAL_EXERCISES[i]
    }
  }
  return undefined
}

// 题库总题量，用于报告与自检
export function getExerciseBankSize(): number {
  return GRAMMAR_EXERCISES.length + getVocabularyExercises().length +
    LLM_GENERATED_EXERCISES.length + EXTERNAL_EXERCISES.length
}

/** 全部题干，供导入题库做去重 */
export function getAllExerciseStems(): string[] {
  const stems: string[] = []
  for (let i = 0; i < GRAMMAR_EXERCISES.length; i++) {
    stems.push(GRAMMAR_EXERCISES[i].stem)
  }
  const vocab: Exercise[] = getVocabularyExercises()
  for (let i = 0; i < vocab.length; i++) {
    stems.push(vocab[i].stem)
  }
  for (let i = 0; i < LLM_GENERATED_EXERCISES.length; i++) {
    stems.push(LLM_GENERATED_EXERCISES[i].stem)
  }
  for (let i = 0; i < EXTERNAL_EXERCISES.length; i++) {
    stems.push(EXTERNAL_EXERCISES[i].stem)
  }
  return stems
}
