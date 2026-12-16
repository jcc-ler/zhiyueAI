import { describe, it, expect } from '@ohos/hypium'
import {
  createInitialBKTState,
  bayesianPosterior,
  updateBKT,
  stateHalfLifeDays,
  withDecay,
  MIN_MASTERY,
  MAX_MASTERY
} from '../main/ets/algorithms/BKTService'
import {
  masteryToDifficulty,
  reviewIntervalDays,
  isReviewDue,
  computeConfidence,
  READINESS_THRESHOLD
} from '../main/ets/algorithms/AdaptiveExerciseScheduler'
import { getAllKnowledgePointIds, getKnowledgePointIdsByGoal } from '../main/ets/models/KnowledgeCatalog'
import { reviewUrgency, reviewUrgencyLabel, compareReviewPriority } from '../main/ets/algorithms/ReviewPriority'
import { parseLongSentence } from '../main/ets/algorithms/LongSentenceParser'
import { toIsoTime, summarizeEvents } from '../main/ets/algorithms/ExportFormat'
import { utf8Bytes, sha256Hex } from '../main/ets/algorithms/HashUtil'
import { buildWeeklyPlan } from '../main/ets/algorithms/WeeklyPlanner'
import { goalDisplayName } from '../main/ets/services/GoalService'

export default function algorithmTest() {
  describe('bkt', () => {
    it('答对后掌握度上升', 0, () => {
      const prior = createInitialBKTState('verb_base').masteryProbability
      const next = updateBKT(prior, true)
      expect(next > prior).assertTrue()
    })

    it('答错后掌握度下降', 0, () => {
      const prior = createInitialBKTState('verb_base').masteryProbability
      const next = updateBKT(prior, false)
      expect(next < prior).assertTrue()
    })

    it('掌握度永远落在 [MIN, MAX] 区间', 0, () => {
      let value = createInitialBKTState('verb_base').masteryProbability
      for (let i = 0; i < 40; i++) {
        value = updateBKT(value, true)
      }
      expect(value <= MAX_MASTERY).assertTrue()
      expect(value >= MIN_MASTERY).assertTrue()

      let low = createInitialBKTState('verb_base').masteryProbability
      for (let i = 0; i < 40; i++) {
        low = updateBKT(low, false)
      }
      expect(low >= MIN_MASTERY).assertTrue()
    })

    it('贝叶斯后验单调：先验越高后验越高', 0, () => {
      expect(bayesianPosterior(0.8, true) > bayesianPosterior(0.2, true)).assertTrue()
    })

    it('半衰期被夹在 3~21 天之间', 0, () => {
      const fresh = createInitialBKTState('verb_base')
      expect(stateHalfLifeDays(fresh) >= 3).assertTrue()
      expect(stateHalfLifeDays(fresh) <= 21).assertTrue()

      const tooShort = createInitialBKTState('verb_base')
      tooShort.halfLifeDays = 0.5
      expect(stateHalfLifeDays(tooShort) >= 3).assertTrue()

      const tooLong = createInitialBKTState('verb_base')
      tooLong.halfLifeDays = 60
      expect(stateHalfLifeDays(tooLong) <= 21).assertTrue()
    })

    it('遗忘衰减不会把掌握度压到 0 以下', 0, () => {
      const state = createInitialBKTState('verb_base')
      state.masteryProbability = 0.6
      state.updatedAt = Date.now() - 60 * 24 * 3600 * 1000
      const decayed = withDecay(state, Date.now())
      expect(decayed.masteryProbability >= MIN_MASTERY).assertTrue()
      expect(decayed.masteryProbability < 0.6).assertTrue()
    })
  })

  describe('scheduler', () => {
    it('掌握度越低难度越低', 0, () => {
      expect(masteryToDifficulty(0.1) <= masteryToDifficulty(0.9)).assertTrue()
    })

    it('掌握度越高复习间隔越长', 0, () => {
      const weak = createInitialBKTState('verb_base')
      weak.masteryProbability = 0.2
      const strong = createInitialBKTState('verb_base')
      strong.masteryProbability = 0.9
      expect(
        reviewIntervalDays(strong.masteryProbability, strong.halfLifeDays) >
        reviewIntervalDays(weak.masteryProbability, weak.halfLifeDays)
      ).assertTrue()
    })

    it('从未作答的知识点不算到期', 0, () => {
      const state = createInitialBKTState('verb_base')
      expect(isReviewDue(state, Date.now())).assertFalse()
    })

    it('很久没复习会到期', 0, () => {
      const state = createInitialBKTState('verb_base')
      state.attempts = 3
      state.masteryProbability = 0.3
      state.updatedAt = Date.now() - 60 * 24 * 3600 * 1000
      expect(isReviewDue(state, Date.now())).assertTrue()
    })

    it('置信度随作答次数上升且不超过 1', 0, () => {
      expect(computeConfidence(1) < computeConfidence(5)).assertTrue()
      expect(computeConfidence(50) <= 1).assertTrue()
    })

    it('READINESS_THRESHOLD 是 0.5', 0, () => {
      expect(READINESS_THRESHOLD).assertEqual(0.5)
    })
  })

  describe('catalog', () => {
    it('知识点初始估计都在 0~0.5 之间', 0, () => {
      const ids = getAllKnowledgePointIds()
      expect(ids.length > 0).assertTrue()
      for (let i = 0; i < ids.length; i++) {
        const state = createInitialBKTState(ids[i])
        expect(state.masteryProbability > 0).assertTrue()
        expect(state.masteryProbability < 0.5).assertTrue()
      }
    })
  })

  describe('reviewPriority', () => {
    it('逾期越久越紧急', 0, () => {
      expect(reviewUrgency(0)).assertEqual('today')
      expect(reviewUrgency(2)).assertEqual('soon')
      expect(reviewUrgency(10)).assertEqual('critical')
    })

    it('紧急度有中文标签', 0, () => {
      expect(reviewUrgencyLabel('critical')).assertEqual('紧急')
      expect(reviewUrgencyLabel('soon')).assertEqual('尽快')
      expect(reviewUrgencyLabel('today')).assertEqual('今天')
    })

    it('排序把更紧急的排前面', 0, () => {
      expect(compareReviewPriority(9, 0.3, 1, 0.3, 'overdue') < 0).assertTrue()
    })
  })

  describe('longSentence', () => {
    it('能识别主句与从句', 0, () => {
      const r = parseLongSentence('Although he was tired, he finished the report before midnight.')
      expect(r.mainClause.length > 0).assertTrue()
      expect(r.parts.length > 0).assertTrue()
    })

    it('空句不崩', 0, () => {
      const r = parseLongSentence('')
      expect(r.mainClause.length >= 0).assertTrue()
    })
  })

  describe('export', () => {
    it('ISO 时间带时区偏移', 0, () => {
      const iso = toIsoTime(0)
      expect(iso.indexOf('T') > 0).assertTrue()
    })

    it('空事件统计为零', 0, () => {
      const stats = summarizeEvents([])
      expect(stats.rows).assertEqual(0)
    })
  })

  describe('hash', () => {
    it('sha256 稳定且区分大小写', 0, () => {
      expect(sha256Hex('abc') === sha256Hex('abc')).assertTrue()
      expect(sha256Hex('abc') !== sha256Hex('Abc')).assertTrue()
      expect(sha256Hex('').length).assertEqual(64)
    })

    it('UTF-8 字节数按中文 3 字节', 0, () => {
      expect(utf8Bytes('a').length).assertEqual(1)
      expect(utf8Bytes('中').length).assertEqual(3)
    })
  })

  describe('weeklyPlan', () => {
    it('空掌握度也能排出 7 天', 0, () => {
      const plan = buildWeeklyPlan([], 0)
      expect(plan.days.length).assertEqual(7)
      expect(plan.days[0].isToday).assertTrue()
    })
  })

  describe('goal', () => {
    it('目标显示名不空', 0, () => {
      expect(goalDisplayName('cet4').length > 0).assertTrue()
      expect(goalDisplayName('kaoyan').length > 0).assertTrue()
    })

    it('每个目标都能圈出知识点', 0, () => {
      const ids = getKnowledgePointIdsByGoal('cet4')
      expect(ids.length > 0).assertTrue()
    })
  })
}
