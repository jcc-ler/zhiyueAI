# 归档说明

这里存放已退出主工程的历史文件，仅作追溯用途，**不参与构建**。

## DAY2_UPDATE.md

来自工程根目录下早期的 `zhiyueAI2/` 快照（Day 2 版本）。

那份快照是同一项目的旧副本：没有 `algorithms/` 目录，语法页/图谱/报告仍是原型数据，
且缺少后来新增的 `Practice.ets`、`WrongBook.ets` 等页面。

2026-12-06 清理时做了三件事：

1. 把其中唯一有历史价值的 `DAY2_UPDATE.md` 复制到本目录；
2. 整个快照打包备份到工程外：`D:\zhiyueAI2-archive\day2-snapshot-20261206-1005.zip`（约 226 KB）；
3. 删除根目录下的 `zhiyueAI2/` 副本，并从 `.gitignore` 移除对应条目。

快照里的其余文件在根目录都有更新版本；仅有的差异是 3 个 0 字节的空组件
（`LearningProgress.ets`、`TaskCard.ets`、`WeakKnowledgeCard.ets`），已在主工程中作为死代码删除。
