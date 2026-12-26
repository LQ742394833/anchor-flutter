# Anchor Flutter（锚点移动端 · Flutter 版）

本仓库为 Anchor（锚点）移动端的 **Flutter 独立实现仓库**，与同级目录的 PC 端、PWA 版完全隔离，三端共享同一个远程 Git 数据仓库契约（Gitee / GitHub / GitLab）。

## 工作空间目录关系

```text
d:\workspace\anchor\
├── anchor\           # PC 端（Tauri + React，零侵入）
├── anchor-pwa\       # 移动端 PWA + Capacitor 版（线上可用基线 v1.9.2）
└── anchor-flutter\   # 本仓库：移动端 Flutter 原生版（Android + iOS）
```

## 文档导航（本仓自包含，零跨仓依赖）

### Flutter 迁移与验收
- 架构与可行性评估：[docs/FLUTTER_MIGRATION.md](./docs/FLUTTER_MIGRATION.md)
- 分阶段迁移与验收清单：[docs/FLUTTER_CHECKLIST.md](./docs/FLUTTER_CHECKLIST.md)

### 等价基线规格与视觉参考（v1.9.2 全量对齐）
- 功能清单与交互细节：[docs/FEATURES.md](./docs/FEATURES.md)
- 仓库分片与数据契约：[docs/DATA-MODEL.md](./docs/DATA-MODEL.md)
- 同步协议与三数据源映射：[docs/SYNC-PROTOCOL.md](./docs/SYNC-PROTOCOL.md)
- 11 套诗境主题与视觉规范：[docs/THEMING.md](./docs/THEMING.md)
- 测试矩阵与回归口径：[docs/TESTING.md](./docs/TESTING.md)
- 视觉逐屏对照截图（24 张深浅色界面 + 架构/同步流图）：`docs/images/`

## 当前阶段

- **状态**：v1.9.2 已发布（Android 签名 APK 走 GitHub Releases，iOS 走 Codemagic/本地 Xcode 构建）；本轮完成关于页折叠历史版本、启动自动检查更新直达升级、日程更紧凑且默认本周、知识星球顶栏重排与横竖屏图标对调、四页圆形小悬浮按钮、复盘热力图对齐原型、待办视图切换动画与看板整屏风琴分页、知识库检索空态去空卡片，测试 73 用例全绿。分阶段进度见 [docs/FLUTTER_CHECKLIST.md](./docs/FLUTTER_CHECKLIST.md)。
