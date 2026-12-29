# Anchor Flutter（锚点移动端 · Flutter 版）

本仓库为 Anchor（锚点）移动端的 **Flutter 独立实现仓库**，与同级目录的 PC 端、PWA 版完全隔离，三端共享同一个远程 Git 数据仓库契约（Gitee / GitHub / GitLab）。

## 工作空间目录关系

```text
d:\workspace\anchor\
├── anchor\           # PC 端（Tauri + React，零侵入）
├── anchor-pwa\       # 移动端 PWA + Capacitor 版（线上可用基线 v1.9.9）
└── anchor-flutter\   # 本仓库：移动端 Flutter 原生版（Android + iOS）
```

## 文档导航（本仓自包含，零跨仓依赖）

### Flutter 迁移与验收
- 架构与可行性评估：[docs/FLUTTER_MIGRATION.md](./docs/FLUTTER_MIGRATION.md)
- 分阶段迁移与验收清单：[docs/FLUTTER_CHECKLIST.md](./docs/FLUTTER_CHECKLIST.md)

### 等价基线规格与视觉参考（v1.9.9 全量对齐）
- 功能清单与交互细节：[docs/FEATURES.md](./docs/FEATURES.md)
- 仓库分片与数据契约：[docs/DATA-MODEL.md](./docs/DATA-MODEL.md)
- 同步协议与三数据源映射：[docs/SYNC-PROTOCOL.md](./docs/SYNC-PROTOCOL.md)
- 11 套诗境主题与视觉规范：[docs/THEMING.md](./docs/THEMING.md)
- 测试矩阵与回归口径：[docs/TESTING.md](./docs/TESTING.md)
- 视觉逐屏对照截图（24 张深浅色界面 + 架构/同步流图）：`docs/images/`

## 当前阶段

- **状态**：v1.9.9 已发布（Android 签名 APK 走 GitHub Releases，iOS 走 Codemagic/本地 Xcode 构建）；本轮完成复盘三卡点击跳转、复盘文档统计排除归档生成文档、文档排序对齐 PC 端。分阶段进度见 [docs/FLUTTER_CHECKLIST.md](./docs/FLUTTER_CHECKLIST.md)。
- **v1.9.9 变更要点**：① 复盘页「已完成待办明细」「新建待办明细」「知识库文档记录」三卡支持点击跳转对应详情。② 复盘文档统计与明细排除 `复盘/`、`Reviews/` 下自动生成的复盘归档文档，数量与 PC 端一致。③ 复盘文档/已完成/新建/灵感列表按 PC 端时间降序口径排序：同步时用提交历史还原每篇文档最后变更时间，同值按 `relPath` 升序兜底。
- **v1.9.8 变更要点**：① 新建目录 / 月年复盘归档写占位文件改用单换行内容，修复 Gitee 400；空正文推送与错误提示修复。② 预览态不再出现「删除」，编辑入口改回中性图标按钮。③ 待办卡片改扁平卡面 + 项目色勾选圈 + 固定标签顺序，看板列整屏分页并加状态流转按钮；主题页皮肤与强调色按 PWA 顺序重排（强调色改纯色圆点）；复盘页补齐已完成 / 新建 / 文档 / 灵感四张明细卡，文档统计用同步缓存兜底；日程日历高度按周月区分并补农历全称；底部页签栏玻璃补顶部高光与四段渐变描边。
- **v1.9.7 变更要点**：① 新增 `AnchorPageHeader` 统一全屏页顶栏（左右按钮不等宽仍严格居中，超长标题单行省略），替换待办/随手记/同步/回收站/移动到/输入页 6 处手写头部，文档阅读页 `AppBar` 加 `centerTitle`。② 日程日历状态点改红绿双色（全部完成绿 / 有未完成红 / 无任务不画点）+ 当天日期绿色圆底与 `statusGreenInk` 反白字。
- **v1.9.6 变更要点**：① 内容型弹层全部改全屏页面（`AnchorPageRoute` / `showAnchorPage`，右滑入场 340ms + 底层视差 + 返回键逐层关闭，对齐 PWA `.ap-page-panel`）；仅保留 3 处轻量底部面板（快捷改期 / 知识库行操作 / 设置入口）。② 全量英文化：`lib/l10n/strings.dart` 之外新增 `lib/l10n/app_lang.dart`（无 `BuildContext` 的服务层 / 同步层读语言），更新日志 113 条与 16 个版本标题补齐英文，设置页、Markdown callout、星球页、文档页、同步错误与通知标题全部双语。
