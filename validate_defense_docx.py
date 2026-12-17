# -*- coding: utf-8 -*-
from docx import Document

path = r"D:\zhiyueAI2_pro\知跃AI-答辩问题库.docx"
doc = Document(path)
texts = [p.text for p in doc.paragraphs]
full = "\n".join(texts)
table_text = "\n".join(
    cell.text
    for table in doc.tables
    for row in table.rows
    for cell in row.cells
)
all_text = full + "\n" + table_text
q_headers = [t for t in texts if t.startswith("Q") and "｜" in t]
print("paragraphs:", len(doc.paragraphs))
print("tables:", len(doc.tables))
print("sections:", len(doc.sections))
print("question headers:", len(q_headers))
print("first 5 Q:", q_headers[:5])
print("last 5 Q:", q_headers[-5:])
print("need supplement count:", all_text.count("需补充"))
print("markdown bold markers:", all_text.count("**"))
print("meta chars:", len(all_text))
print("core title:", doc.core_properties.title)
print("header:", repr(doc.sections[0].header.paragraphs[0].text))
print("footer:", repr(doc.sections[0].footer.paragraphs[0].text))
for required in [
    "使用说明",
    "一、项目背景与目标",
    "二、方案设计",
    "三、关键实现",
    "四、创新点",
    "五、难点与解决过程",
    "六、成果验证",
    "七、不足与改进",
    "八、评分标准对应与展示答辩",
    "附：赛前必须核对的 7 个口径",
    "Q35",
    "Q10｜实现公式（以代码为准）",
]:
    print(required, "=>", required in all_text)
print("table sizes:", [(len(t.rows), len(t.columns)) for t in doc.tables[:8]])
