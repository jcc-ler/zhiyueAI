/**
 * 知跃 AI - 知识图谱
 *
 * 这一版不再是"卡片列表"，而是真正的依赖图：
 *   · 节点按前置层级分层排布（基础 → 进阶 → 高阶）
 *   · 连线表示前置依赖，前置未达标时连线变琥珀色
 *   · 节点颜色表示掌握度，点击节点直接进入该知识点的定向练习
 *   · "全部知识点"列表点击可查看详情
 *   · 算法推荐的"下一个该练的知识点"会高亮，若它被前置卡住，
 *     高亮的是它的前置（和练习页的处方逻辑保持一致）
 */

import { router } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { requestPracticeMode, loadWrongBook } from '../services/PracticeService'
import {
  KnowledgePoint,
  KNOWLEDGE_POINTS,
  getKnowledgePointById,
  getKnowledgePointName,
  getAllKnowledgePointIds
} from '../models/KnowledgeCatalog'
import { BKTState, getBKTStates } from '../algorithms/BKTService'
import {
  READINESS_THRESHOLD,
  WeaknessReport,
  diagnoseWeaknesses
} from '../algorithms/AdaptiveExerciseScheduler'
import {
  GraphLayoutResult,
  layoutKnowledgeGraph
} from '../algorithms/GraphLayout'
import { BottomNav } from '../components/BottomNav'
import { WrongRecord } from '../models/LearningModels'

// 12 个知识点自动分层；节点尺寸固定，画布宽高由布局结果决定
const NODE_WIDTH: number = 60
const NODE_HEIGHT: number = 46
const GRAPH_LAYOUT: GraphLayoutResult = layoutKnowledgeGraph(
  KNOWLEDGE_POINTS, NODE_WIDTH, NODE_HEIGHT
)

interface GraphNode {
  id: string
  shortName: string
  fullName: string
  mastery: number
  target: number
  attempts: number
  x: number
  y: number
  prereqReady: boolean
  blockedById: string
  recommended: boolean
}

interface EdgePath {
  fromId: string
  toId: string
  x1: number
  y1: number
  x2: number
  y2: number
  color: ResourceColor
}

@Entry
@Component
struct KnowledgeGraph {
  @State nodes: GraphNode[] = []
  @State edgePaths: EdgePath[] = []
  @State selectedId: string = ''
  // 每个知识点的错题数：图谱一眼看出“这里攒了多少错题”
  @State wrongCounts: Map<string, number> = new Map<string, number>()
  @State averageMastery: number = 0
  @State loading: boolean = true
  @State recommendedName: string = ''
  @State summary: string = ''
  @State canvasWidth: number = GRAPH_LAYOUT.width
  @State canvasHeight: number = GRAPH_LAYOUT.height
  @State recommendedKnowledgePointId: string = ''
  // P1-01：局部聚焦（只看某个知识点的前置依赖链）与"练习后变化高亮"
  @State focusMode: boolean = false
  @State changedIds: string[] = []
  // 上一次的掌握度快照：用于算出"这次练习后哪些节点变了"
  private lastMastery: Record<string, number> = {}

  aboutToAppear(): void {
    this.loadGraph()
    this.loadWrongCounts()
  }

  // 从练习页返回时刷新掌握度，避免图谱停留在旧数据
  onPageShow(): void {
    this.loadGraph()
    this.loadWrongCounts()
  }

  private startTargetPractice(knowledgePointId: string): void {
    if (knowledgePointId === '') {
      return
    }

    requestPracticeMode('target:' + knowledgePointId)

    router.pushUrl({
      url: 'pages/Practice'
    })
  }

  private async loadGraph(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const states: BKTState[] = await getBKTStates(context, getAllKnowledgePointIds())
      const reports: WeaknessReport[] = diagnoseWeaknesses(states, Date.now())

      // 推荐节点：优先级最高的知识点；若它被前置卡住，则推荐它的前置
      let recommendedId = ''
      let recommendedName = ''
      if (reports.length > 0) {
        const top = reports[0]
        if (top.blockingPrerequisiteId !== '') {
          recommendedId = top.blockingPrerequisiteId
          recommendedName = getKnowledgePointName(recommendedId) +
            '（为「' + top.name + '」打基础）'
        } else {
          recommendedId = top.knowledgePointId
          recommendedName = top.name
        }
      }

      const nodes: GraphNode[] = []
      let sum = 0
      for (let i = 0; i < GRAPH_LAYOUT.slots.length; i++) {
        const slot = GRAPH_LAYOUT.slots[i]
        const point = getKnowledgePointById(slot.id)
        if (point === undefined) {
          continue
        }
        let mastery = point.parameters.initialMastery
        let attempts = 0
        for (let s = 0; s < states.length; s++) {
          if (states[s].knowledgePointId === point.id) {
            mastery = states[s].masteryProbability
            attempts = states[s].attempts
          }
        }
        sum += mastery

        // 前置就绪度
        let prereqReady = true
        let blockedById = ''
        for (let p = 0; p < point.prerequisiteIds.length; p++) {
          const preId = point.prerequisiteIds[p]
          let preMastery = 0.2
          for (let s = 0; s < states.length; s++) {
            if (states[s].knowledgePointId === preId) {
              preMastery = states[s].masteryProbability
            }
          }
          if (preMastery < READINESS_THRESHOLD) {
            prereqReady = false
            blockedById = preId
          }
        }

        nodes.push({
          id: point.id,
          shortName: point.shortName,
          fullName: point.name,
          mastery: mastery,
          target: point.targetMastery,
          attempts: attempts,
          x: slot.x,
          y: slot.y,
          prereqReady: prereqReady,
          blockedById: blockedById,
          recommended: point.id === recommendedId
        })
      }

      this.nodes = nodes

      const edgePaths: EdgePath[] = []
      for (let e = 0; e < GRAPH_LAYOUT.edges.length; e++) {
        const edge = GRAPH_LAYOUT.edges[e]
        let from: GraphNode | undefined = undefined
        let to: GraphNode | undefined = undefined
        for (let n = 0; n < nodes.length; n++) {
          if (nodes[n].id === edge.fromId) {
            from = nodes[n]
          }
          if (nodes[n].id === edge.toId) {
            to = nodes[n]
          }
        }
        if (from !== undefined && to !== undefined) {
          edgePaths.push({
            fromId: edge.fromId,
            toId: edge.toId,
            x1: from.x + NODE_WIDTH / 2,
            y1: from.y + NODE_HEIGHT,
            x2: to.x + NODE_WIDTH / 2,
            y2: to.y,
            color: to.prereqReady ? $r('app.color.c_border_soft') : $r('app.color.c_graph_edge')
          })
        }
      }
      this.edgePaths = edgePaths

      // 练习后变化：与上一次快照比较，掌握度变化超过 0.1% 的节点高亮
      const changed: string[] = []
      for (let i = 0; i < nodes.length; i++) {
        const previous = this.lastMastery[nodes[i].id]
        if (previous !== undefined && Math.abs(previous - nodes[i].mastery) > 0.001) {
          changed.push(nodes[i].id)
        }
        this.lastMastery[nodes[i].id] = nodes[i].mastery
      }
      this.changedIds = changed

      this.canvasWidth = GRAPH_LAYOUT.width
      this.canvasHeight = GRAPH_LAYOUT.height
      this.averageMastery = nodes.length === 0 ? 0 : sum / nodes.length
      this.recommendedName = recommendedName
      this.recommendedKnowledgePointId = recommendedId
      this.summary = '平均掌握度 ' + (this.averageMastery * 100).toFixed(0) + '%'
      this.loading = false
    } catch (err) {
      console.error('知识图谱加载失败：' + JSON.stringify(err))
      this.loading = false
    }
  }

  private nodeById(id: string): GraphNode | undefined {
    for (let i = 0; i < this.nodes.length; i++) {
      if (this.nodes[i].id === id) {
        return this.nodes[i]
      }
    }
    return undefined
  }

  // 节点底色：按掌握度分档
  private nodeBackground(node: GraphNode): ResourceColor {
    if (!node.prereqReady) {
      return $r('app.color.c_warn_soft')
    }
    if (node.attempts === 0) {
      return $r('app.color.c_chip')
    }
    if (node.mastery >= node.target) {
      return $r('app.color.c_option_correct')
    }
    if (node.mastery < 0.4) {
      return $r('app.color.c_option_wrong')
    }
    if (node.mastery < 0.65) {
      return $r('app.color.c_warn_soft')
    }
    return $r('app.color.c_option_picked')
  }

  private nodeTextColor(node: GraphNode): ResourceColor {
    if (node.attempts === 0) {
      return $r('app.color.c_text_secondary')
    }
    if (node.mastery >= node.target) {
      return $r('app.color.c_success')
    }
    if (node.mastery < 0.4) {
      return $r('app.color.c_danger')
    }
    if (node.mastery < 0.65) {
      return $r('app.color.c_warn_deep')
    }
    return $r('app.color.c_primary')
  }

  private statusText(node: GraphNode): string {
    // P1-01：四类状态互斥，便于一眼区分"还没学"和"被前置卡住"
    if (!node.prereqReady) {
      return '前置阻塞'
    }
    if (node.attempts === 0) {
      return '待学习'
    }
    if (node.mastery >= node.target) {
      return '已掌握'
    }
    return '学习中'
  }

  private isChanged(nodeId: string): boolean {
    return this.changedIds.indexOf(nodeId) >= 0
  }

  // 局部聚焦：只保留选中节点及其前置链（递归向上），其它节点隐藏
  private visibleNodes(): GraphNode[] {
    if (!this.focusMode || this.selectedId === '') {
      return this.nodes
    }
    const keep: string[] = []
    const stack: string[] = [this.selectedId]
    while (stack.length > 0) {
      const id = stack.pop() as string
      if (keep.indexOf(id) >= 0) {
        continue
      }
      keep.push(id)
      const point = getKnowledgePointById(id)
      if (point === undefined) {
        continue
      }
      for (let i = 0; i < point.prerequisiteIds.length; i++) {
        stack.push(point.prerequisiteIds[i])
      }
    }
    const result: GraphNode[] = []
    for (let i = 0; i < this.nodes.length; i++) {
      if (keep.indexOf(this.nodes[i].id) >= 0) {
        result.push(this.nodes[i])
      }
    }
    return result
  }

  private visibleEdges(): EdgePath[] {
    if (!this.focusMode || this.selectedId === '') {
      return this.edgePaths
    }
    const visible = this.visibleNodes()
    const ids: string[] = []
    for (let i = 0; i < visible.length; i++) {
      ids.push(visible[i].id)
    }
    const result: EdgePath[] = []
    for (let i = 0; i < this.edgePaths.length; i++) {
      const edge = this.edgePaths[i]
      if (ids.indexOf(edge.fromId) >= 0 && ids.indexOf(edge.toId) >= 0) {
        result.push(edge)
      }
    }
    return result
  }

  // 二级页入场/退场：淡入 + 上移，避免"硬切"的突兀感
  pageTransition() {
    PageTransitionEnter({ duration: 260, curve: Curve.EaseOut })
      .opacity(0)
      .translate({ y: 14 })
    PageTransitionExit({ duration: 220, curve: Curve.EaseIn })
      .opacity(0)
      .translate({ y: 6 })
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 14 }) {
          Row() {
            Text('‹')
              .fontSize(32)
              .fontColor($r('app.color.c_text_primary'))
              .onClick(() => router.back())

            Text('知识图谱')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))
              .margin({ left: 12 })
          }
          .width('100%')

          Column({ space: 6 }) {

            Text('知识点依赖与掌握度')
              .fontSize(23)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.c_text_primary'))

            Text(this.summary + ' · 节点颜色越暖表示越需要补')
              .fontSize(12)
              .fontColor($r('app.color.c_text_secondary'))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          if (this.loading) {
            Column() {
              LoadingProgress()
                .width(40)
                .height(40)
                .color($r('app.color.c_primary'))
            }
            .width('100%')
            .height(240)
            .justifyContent(FlexAlign.Center)
          } else {
            // 依赖图：坐标由 GraphLayout 按前置深度自动计算
            if (GRAPH_LAYOUT.width > 340) {
              Text('← 左右滑动查看完整图谱 →')
                .fontSize(10)
                .fontColor($r('app.color.c_text_muted'))
                .width('100%')
                .textAlign(TextAlign.Center)
            }

            Scroll() {
              Stack() {
                // 先画连线，保证节点盖在线上
                ForEach(this.visibleEdges(), (edge: EdgePath) => {
                  this.Edge(edge.x1, edge.y1, edge.x2, edge.y2, edge.color)
                }, (edge: EdgePath) => 'edge-' + edge.fromId + '-' + edge.toId)

                // 节点
                ForEach(this.visibleNodes(), (node: GraphNode) => {
                  Column({ space: 2 }) {
                    Text(node.shortName)
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.nodeTextColor(node))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    Text((node.mastery * 100).toFixed(0) + '%')
                      .fontSize(9)
                      .fontColor(this.nodeTextColor(node))

                    if (node.recommended) {
                      Text('建议')
                        .fontSize(7)
                        .fontColor($r('app.color.c_on_primary'))
                        .padding({ left: 3, right: 3, top: 1, bottom: 1 })
                        .backgroundColor($r('app.color.c_primary'))
                        .borderRadius(3)
                    } else if (this.isChanged(node.id)) {
                      // 练习后掌握度变化的节点：给一个明确标记，避免"看不出算法动了"
                      Text('↑ 刚更新')
                        .fontSize(6.5)
                        .fontColor($r('app.color.c_success'))
                    } else if (!node.prereqReady) {
                      Text('前置未就绪')
                        .fontSize(6.5)
                        .fontColor($r('app.color.c_warn_deep'))
                    }
                  }
                  .width(NODE_WIDTH)
                  .height(NODE_HEIGHT)
                  .justifyContent(FlexAlign.Center)
                  .backgroundColor(this.nodeBackground(node))
                  .borderRadius(9)
                  .border({
                    width: this.selectedId === node.id || this.isChanged(node.id) ? 2 : 1,
                    color: this.selectedId === node.id
                      ? $r('app.color.c_primary')
                      : (this.isChanged(node.id) ? $r('app.color.c_success') : $r('app.color.c_option_bg'))
                  })
                  .position({ x: node.x, y: node.y })
                  .onClick(() => {
                    // 点节点只选中看详情；真正开练由详情卡里的按钮触发，避免误触直接跳出页面
                    this.selectedId = node.id
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                }, (node: GraphNode) => node.id + '-' + node.mastery.toFixed(3) +
                  '-' + (node.recommended ? 'r' : '-') + '-' + (node.prereqReady ? 'y' : 'n') +
                  '-' + (this.isChanged(node.id) ? 'c' : '-'))
              }
              .width(this.canvasWidth)
              .height(this.canvasHeight)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
            .margin({ top: 6 })

            // 图例：一行小字，不抢图形的注意力
            Row({ space: 10 }) {
              this.LegendDot($r('app.color.c_success'), '已掌握')
              this.LegendDot($r('app.color.c_graph_learning'), '学习中')
              this.LegendDot($r('app.color.c_text_muted'), '待学习')
              this.LegendDot($r('app.color.c_graph_blocked'), '前置阻塞')
            }
            .width('100%')
            .justifyContent(FlexAlign.Start)
            .margin({ top: 4 })

            // 选中节点详情
            if (this.selectedId !== '') {
              this.DetailPanel()
            } else {
              Text('点节点看详情与前置状态')
                .fontSize(11)
                .fontColor($r('app.color.c_text_muted'))
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 6, bottom: 2 })
            }

            // 推荐路径
            if (this.recommendedName !== '') {
              Row() {
                Column({ space: 4 }) {
                  Text('AI 建议下一个练')
                    .fontSize(11)
                    .fontColor($r('app.color.c_text_secondary'))

                  Text(this.recommendedName)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_text_primary'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button('定向练习')
                  .fontSize(13)
                  .height(36)
                  .backgroundColor($r('app.color.c_primary'))
                  .onClick(() => {
                    this.startTargetPractice(this.recommendedKnowledgePointId)
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.c_primary_soft'))
              .borderRadius(12)
            }

            // 全部知识点（可点击定位）
            Column({ space: 10 }) {
              Text('全部知识点')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.c_text_primary'))
                .width('100%')

              ForEach(this.nodes, (node: GraphNode) => {
                Row() {
                  Text(node.fullName)
                    .fontSize(13)
                    .fontColor($r('app.color.c_steel'))
                    .layoutWeight(1)

                  Text(this.statusText(node))
                    .fontSize(11)
                    .fontColor(this.nodeTextColor(node))

                  Text((node.mastery * 100).toFixed(0) + '%')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.c_primary'))
                    .width(44)
                    .textAlign(TextAlign.End)
                }
                .width('100%')
                .padding({ top: 8, bottom: 8 })
                .onClick(() => {
                  this.selectedId = node.id
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              }, (node: GraphNode) => 'row-' + node.id + '-' + node.mastery.toFixed(3))
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.c_card'))
            .borderRadius(12)

            Blank().height(20)
          }
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)

      BottomNav({ active: '学习' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.c_bg'))
  }

  @Builder
  Edge(x1: number, y1: number, x2: number, y2: number, color: ResourceColor) {
    Line()
      .startPoint([x1 <= x2 ? 0 : Math.abs(x2 - x1), 0])
      .endPoint([x1 <= x2 ? Math.abs(x2 - x1) : 0, Math.abs(y2 - y1)])
      .width(Math.max(1, Math.abs(x2 - x1)))
      .height(Math.max(1, Math.abs(y2 - y1)))
      .stroke(color)
      .strokeWidth(2)
      .position({ x: Math.min(x1, x2), y: Math.min(y1, y2) })
  }

  @Builder
  LegendDot(color: ResourceColor, label: string) {
    Row({ space: 4 }) {
      Text('')
        .width(6)
        .height(6)
        .backgroundColor(color)
        .borderRadius(3)

      Text(label)
        .fontSize(10)
        .fontColor($r('app.color.c_text_muted'))
    }
  }

  private wrongCountOf(kpId: string): number {
    const value = this.wrongCounts.get(kpId)
    return value === undefined ? 0 : value
  }

  private async loadWrongCounts(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext
      const records: WrongRecord[] = await loadWrongBook(context)
      const next = new Map<string, number>()
      for (let i = 0; i < records.length; i++) {
        const id = records[i].knowledgePointId
        const current = next.get(id)
        next.set(id, (current === undefined ? 0 : current) + 1)
      }
      this.wrongCounts = next
    } catch (err) {
      console.error('读取错题分布失败：' + JSON.stringify(err))
    }
  }

  @Builder
  DetailPanel() {
    Column({ space: 10 }) {
      Row() {
        Text(this.selectedNodeName())
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_text_primary'))

        Blank()

        Text(this.selectedStatus())
          .fontSize(11)
          .fontColor($r('app.color.c_text_secondary'))
      }
      .width('100%')

      if (this.wrongCountOf(this.selectedId) > 0) {
        Text('错题本里这个知识点有 ' + this.wrongCountOf(this.selectedId) + ' 道待重做')
          .fontSize(11)
          .fontColor($r('app.color.c_warn_deep'))
          .width('100%')
      }

      Text(this.selectedDescription())
        .fontSize(12)
        .fontColor($r('app.color.c_text_body'))
        .lineHeight(19)
        .width('100%')

      Row() {
        Progress({
          value: this.selectedMastery() * 100,
          total: 100,
          type: ProgressType.Linear
        })
          .layoutWeight(1)
          .height(7)
          .color($r('app.color.c_primary'))
          .backgroundColor($r('app.color.c_border'))

        Text((this.selectedMastery() * 100).toFixed(0) + '%')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.c_primary'))
          .width(44)
          .textAlign(TextAlign.End)
      }
      .width('100%')

      Text(this.selectedPrereqText())
        .fontSize(11)
        .fontColor(this.selectedPrereqReady() ? $r('app.color.c_text_muted') : $r('app.color.c_warn_deep'))
        .width('100%')

      // P1-01：局部聚焦。节点多的时候只看一条依赖链，避免在 12 个节点里找不到重点
      Row({ space: 8 }) {
        Text(this.focusMode ? '显示全部节点' : '只看这条依赖链')
          .fontSize(11)
          .fontColor($r('app.color.c_primary'))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor($r('app.color.c_primary_soft'))
          .borderRadius(8)
          .onClick(() => {
            this.focusMode = !this.focusMode
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })

        if (this.isChanged(this.selectedId)) {
          Text('本次练习后更新')
            .fontSize(10)
            .fontColor($r('app.color.c_success'))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor($r('app.color.c_success_soft'))
            .borderRadius(6)
        }
      }
      .width('100%')

      Button('针对这个知识点开始练习')
        .width('100%')
        .height(42)
        .fontSize(14)
        .backgroundColor($r('app.color.c_primary'))
        .onClick(() => {
          this.startTargetPractice(this.selectedId)
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('app.color.c_card'))
    .borderRadius(12)
    .alignItems(HorizontalAlign.Start)
  }

  private selectedNode(): GraphNode | undefined {
    return this.nodeById(this.selectedId)
  }

  private selectedNodeName(): string {
    const node = this.selectedNode()
    return node === undefined ? '' : node.fullName
  }

  private selectedStatus(): string {
    const node = this.selectedNode()
    if (node === undefined) {
      return ''
    }
    return this.statusText(node) + ' · 已练 ' + node.attempts + ' 题'
  }

  private selectedDescription(): string {
    const point: KnowledgePoint | undefined = getKnowledgePointById(this.selectedId)
    return point === undefined ? '' : point.description
  }

  private selectedMastery(): number {
    const node = this.selectedNode()
    return node === undefined ? 0 : node.mastery
  }

  private selectedPrereqReady(): boolean {
    const node = this.selectedNode()
    return node === undefined ? true : node.prereqReady
  }

  private selectedPrereqText(): string {
    const node = this.selectedNode()
    if (node === undefined) {
      return ''
    }
    if (node.blockedById === '') {
      return '前置已就绪（或无前置知识点），可以开始练习'
    }
    return '前置「' + getKnowledgePointName(node.blockedById) +
      '」尚未达标，系统会先安排前置练习'
  }
}
