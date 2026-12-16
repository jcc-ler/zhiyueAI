/**
 * 知跃 AI - 知识图谱自动分层布局
 *
 * 输入知识点目录（含 prerequisiteIds），输出：
 *   · 每个节点的层级与坐标
 *   · 每条前置依赖边的 from/to
 *   · 画布宽高
 *
 * 规则：
 *   depth(k) = max(depth(前置)) + 1；没有前置为 0
 *   同一层水平居中排布，节点不重叠
 *   层数/每层节点数变化时，画布自动扩展（页面横向滚动）
 *
 * 纯函数、确定性；12 个知识点不需要手工写坐标。
 */

import { KnowledgePoint } from '../models/KnowledgeCatalog'

export interface GraphSlot {
  id: string
  x: number
  y: number
  layer: number
}

export interface GraphEdge {
  fromId: string
  toId: string
}

export interface GraphLayoutResult {
  slots: GraphSlot[]
  edges: GraphEdge[]
  width: number
  height: number
  layers: number
  maxLayerCount: number
}

function findPoint(points: KnowledgePoint[], id: string): KnowledgePoint | undefined {
  for (let i = 0; i < points.length; i++) {
    if (points[i].id === id) {
      return points[i]
    }
  }
  return undefined
}

function depthOf(
  point: KnowledgePoint,
  points: KnowledgePoint[],
  memo: Record<string, number>,
  visiting: Record<string, boolean>
): number {
  const cached = memo[point.id]
  if (cached !== undefined) {
    return cached
  }
  if (visiting[point.id] === true) {
    // 防御：目录里不应有环；即使有，也不让递归爆掉
    return 0
  }
  visiting[point.id] = true

  let depth = 0
  for (let i = 0; i < point.prerequisiteIds.length; i++) {
    const pre = findPoint(points, point.prerequisiteIds[i])
    if (pre !== undefined) {
      depth = Math.max(depth, depthOf(pre, points, memo, visiting) + 1)
    }
  }

  visiting[point.id] = false
  memo[point.id] = depth
  return depth
}

export function layoutKnowledgeGraph(
  points: KnowledgePoint[],
  nodeWidth: number = 76,
  nodeHeight: number = 50,
  hGap: number = 8,
  vGap: number = 24,
  margin: number = 4
): GraphLayoutResult {
  const memo: Record<string, number> = {}
  const visiting: Record<string, boolean> = {}
  const depths: number[] = []
  const layers: string[][] = []
  let maxDepth = 0

  for (let i = 0; i < points.length; i++) {
    const d = depthOf(points[i], points, memo, visiting)
    depths.push(d)
    while (layers.length <= d) {
      layers.push([])
    }
    layers[d].push(points[i].id)
    if (d > maxDepth) {
      maxDepth = d
    }
  }

  let maxLayerCount = 0
  for (let i = 0; i < layers.length; i++) {
    if (layers[i].length > maxLayerCount) {
      maxLayerCount = layers[i].length
    }
  }

  const width = Math.max(nodeWidth + margin * 2,
    maxLayerCount * nodeWidth + Math.max(0, maxLayerCount - 1) * hGap +
      margin * 2)
  const height = layers.length * nodeHeight +
    Math.max(0, layers.length - 1) * vGap + margin * 2

  const slots: GraphSlot[] = []
  for (let layer = 0; layer < layers.length; layer++) {
    const row = layers[layer]
    const rowWidth = row.length * nodeWidth +
      Math.max(0, row.length - 1) * hGap
    const startX = (width - rowWidth) / 2
    for (let i = 0; i < row.length; i++) {
      slots.push({
        id: row[i],
        x: startX + i * (nodeWidth + hGap),
        y: margin + layer * (nodeHeight + vGap),
        layer: layer
      })
    }
  }

  const edges: GraphEdge[] = []
  for (let i = 0; i < points.length; i++) {
    for (let p = 0; p < points[i].prerequisiteIds.length; p++) {
      const preId = points[i].prerequisiteIds[p]
      if (findPoint(points, preId) !== undefined) {
        edges.push({ fromId: preId, toId: points[i].id })
      }
    }
  }

  return {
    slots: slots,
    edges: edges,
    width: Math.ceil(width),
    height: Math.ceil(height),
    layers: maxDepth + 1,
    maxLayerCount: maxLayerCount
  }
}
