#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
知跃 AI 答辩 PPT 生成脚本
运行：
  python docs/deck/make_deck.py
输出：
  docs/知跃AI答辩.pptx
"""

from pathlib import Path

from lxml import etree
from pptx import Presentation
from pptx.chart.data import CategoryChartData
from pptx.dml.color import RGBColor
from pptx.enum.chart import XL_CHART_TYPE
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
from pptx.oxml.ns import qn
from pptx.util import Inches, Pt

ROOT = Path(__file__).resolve().parents[2]
SHOTS = ROOT / "docs" / "screenshots"
OUT = ROOT / "docs" / "知跃AI答辩.pptx"

# 16:9
W, H = 13.333, 7.5
BG = RGBColor(0xF5, 0xF7, 0xFC)
INK = RGBColor(0x0F, 0x1E, 0x3D)
MUTED = RGBColor(0x5B, 0x6B, 0x84)
LIGHT = RGBColor(0x94, 0xA3, 0xB8)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)
BLUE = RGBColor(0x2F, 0x55, 0xB7)
BLUE_SOFT = RGBColor(0xE8, 0xEE, 0xFF)
TEAL = RGBColor(0x0D, 0x94, 0x88)
TEAL_SOFT = RGBColor(0xE5, 0xF7, 0xF4)
AMBER = RGBColor(0xD9, 0x77, 0x06)
AMBER_SOFT = RGBColor(0xFF, 0xF4, 0xDB)
RED = RGBColor(0xDC, 0x26, 0x26)
RED_SOFT = RGBColor(0xFE, 0xF2, 0xF2)
LINE = RGBColor(0xE2, 0xE8, 0xF5)
NAVY = RGBColor(0x0B, 0x17, 0x30)

FONT = "Microsoft YaHei"


def set_font(run, size, color, bold=False, font=FONT):
    run.font.size = Pt(size)
    run.font.bold = bold
    run.font.color.rgb = color
    run.font.name = font
    rpr = run._r.get_or_add_rPr()
    ea = rpr.find(qn("a:ea"))
    if ea is None:
        ea = etree.SubElement(rpr, qn("a:ea"))
    ea.set("typeface", font)


def text(slide, x, y, w, h, content, size=16, color=INK, bold=False,
         align=PP_ALIGN.LEFT, anchor=MSO_ANCHOR.TOP, spacing=1.12, font=FONT):
    box = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = box.text_frame
    tf.word_wrap = True
    tf.margin_left = 0
    tf.margin_right = 0
    tf.margin_top = 0
    tf.margin_bottom = 0
    tf.vertical_anchor = anchor
    p = tf.paragraphs[0]
    p.alignment = align
    p.line_spacing = spacing
    r = p.add_run()
    r.text = content
    set_font(r, size, color, bold, font)
    return box


def paragraphs(slide, x, y, w, h, items, spacing=1.18):
    """items: list of dict(text,size,color,bold,space_before)"""
    box = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = box.text_frame
    tf.word_wrap = True
    tf.margin_left = 0
    tf.margin_right = 0
    tf.margin_top = 0
    tf.margin_bottom = 0
    first = True
    for item in items:
        p = tf.paragraphs[0] if first else tf.add_paragraph()
        first = False
        p.line_spacing = spacing
        if item.get("space_before"):
            p.space_before = Pt(item["space_before"])
        p.alignment = item.get("align", PP_ALIGN.LEFT)
        r = p.add_run()
        r.text = item["text"]
        set_font(r, item.get("size", 14), item.get("color", INK),
                 item.get("bold", False))
    return box


def card(slide, x, y, w, h, fill=WHITE, line=None, radius=0.10):
    shp = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE,
                                 Inches(x), Inches(y), Inches(w), Inches(h))
    shp.fill.solid()
    shp.fill.fore_color.rgb = fill
    if line is None:
        shp.line.fill.background()
    else:
        shp.line.color.rgb = line
        shp.line.width = Pt(0.8)
    shp.shadow.inherit = False
    try:
        shp.adjustments[0] = radius
    except Exception:
        pass
    return shp


def chip(slide, x, y, w, label, color, fill, size=10):
    card(slide, x, y, w, 0.30, fill, None, 0.35)
    text(slide, x, y + 0.055, w, 0.22, label, size, color, True, PP_ALIGN.CENTER)


def header(slide, kicker, title, subtitle=None):
    text(slide, 0.62, 0.32, 8.5, 0.25, kicker, 10, MUTED, True)
    text(slide, 0.62, 0.58, 12.0, 0.62, title, 28, INK, True)
    if subtitle:
        text(slide, 0.62, 1.20, 11.8, 0.42, subtitle, 12.5, MUTED)
    # accent
    bar = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE,
                                 Inches(0.62), Inches(1.10), Inches(0.55), Inches(0.05))
    bar.fill.solid()
    bar.fill.fore_color.rgb = BLUE
    bar.line.fill.background()


def footer(slide, page):
    text(slide, 0.62, 7.12, 6.0, 0.22, "知跃 AI  ·  鸿蒙 AI 教育作品  ·  2026.12", 9, LIGHT)
    text(slide, 12.0, 7.12, 0.7, 0.22, f"{page:02d}", 9, LIGHT, False, PP_ALIGN.RIGHT)


def bg(slide):
    shp = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, 0, 0,
                                 Inches(W), Inches(H))
    shp.fill.solid()
    shp.fill.fore_color.rgb = BG
    shp.line.fill.background()
    shp.shadow.inherit = False


def phone(slide, path, x, y, h, border=True):
    width = h * 1280 / 2832
    if border:
        card(slide, x - 0.07, y - 0.07, width + 0.14, h + 0.14, WHITE, LINE, 0.06)
    slide.shapes.add_picture(str(path), Inches(x), Inches(y), height=Inches(h))
    return width


def notes(slide, content):
    slide.notes_slide.notes_text_frame.text = content


def replace_first_run_text(shape, content):
    p = shape.text_frame.paragraphs[0]
    if not p.runs:
        p.add_run()
    p.runs[0].text = content


def reorder_agent_slide(prs):
    """把 Agent 页从第 12 页移到第 4 页，并重编章节标签与页脚。"""
    xml_slides = prs.slides._sldIdLst
    ordered = list(xml_slides)
    agent = ordered[11]
    xml_slides.remove(agent)
    xml_slides.insert(3, agent)

    labels = [
        "01  /  PROBLEM", "02  /  SYSTEM", "03  /  AGENT", "04  /  EVIDENCE",
        "05  /  DECISION", "06  /  MEMORY", "07  /  COLD START", "08  /  GENERATION",
        "09  /  FEEDBACK", "10  /  ENGINEERING", "11  /  DEMO", "12  /  LIMITS",
        "13  /  CONTENT", "14  /  HARMONY",
    ]
    for pos, slide in enumerate(prs.slides, start=1):
        if pos == 1:
            continue
        for shape in slide.shapes:
            if not shape.has_text_frame or shape.top is None or shape.left is None:
                continue
            top = shape.top / 914400
            left = shape.left / 914400
            if abs(top - 0.32) < 0.1 and " / " in shape.text:
                replace_first_run_text(shape, labels[pos - 2])
            elif abs(top - 7.12) < 0.05 and left > 11:
                replace_first_run_text(shape, f"{pos:02d}")


def chart_style(chart):
    chart.font.name = FONT
    chart.font.size = Pt(10)
    chart.font.color.rgb = MUTED
    chart.has_title = False


def add_bar_chart(slide, x, y, w, h, categories, values, colors,
                  number_format="0.0000", minimum=None, maximum=None):
    data = CategoryChartData()
    data.categories = categories
    data.add_series("value", values)
    gf = slide.shapes.add_chart(XL_CHART_TYPE.COLUMN_CLUSTERED,
                                Inches(x), Inches(y), Inches(w), Inches(h), data)
    chart = gf.chart
    chart_style(chart)
    chart.has_legend = False
    plot = chart.plots[0]
    plot.gap_width = 70
    plot.has_data_labels = True
    dl = plot.data_labels
    dl.number_format = number_format
    dl.number_format_is_linked = False
    dl.font.size = Pt(12)
    dl.font.bold = True
    dl.font.color.rgb = INK
    dl.position = 2  # outside end
    series = chart.series[0]
    for idx, color in enumerate(colors):
        pt = series.points[idx]
        pt.format.fill.solid()
        pt.format.fill.fore_color.rgb = color
        pt.format.line.fill.background()
    va = chart.value_axis
    if minimum is not None:
        va.minimum_scale = minimum
    if maximum is not None:
        va.maximum_scale = maximum
    va.has_major_gridlines = False
    va.tick_labels.font.size = Pt(9)
    va.tick_labels.font.color.rgb = LIGHT
    va.format.line.color.rgb = LINE
    ca = chart.category_axis
    ca.tick_labels.font.size = Pt(11)
    ca.tick_labels.font.color.rgb = MUTED
    ca.format.line.color.rgb = LINE
    return chart


def build():
    prs = Presentation()
    prs.slide_width = Inches(W)
    prs.slide_height = Inches(H)
    prs.core_properties.title = "知跃 AI · 鸿蒙 AI 教育作品答辩"
    prs.core_properties.author = "知跃 AI 项目组"
    prs.core_properties.subject = "Agentic 学习应用 / LLM 工具调用 / BKT / EF-BKT / EGS / PF"
    blank = prs.slide_layouts[6]

    # ---------------------------------------------------------------- 1 cover
    s = prs.slides.add_slide(blank)
    bg_shape = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, 0, 0, Inches(W), Inches(H))
    bg_shape.fill.solid()
    bg_shape.fill.fore_color.rgb = NAVY
    bg_shape.line.fill.background()

    # decorative rings
    for (cx, cy, d, color) in [(9.6, -1.2, 4.2, RGBColor(0x1B, 0x2E, 0x5C)),
                               (10.8, 5.4, 3.2, RGBColor(0x12, 0x24, 0x4B))]:
        ring = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(cx), Inches(cy),
                                  Inches(d), Inches(d))
        ring.fill.background()
        ring.line.color.rgb = color
        ring.line.width = Pt(1)

    text(s, 0.85, 0.75, 6.8, 0.3, "HARMONYOS  ·  AGENTIC AI  ·  CET-4/6  ·  2026", 10.5,
         RGBColor(0x93, 0xB4, 0xF0), True)
    text(s, 0.82, 1.18, 7.0, 1.1, "知跃 AI", 56, WHITE, True)
    text(s, 0.86, 2.35, 7.2, 0.55, "让每一次学习都有进步", 24,
         RGBColor(0xD6, 0xE3, 0xFF))

    text(s, 0.86, 3.25, 6.6, 0.9,
         "把“推荐知识点”推进到“Agent 安排今天做哪几道题、\n调用哪些工具、做完到底会不会了”。",
         15, RGBColor(0xB9, 0xC9, 0xE8), False, spacing=1.45)

    tags = [("Agent", BLUE_SOFT, BLUE), ("Tools", TEAL_SOFT, TEAL),
            ("LLM", AMBER_SOFT, AMBER), ("Card", RED_SOFT, RED)]
    tx = 0.88
    for label, fill, color in tags:
        chip(s, tx, 4.55, 0.95, label, color, fill, 10)
        tx += 1.10

    text(s, 0.86, 6.55, 6.8, 0.3, "知跃 AI 项目组  ·  Agent / 算法 / 前端 / 答辩", 10,
         RGBColor(0x7F, 0x93, 0xB8))
    text(s, 0.86, 6.88, 6.8, 0.3, "2026.12.16", 10,
         RGBColor(0x7F, 0x93, 0xB8))

    phone(s, SHOTS / "agent_cloud_plan.jpeg", 9.75, 1.30, 5.35, False)
    notes(s, "开场一句话：市面上的学习 App 大多只告诉你该学什么；我们做的是后半段——"
             "一个会调用学习工具的 Agent，安排今天做哪几题、为什么、做完有没有用。")

    # ---------------------------------------------------------------- 2 problem
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "01  /  PROBLEM", "四六级学习 App 的通病：推荐了，但没落地",
           "“该复习定语从句”是一句正确的废话；学生下一步仍然不知道该做什么。")

    problems = [
        ("01", "不可执行", "知道该复习什么，\n不知道今天做哪几道、从什么难度开始。", BLUE, BLUE_SOFT),
        ("02", "不适配", "同一个知识点，掌握度 20% 和 70%\n需要完全不同的题。", AMBER, AMBER_SOFT),
        ("03", "不可验证", "推荐完就结束，没有人回答\n“这次推荐到底有没有用”。", RED, RED_SOFT),
    ]
    x = 0.62
    for num, title, desc, color, fill in problems:
        card(s, x, 1.95, 3.85, 3.05, WHITE, LINE)
        text(s, x + 0.28, 2.16, 0.8, 0.5, num, 24, color, True)
        text(s, x + 0.28, 2.78, 3.2, 0.4, title, 19, INK, True)
        text(s, x + 0.28, 3.35, 3.2, 1.3, desc, 12.5, MUTED, spacing=1.45)
        x += 4.08

    card(s, 0.62, 5.42, 12.05, 1.05, BLUE, None, 0.12)
    text(s, 0.92, 5.60, 11.5, 0.7,
         "我们要补的是后半段：Agent 规划 → 处方 → 执行 → 验证 → 再诊断。",
         18, WHITE, True)
    text(s, 0.92, 6.10, 11.5, 0.3,
         "不是再做一个“更好看的学习 App”，而是做一个能解释、能证明、会调用学习工具的 Agent。",
         11.5, RGBColor(0xD6, 0xE3, 0xFF))
    footer(s, 2)
    notes(s, "三个问题对应三个设计目标：可执行、适配、可验证。后面每一页都在回答其中一个。")

    # ---------------------------------------------------------------- 3 loop
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "02  /  SYSTEM", "Agent 调用一条可验证的闭环",
           "Agent 负责理解目标与选择工具；EF-BKT → EGS → PF → 校验是它调用的学习工具，每一层都能单独被证伪。")

    steps = [
        ("诊断", "哪里弱", BLUE_SOFT, BLUE),
        ("处方", "今天做哪几题", TEAL_SOFT, TEAL),
        ("执行", "逐题作答", AMBER_SOFT, AMBER),
        ("验证", "掌握度前后变化", RED_SOFT, RED),
        ("再诊断", "下一轮重新排", BLUE_SOFT, BLUE),
    ]
    x = 0.62
    for i, (title, sub, fill, color) in enumerate(steps):
        card(s, x, 1.95, 2.02, 1.05, fill, None, 0.12)
        text(s, x, 2.08, 2.02, 0.35, title, 15, color, True, PP_ALIGN.CENTER)
        text(s, x, 2.48, 2.02, 0.3, sub, 9.5, MUTED, False, PP_ALIGN.CENTER)
        if i < len(steps) - 1:
            text(s, x + 2.05, 2.28, 0.30, 0.3, "›", 20, LIGHT, True, PP_ALIGN.CENTER)
        x += 2.44

    layers = [
        ("感知层", "EF-BKT：对错 + 时长 + 难度", TEAL),
        ("决策层", "EGS：约束下的期望收益最大化", BLUE),
        ("记忆层", "PF：每个知识点自己的半衰期", AMBER),
        ("生成层", "模板生成 + 三层校验（可拒绝）", RED),
    ]
    y = 3.45
    for title, desc, color in layers:
        card(s, 0.62, y, 12.05, 0.65, WHITE, LINE, 0.10)
        text(s, 0.82, y + 0.18, 1.2, 0.3, title, 12, color, True)
        text(s, 1.95, y + 0.18, 10.3, 0.3, desc, 11.5, MUTED)
        y += 0.78

    text(s, 0.62, 6.62, 12.0, 0.3,
         "Agent 层：目标 → 工具（画像/错题/到期/计划/题库/排题）→ 护栏；上面是它调用的学习策略工具。",
         10.5, MUTED)
    footer(s, 3)
    notes(s, "强调闭环：不是页面堆叠。四层各有自己的实验与自检，下一页开始逐层讲。")

    # ---------------------------------------------------------------- 4 EF-BKT
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "03  /  EVIDENCE", "感知层：一次作答不止“对/错”",
           "标准 BKT 只消费 1 bit；我们把作答时长与题目难度也作为证据。")

    card(s, 0.62, 1.95, 6.55, 1.25, WHITE, LINE)
    text(s, 0.86, 2.10, 6.1, 0.3, "对数几率融合", 11, TEAL, True)
    text(s, 0.86, 2.42, 6.1, 0.55,
         "logit P(L|作答) = logit P(L|对错) + 0.7·z(t) + 0.15·(d−2)",
         14, INK, True)
    text(s, 0.86, 2.85, 6.1, 0.25,
         "z(t) = clamp(log2(实际时长 / 预期时长), −1, 1)", 10, MUTED)

    bullets = [
        "β = 0.7：用时每翻一倍，掌握几率 ×0.50",
        "无信号时严格退化为标准 BKT（自检 G5/G8）",
        "反向信号会变差：证明它真的在消费时长",
    ]
    y = 3.45
    for b in bullets:
        text(s, 0.70, y, 0.18, 0.25, "·", 16, TEAL, True)
        text(s, 0.92, y, 6.0, 0.25, b, 11.5, MUTED)
        y += 0.40

    card(s, 0.62, 4.95, 6.55, 1.45, TEAL_SOFT, None)
    text(s, 0.86, 5.08, 2.4, 0.3, "实验：400 人 × 40 题", 10, TEAL, True)
    text(s, 0.86, 5.38, 2.2, 0.5, "−3.2%", 26, TEAL, True)
    text(s, 3.22, 5.52, 4.0, 0.3, "Brier 0.1214 → 0.1175", 12, INK, True)
    text(s, 0.86, 5.95, 5.9, 0.3,
         "无信号仅 +0.0001；反向信号 +0.0064（会变差）", 10, MUTED)

    add_bar_chart(s, 7.55, 2.00, 5.1, 4.25,
                  ["标准 BKT", "EF-BKT"], (0.1214, 0.1175),
                  [LIGHT, TEAL], "0.0000", 0.10, 0.13)
    text(s, 7.55, 6.32, 5.1, 0.3, "Brier 越小越准；区间不含 0", 9.5, LIGHT, False, PP_ALIGN.CENTER)
    footer(s, 4)
    notes(s, "先讲公式，再讲实验。重点不是“我们加了个模块”，而是无信号时退化、反向时变差——"
             "这两条让这个创新可被证伪。")

    # ---------------------------------------------------------------- 5 EGS
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "04  /  DECISION", "决策层：从“分题量”到“逐题算期望收益”",
           "不是先给 3 个知识点分 6 道题，而是从题库里逐题选期望增益最大的一组。")

    card(s, 0.62, 1.95, 6.35, 1.30, WHITE, LINE)
    text(s, 0.86, 2.08, 5.9, 0.3, "EGS 的效用函数", 11, BLUE, True)
    text(s, 0.86, 2.40, 5.9, 0.30,
         "E[Δ] = p·Δ(对) + (1−p)·Δ(错)", 15, INK, True)
    text(s, 0.86, 2.78, 5.9, 0.30,
         "utility = E[Δ] × 就绪度 × 曝光衰减 × 目标激励", 11, MUTED)

    constraints = ["单点 ≤ 4 题", "复习 ≤ 2 题", "同轮不重复", "前置链递归"]
    cx = 0.66
    for c in constraints:
        chip(s, cx, 3.48, 1.45, c, BLUE, BLUE_SOFT, 9)
        cx += 1.58

    kpis = [
        ("+0.4pt", "平均掌握度", "46.2% → 46.6%", TEAL),
        ("7.04 → 6.82", "薄弱点 / 12", "更少", BLUE),
        ("21.2% → 12.0%", "题目重复率", "明显下降", AMBER),
    ]
    y = 4.05
    for value, label, sub, color in kpis:
        card(s, 0.62, y, 6.35, 0.72, WHITE, LINE, 0.10)
        text(s, 0.82, y + 0.12, 2.35, 0.35, value, 14, color, True)
        text(s, 3.20, y + 0.10, 1.9, 0.3, label, 10, MUTED)
        text(s, 5.10, y + 0.10, 1.6, 0.3, sub, 10, LIGHT)
        y += 0.82

    card(s, 7.40, 1.95, 5.30, 2.15, BLUE_SOFT, None)
    text(s, 7.65, 2.10, 4.8, 0.3, "冷启动画像（60 人 × 3 种子 × 6 轮）", 10, BLUE, True)
    text(s, 7.65, 2.48, 2.2, 0.65, "+0.4pt", 30, BLUE, True)
    text(s, 9.70, 2.62, 2.7, 0.3, "95% CI [+0.1, +0.7]", 10.5, MUTED)
    text(s, 7.65, 3.18, 4.7, 0.55,
         "有基础画像 +0.1pt（CI 跨 0）：不夸大，\n只在冷启动上显著。", 10.5, MUTED, spacing=1.35)

    card(s, 7.40, 4.30, 5.30, 1.95, RED_SOFT, None)
    text(s, 7.65, 4.45, 4.8, 0.3, "代价也必须说", 10, RED, True)
    text(s, 7.65, 4.80, 4.8, 1.2,
         "目标达成率 4.0% → 2.1%。\nEGS 优化的是“平均掌握度 + 薄弱点”，\n不是“制造尽可能多的高分知识点”。",
         11, RGBColor(0x7F, 0x1D, 0x1D), spacing=1.35)

    text(s, 0.62, 6.55, 12.0, 0.3,
         "12 个知识点 / 482 题后，EGS 冷启动 +0.4pt；有基础 +0.1pt（CI 跨 0）——收益随图谱扩大而收窄，已写进报告。",
         9.5, MUTED)
    footer(s, 5)
    notes(s, "EGS 是默认策略，但只讲显著的结果；有基础画像持平也如实说。"
             "题库扩容后调度收益收窄，这是本轮实验的新发现。")

    # ---------------------------------------------------------------- 6 PF
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "05  /  MEMORY", "记忆层：有人 3 天就忘，有人 2 周还记得",
           "全局 7 天半衰期是一个强假设；我们把 h 变成每个知识点自己的参数。")

    card(s, 0.62, 1.95, 6.55, 1.22, WHITE, LINE)
    text(s, 0.86, 2.08, 6.1, 0.3, "半衰期更新（仅到期复习时）", 11, AMBER, True)
    text(s, 0.86, 2.40, 6.1, 0.55,
         "P′(L) = P0 + (P(L) − P0)·0.5^(Δt / h)", 14, INK, True)
    text(s, 0.86, 2.82, 6.1, 0.25,
         "h ∈ [3, 21] 天；复习结果与预测保持率的差 → 梯度更新", 9.5, MUTED)

    kpis = [
        ("56.7% → 59.9%", "最终掌握度", "+3.2pt", TEAL),
        ("+6.6%", "复习量", "代价", AMBER),
        ("42.2% → 37.5%", "迟到弱项率", "复习时已太弱", BLUE),
    ]
    y = 3.40
    for value, label, sub, color in kpis:
        card(s, 0.62, y, 6.55, 0.70, WHITE, LINE, 0.10)
        text(s, 0.82, y + 0.11, 2.7, 0.35, value, 13.5, color, True)
        text(s, 3.55, y + 0.10, 1.7, 0.3, label, 10, MUTED)
        text(s, 5.30, y + 0.10, 1.6, 0.3, sub, 10, LIGHT)
        y += 0.80

    add_bar_chart(s, 7.45, 1.95, 2.65, 3.55,
                  ["固定 7 天", "PF"], (56.7, 59.9),
                  [LIGHT, TEAL], "0.0", 50, 65)
    text(s, 7.40, 5.55, 2.75, 0.3, "最终真实掌握度（%）", 9, LIGHT, False, PP_ALIGN.CENTER)

    phone(s, SHOTS / "review_center.jpeg", 10.55, 1.70, 4.70)
    text(s, 10.38, 6.55, 2.6, 0.3, "复习中心：到期 / 半衰期 / 逾期", 8.5, LIGHT, False, PP_ALIGN.CENTER)

    text(s, 0.62, 6.55, 6.6, 0.3,
         "半衰期估计本身并不更准（3.74 vs 3.04 天）——价值来自复习时机。",
         9.5, MUTED)
    footer(s, 6)
    notes(s, "PF 的收益是 +3.2pt，代价是 +6.6% 复习量；h 估计误差反而更大。"
             "主动说这条，避免评委追问“你这不就是调参”。")

    # ---------------------------------------------------------------- 7 placement
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "06  /  COLD START", "冷启动：先认识你，再教你",
           "新用户没有记录，BKT 只有先验值；此时直接推荐，个性化是第一眼假的。")

    steps = [
        ("6 道自适应题", "优先测当前最不确定的知识点", BLUE),
        ("p(1−p) 最大", "已测点降权，保证覆盖 4~6 个点", TEAL),
        ("写回 BKT", "首页/报告/图谱立刻用同一份画像", AMBER),
    ]
    y = 2.00
    for i, (title, desc, color) in enumerate(steps):
        card(s, 0.62, y, 6.0, 0.92, WHITE, LINE, 0.10)
        text(s, 0.82, y + 0.16, 0.45, 0.3, str(i + 1), 16, color, True)
        text(s, 1.30, y + 0.10, 5.1, 0.32, title, 12.5, INK, True)
        text(s, 1.30, y + 0.45, 5.1, 0.28, desc, 9.5, MUTED)
        y += 1.05

    card(s, 0.62, 5.25, 6.0, 0.95, BLUE, None)
    text(s, 0.86, 5.40, 5.5, 0.3, "结果页：6 个知识点的起点画像", 10, RGBColor(0xD6, 0xE3, 0xFF))
    text(s, 0.86, 5.70, 5.5, 0.3, "动词基础 76% · 一般过去时 61% · 学术词汇 84%", 12, WHITE, True)

    phone(s, SHOTS / "placement_result.jpeg", 9.55, 1.65, 4.95)
    text(s, 9.35, 6.70, 2.9, 0.3, "诊断结果：不是分数，是起点", 8.5, LIGHT, False, PP_ALIGN.CENTER)

    text(s, 0.62, 6.45, 6.4, 0.3,
         "没做诊断前，首页不拿先验值冒充“你最薄弱”。", 10, MUTED)
    footer(s, 7)
    notes(s, "冷启动是最容易被忽略、也最影响第一印象的一步。6 题、约 2 分钟、不记分。")

    # ---------------------------------------------------------------- 8 generation
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "07  /  GENERATION", "生成层：创新不是“能生成”，而是“能拒绝”",
           "生成器可以是本地模板，也可以是可插拔模型；不变的是守门的三层校验。")

    pipeline = [
        ("① 结构", "4 选项 / 答案下标 / 选项唯一 / 题干含空 / 解析非空"),
        ("② 语法", "按主语与时态独立重算唯一正确形式，正确答案必须命中"),
        ("③ 去重", "与现有题库、本轮已接受题目做归一化题干去重"),
    ]
    y = 1.95
    for title, desc in pipeline:
        card(s, 0.62, y, 7.0, 0.92, WHITE, LINE, 0.10)
        text(s, 0.84, y + 0.10, 1.15, 0.3, title, 12, TEAL, True)
        text(s, 2.05, y + 0.10, 5.2, 0.65, desc, 10.5, MUTED, spacing=1.25)
        y += 1.02

    card(s, 0.62, 5.10, 7.0, 0.95, TEAL_SOFT, None)
    text(s, 0.86, 5.22, 6.5, 0.3, "45 生成  →  30 通过  /  15 拒绝", 12, TEAL, True)
    text(s, 0.86, 5.55, 6.5, 0.3, "拒绝原因：结构 5 · 语法 5 · 重复 5", 10, MUTED)

    add_bar_chart(s, 7.95, 1.95, 4.75, 3.55,
                  ["生成", "通过", "拒绝"], (45, 30, 15),
                  [LIGHT, TEAL, RED], "0", 0, 52)

    card(s, 7.95, 5.75, 4.75, 0.85, WHITE, LINE, 0.10)
    text(s, 8.15, 5.86, 4.4, 0.3, "题库 118 + 364 = 482", 11, INK, True)
    text(s, 8.15, 6.12, 4.4, 0.3, "EGS 重复率 21.2% → 12.0%", 9.5, MUTED)

    text(s, 0.62, 6.42, 7.1, 0.3,
         "坏样本为压力测试注入：证明校验层真的会拒绝，而不是“生成完直接入库”。", 9.5, MUTED)
    footer(s, 8)
    notes(s, "这页的金句：创新不是能生成，而是能拒绝。"
             "题库 118+364=482（含 30 道生成题）让 EGS 重复率从 21.2% 降到 12.0%。")

    # ---------------------------------------------------------------- 9 error
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "08  /  FEEDBACK", "错因诊断：把“错了”变成“错在哪”",
           "答错只给正确答案，帮助有限；我们把错因也变成可解释、可统计的数据。")

    causes = [
        ("时态混淆", "过去/完成/进行时选了原形", AMBER),
        ("主谓一致", "be / have 与主语不匹配", BLUE),
        ("词形变化", "漏 be、-ing/-ed/分词用错", TEAL),
        ("词义混淆", "词汇题选错释义或单词", RED),
    ]
    positions = [(0.62, 1.95), (3.72, 1.95), (0.62, 2.95), (3.72, 2.95)]
    for (title, desc, color), (x, y) in zip(causes, positions):
        card(s, x, y, 2.95, 0.84, WHITE, LINE, 0.10)
        text(s, x + 0.18, y + 0.10, 2.6, 0.3, title, 11.5, color, True)
        text(s, x + 0.18, y + 0.42, 2.6, 0.3, desc, 8.8, MUTED)

    card(s, 0.62, 4.10, 6.05, 1.55, RED_SOFT, None)
    text(s, 0.84, 4.22, 5.6, 0.3, "练习反馈会直接显示", 9.5, RED, True)
    text(s, 0.84, 4.52, 5.6, 0.95,
         "“错因 主谓一致：你选了 am，正确是 are。\nbe 动词要跟着主语变……（作答很快，注意审题）”",
         10.5, RGBColor(0x7F, 0x1D, 0x1D), spacing=1.35)

    card(s, 0.62, 5.85, 6.05, 0.72, WHITE, LINE, 0.10)
    text(s, 0.84, 5.97, 5.6, 0.45,
         "记录写入 errorCause → 报告页“错因分布”按类统计", 9.5, MUTED)

    phone(s, SHOTS / "error_cause.jpeg", 7.35, 1.70, 4.95)
    text(s, 7.15, 6.70, 3.0, 0.3, "答错时的错因与建议", 8.5, LIGHT, False, PP_ALIGN.CENTER)

    phone(s, SHOTS / "error_report.jpeg", 10.20, 1.70, 4.95)
    text(s, 10.00, 6.70, 3.0, 0.3, "报告页的错因分布", 8.5, LIGHT, False, PP_ALIGN.CENTER)
    footer(s, 9)
    notes(s, "规则诊断器，不是大模型；好处是每条都能解释。"
             "错因分布让“我该改什么”从感觉变成数据。")

    # ---------------------------------------------------------------- 10 engineering
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "09  /  ENGINEERING", "工程可信度：不是口头保证，是可复现",
           "Agent 编排与本地算法跑真实源码；32 项编排测试 + 97 项算法自检 + 签名 HAP。")

    stats = [
        ("97 / 97", "算法自检", "覆盖证据、诊断、调度、生成、错因、词汇、周计划、长难句", BLUE),
        ("32 / 32", "Agent 编排测试", "规划 / 工具 / 约束 / 护栏 / HTTP 协议替身", TEAL),
        ("482 道", "题库", "118 语法 + 364 词汇", AMBER),
        ("2.95 MB", "签名 HAP", "HarmonyOS 7.0 / API 26，已装模拟器", RED),
        ("确定性", "同种子同题单", "演示可复现，回归可自动比对", BLUE),
        ("双模式", "本地工具 / 云端 LLM", "Key 存 AssetStore，无 Key 可降级", TEAL),
    ]
    for i, (value, label, desc, color) in enumerate(stats):
        col = i % 3
        row = i // 3
        x = 0.62 + col * 4.05
        y = 1.95 + row * 1.55
        card(s, x, y, 3.80, 1.35, WHITE, LINE, 0.10)
        text(s, x + 0.22, y + 0.12, 3.4, 0.42, value, 20, color, True)
        text(s, x + 0.22, y + 0.57, 3.4, 0.3, label, 10.5, INK, True)
        text(s, x + 0.22, y + 0.86, 3.4, 0.38, desc, 8.6, MUTED, spacing=1.15)

    card(s, 0.62, 5.18, 12.05, 1.15, NAVY, None, 0.10)
    text(s, 0.92, 5.32, 11.4, 0.3, "证据链不是一句“我们效果很好”", 10,
         RGBColor(0x93, 0xB4, 0xF0), True)
    text(s, 0.92, 5.62, 11.4, 0.55,
         "97 项算法自检 + 32 项 Agent 测试 + 482 道题库 + 1 个签名 HAP：每条主张都能被验证。",
         16, WHITE, True)

    text(s, 0.62, 6.55, 12.0, 0.3,
         "Agent 编排测试通过 HTTP 协议替身覆盖云端规划；真实模型另做设备端到端验证，二者不混为一谈。",
         9.5, MUTED)
    footer(s, 10)
    notes(s, "工程可信度不是“调了 API”，而是：算法、Agent 编排、构建、设备调用都有可复验的证据；"
             "协议替身测试与真实模型测试分开报告。")

    # ---------------------------------------------------------------- 11 demo
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "10  /  DEMO", "5 分钟演示：Agent 主线",
           "真实模型 → 工具轨迹 → 3 题语法 → 练习反馈 → 离线/通知兜底。")

    timeline = [
        ("0:00", "问题", "只推荐不落地", BLUE),
        ("0:25", "模型", "测试连接真实请求", TEAL),
        ("1:00", "Agent", "轨迹 + 六工具", AMBER),
        ("1:50", "约束", "“先补语法，3 题”", RED),
        ("2:20", "练习", "掌握度 14→58", BLUE),
        ("3:20", "降级", "本地工具 + 通知", TEAL),
    ]
    x = 0.62
    for i, (time, title, desc, color) in enumerate(timeline):
        card(s, x, 1.95, 1.95, 1.30, WHITE, LINE, 0.10)
        text(s, x + 0.16, 2.08, 1.6, 0.3, time, 11, color, True)
        text(s, x + 0.16, 2.40, 1.6, 0.3, title, 13, INK, True)
        text(s, x + 0.16, 2.76, 1.65, 0.35, desc, 8.5, MUTED)
        if i < len(timeline) - 1:
            text(s, x + 1.97, 2.38, 0.15, 0.3, "›", 14, LIGHT, True, PP_ALIGN.CENTER)
        x += 2.08

    card(s, 0.62, 3.55, 5.85, 2.55, WHITE, LINE)
    text(s, 0.86, 3.70, 5.3, 0.3, "设备兜底", 11, BLUE, True)
    paragraphs(s, 0.86, 4.02, 5.3, 1.9, [
        {"text": "• HAP 已签名，2.95 MB 可直接安装", "size": 10.5, "space_before": 0},
        {"text": "• run-agent：32 项 Agent 编排测试", "size": 10.5, "space_before": 5},
        {"text": "• 真实模型测试失败时可切本地工具", "size": 10.5, "space_before": 5},
        {"text": "• 通知/卡片提前演示或准备录屏", "size": 10.5, "space_before": 5},
    ])

    card(s, 6.72, 3.55, 5.95, 2.55, BLUE_SOFT, None)
    text(s, 6.96, 3.70, 5.4, 0.3, "一句话讲清创新", 11, BLUE, True)
    text(s, 6.96, 4.02, 5.4, 1.85,
         "“用户目标 → 模型选工具 → 本地真实数据 → 可执行题单；\n"
         "每一步有来源、有护栏、可降级。\nBKT / EF-BKT / EGS 是 Agent 调用的工具，\n"
         "不是和 Agent 并列的另一个故事。”",
         13, INK, True, spacing=1.45)

    footer(s, 11)
    notes(s, "演示脚本要背熟，但不要背成朗诵。每一步都对应一个“可验证”的点。"
             "如果模型回答质量不稳定，主动切到离线降级并说明护栏。")

    # ---------------------------------------------------------------- 12 agent
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "11  /  AI", "Agentic 能力：模型选工具，工具给事实",
           "真实 LLM 负责意图/规划/回答；BKT、错题、复习、题库和排题是受约束的本地工具。")

    ai_cards = [
        ("规划", "云端：intent + tools + constraints；本地：规则兜底", TEAL),
        ("工具", "画像 / 错题 / 到期 / 今日计划 / 题库 / 排题（真实本地服务）", BLUE),
        ("护栏", "无 Key / 断网 / 非法 JSON / 回答与工具不一致 → 本地兜底", AMBER),
    ]
    y = 1.95
    for title, desc, color in ai_cards:
        card(s, 0.62, y, 7.0, 0.98, WHITE, LINE, 0.10)
        text(s, 0.84, y + 0.15, 1.4, 0.3, title, 12, color, True)
        text(s, 2.05, y + 0.15, 5.2, 0.65, desc, 10.2, MUTED, spacing=1.25)
        y += 1.08

    stats = [
        ("32 项", "Agent 编排测试"),
        ("真实调用", "API / 本机 Ollama"),
        ("自动降级", "失败不阻断"),
    ]
    x = 0.62
    for value, label in stats:
        card(s, x, 5.35, 2.20, 0.85, BLUE_SOFT, None, 0.10)
        text(s, x + 0.16, 5.47, 1.9, 0.3, value, 13, BLUE, True)
        text(s, x + 0.16, 5.80, 1.9, 0.3, label, 9.5, MUTED)
        x += 2.32

    text(s, 0.62, 6.45, 7.2, 0.3,
         "API Key 存 AssetStoreKit，不进源码/HAP；回答不满足工具约束时显示“云端规划 · 本地工具回答”。",
         9.5, MUTED)

    phone(s, SHOTS / "agent_multiturn_grammar.jpeg", 9.55, 1.70, 4.70)
    text(s, 9.35, 6.55, 3.0, 0.3, "Agent：执行轨迹 / 来源 / 动作", 8.5, LIGHT, False, PP_ALIGN.CENTER)
    footer(s, 12)
    notes(s, "这页回答“Agentic 在哪、真实 LLM 在哪”：模型只负责意图、选工具和回答；"
             "工具给事实，护栏保证数字与动作一致，无 Key/断网自动回本地。")

    # ---------------------------------------------------------------- 13 limits
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "12  /  LIMITS", "边界与下一步：不假装六周能上线",
           "它能跑、能演示、能讲清；本轮真实模型验证用本机 1.5B，离稳定产品还有距离。")

    card(s, 0.62, 1.95, 5.85, 3.45, WHITE, LINE)
    text(s, 0.86, 2.10, 5.3, 0.3, "我们没假装", 11, RED, True)
    paragraphs(s, 0.86, 2.45, 5.3, 2.75, [
        {"text": "• 模拟学习者 ≠ 真人：β / h 仍需真人数据", "size": 10.2, "space_before": 0},
        {"text": "• 真实 LLM 只用本机 1.5B 验证链路；强模型需自己的 Key", "size": 10.2, "space_before": 6},
        {"text": "• 未接小艺意图 / MindSpore；跨设备流转未实现", "size": 10.2, "space_before": 6},
        {"text": "• 卡片/TTS 有模拟器证据；API 20 未单独验证", "size": 10.2, "space_before": 6},
        {"text": "• 题库 482 道 / 130 词，仍需扩词与难度标定", "size": 10.2, "space_before": 6},
    ])

    card(s, 6.72, 1.95, 5.95, 3.45, BLUE_SOFT, None)
    text(s, 6.96, 2.10, 5.4, 0.3, "下一步", 11, BLUE, True)
    paragraphs(s, 6.96, 2.45, 5.4, 2.75, [
        {"text": "• 5~10 人真人小样本：验证 β / h 假设", "size": 10.2, "space_before": 0},
        {"text": "• DeepSeek / 多模型对比与回答质量评测", "size": 10.2, "space_before": 6},
        {"text": "• 小艺意图 / MindSpore / 端侧推理", "size": 10.2, "space_before": 6},
        {"text": "• 卡片真机手点、TTS 英文音色、会话持久化", "size": 10.2, "space_before": 6},
        {"text": "• 隐私政策、用户协议、服务端 Key 代理", "size": 10.2, "space_before": 6},
    ])

    card(s, 0.62, 5.65, 12.05, 1.05, NAVY, None, 0.10)
    text(s, 0.92, 5.80, 11.4, 0.3, "一句话", 9, RGBColor(0x93, 0xB4, 0xF0), True)
    text(s, 0.92, 6.10, 11.4, 0.45,
         "“Agent 负责理解与调用，BKT/题库负责可信：真实模型可验证、失败可降级、结果可复现。”",
         14, WHITE, True)

    footer(s, 13)
    notes(s, "收尾不要喊口号。把边界说清楚，反而更容易被信任。"
             "最后一句回到三个词：Agent、可信工具、可复现。")

    # ---------------------------------------------------------------- 14 content
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "13  /  CONTENT", "内容体系：482 道题，11 个模块，6 本词书",
           "题库不是写死的：4 个语法模块 + 6 本词书 + 我的题库；自由选、可导入。")

    card(s, 0.62, 1.95, 5.55, 3.55, WHITE, LINE)
    text(s, 0.9, 2.08, 1.5, 0.3, "题库总量", 10.5, MUTED, True)
    text(s, 0.86, 2.30, 2.4, 0.9, "482", 46, BLUE, True)
    text(s, 2.42, 2.72, 2.9, 0.3, "道题", 14, MUTED, True)
    text(s, 0.9, 3.28, 4.9, 0.3, "118 语法 + 364 词汇；130 个词，每词 2~4 种题型。", 10.5, MUTED)

    stats = [("118", "语法题", "88 内置 + 30 生成", TEAL),
             ("364", "词汇题", "6 本词书 / 130 词", AMBER),
             ("11", "练习模块", "4 语法 + 6 词书 + 我的", BLUE)]
    x = 0.9
    for value, label, sub, color in stats:
        card(s, x, 3.78, 1.58, 1.42, BLUE_SOFT if color == BLUE else WHITE, LINE, 0.10)
        text(s, x + 0.12, 3.92, 1.3, 0.35, value, 23, color, True)
        text(s, x + 0.12, 4.34, 1.3, 0.25, label, 10, INK, True)
        text(s, x + 0.12, 4.62, 1.3, 0.35, sub, 7.5, MUTED)
        x += 1.78

    card(s, 6.55, 1.95, 6.1, 3.55, WHITE, LINE)
    text(s, 6.8, 2.08, 5.5, 0.3, "11 个模块：今天练什么，由你选", 10.5, BLUE, True)
    modules = [
        ("时态基础", "70 题", TEAL), ("从句突破", "24 题", TEAL),
        ("句子与非谓语", "16 题", TEAL), ("虚拟语气", "8 题", TEAL),
        ("6 本词书", "364 题", AMBER), ("我的题库", "JSON 导入", RED),
    ]
    y = 2.48
    for name, count, color in modules:
        text(s, 6.86, y, 0.14, 0.25, "●", 9, color)
        text(s, 7.06, y - 0.01, 3.2, 0.25, name, 10.5, INK, True)
        text(s, 10.55, y - 0.01, 1.8, 0.25, count, 10.5, color, True, PP_ALIGN.RIGHT)
        y += 0.45

    flow = [("选模块", BLUE_SOFT, BLUE), ("选题量", TEAL_SOFT, TEAL),
            ("选难度", AMBER_SOFT, AMBER), ("自由练习", RED_SOFT, RED),
            ("写回 BKT", BLUE_SOFT, BLUE)]
    x = 0.62
    for i, (label, fill, color) in enumerate(flow):
        card(s, x, 5.82, 2.05, 0.62, fill, None, 0.10)
        text(s, x, 5.95, 2.05, 0.3, label, 11, color, True, PP_ALIGN.CENTER)
        if i < len(flow) - 1:
            text(s, x + 2.07, 5.95, 0.3, 0.3, "›", 16, LIGHT, True, PP_ALIGN.CENTER)
        x += 2.44
    text(s, 0.62, 6.62, 12.0, 0.3,
         "自由练习不替用户做前置替换；题量不足时按实际题量生成，并在理由里说明。",
         10, MUTED)
    footer(s, 14)
    notes(s, "先讲数量，再讲组织方式：不是把 482 道题堆在首页，而是拆成 11 个可选模块；"
             "再讲我的题库：老师可以继续扩，校验层保证坏题进不来。")

    # ---------------------------------------------------------------- 15 harmony
    s = prs.slides.add_slide(blank)
    bg(s)
    header(s, "14  /  HARMONY", "为什么是鸿蒙：系统入口、安全凭据、端侧能力",
           "不是换壳：入口/凭据/语音进入系统；Agent 逻辑可移植，系统集成有差异。")

    cards = [
        ("服务卡片", "FormKit", "2×2 今日处方；点卡片直达练习/自选模块，入口在桌面。",
         BLUE, BLUE_SOFT),
        ("到期通知", "NotificationKit", "授权 → 发布 → 关闭取消；本轮已实际发出“该复习了”。",
         TEAL, TEAL_SOFT),
        ("安全凭据", "AssetStoreKit", "API Key 存系统安全存储，不进源码/HAP。",
         AMBER, AMBER_SOFT),
        ("端侧 TTS", "CoreSpeechKit", "英文发音走离线引擎；音色需目标设备试音。",
         RED, RED_SOFT),
    ]
    x = 0.62
    for title, kit, desc, color, fill in cards:
        card(s, x, 1.95, 2.85, 2.85, WHITE, LINE)
        chip(s, x + 0.20, 2.15, 1.15, kit, color, fill, 8)
        text(s, x + 0.20, 2.60, 2.45, 0.35, title, 17, INK, True)
        text(s, x + 0.20, 3.05, 2.45, 1.45, desc, 10.5, MUTED, spacing=1.35)
        x += 3.05

    card(s, 0.62, 5.08, 12.05, 1.35, NAVY, None, 0.10)
    text(s, 0.92, 5.22, 11.4, 0.3, "一句话回答“为什么不是普通 App”", 9, RGBColor(0x93, 0xB4, 0xF0), True)
    text(s, 0.92, 5.52, 11.4, 0.75,
         "入口在桌面/通知，凭据在安全存储，语音与学习状态在端侧；云端模型可选，失败能降级。\n"
         "这套组合匹配碎片化、隐私敏感的学习场景。",
         12.5, WHITE, True, spacing=1.35)

    text(s, 0.62, 6.62, 12.0, 0.3,
         "落地边界：无跨设备流转/系统级 AI；API 20 与 TTS 英文音色未单独验证；核心算法可跨平台，已在答辩中主动说明。",
         9.5, MUTED)
    footer(s, 15)
    notes(s, "这页专门回答“鸿蒙特性在哪”。讲系统入口（卡片/通知）、安全凭据（AssetStoreKit）、"
             "端侧能力（TTS/数据），最后承认边界：系统级 AI/跨设备是下一步。")

    reorder_agent_slide(prs)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    prs.save(str(OUT))
    print(f"saved: {OUT}")


if __name__ == "__main__":
    build()
