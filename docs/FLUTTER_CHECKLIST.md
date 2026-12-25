# Flutter 重构迁移清单（Checklist）

> 配合 [FLUTTER_MIGRATION.md](./FLUTTER_MIGRATION.md) 使用；逐项勾选，作为「等价完成」的验收依据。
> 基线：v1.5.0，功能条目见 [FEATURES.md](./FEATURES.md)；文档索引见 [docs/README.md](./README.md)。
> **状态：评估配套存档，未启动**（Flutter 重构决策未通过，本清单仅作为工作量与验收口径的留档）。

---

## 阶段 0 · 技术验证（1–3 人日，先做这个再决定是否全面启动）

- [x] 新建 Flutter 工程（Android + iOS，包名 `cn.anchor.anchor_mobile`），已跑通 `flutter analyze`（0 警告）、`flutter test`（11/11 通过）与 `flutter build apk --release --split-per-abi`
- [x] **主题 token 转换**：`tools/gen_tokens.mjs` 解析 `anchor-pwa/src/styles/tokens.css` → 生成 `lib/theme/anchor_tokens.json` 与 `lib/theme/anchor_tokens.g.dart`（11 套诗境 12 预设 × 5 档强调色 × 42 色 Token）；阶段 0 实验室 Tab 1 已可实时切换预览
- [x] **PDF 选型与中文验证**：阶段 0 实测发现 `pdfrx 3.8.2`（`pdfium_dart`）在 Windows 跑 `flutter test` 强依赖 Visual Studio C++ 工具链，已切换为调用系统原生 PDF 引擎（Android `PdfRenderer` / iOS `PDFKit`）的 **`pdfx 2.11.1`**（无需 VS C++ 且省 ~15 MB 包体积）；待真机用中文 PDF 做最终视觉复核
- [x] **本地通知**：已集成 `flutter_local_notifications 23.2.0` + Android desugaring + `compileSdk 37` + 通知权限，阶段 0 实验室 Tab 3 已提供一键弹通知验证（待真机实测）
- [x] **iOS 构建链**：已配置 `.github/workflows/ci.yml`（含 `macos-latest` 自动执行 `flutter build ios --release --no-codesign`）；推送至 GitHub 即可触发验证
- [x] **直连三家**：已实现 `lib/phase0/remote_probe.dart`（`dio` 直连 Gitee/GitHub/GitLab 读 branch + tree，含 Base64 去换行解码与 `access_token` 脱敏单测）；阶段 0 实验室 Tab 3 可填令牌一键实测
- [x] **长 Markdown 与中文输入法**：阶段 0 实验室 Tab 2 已集成 `scrollable_positioned_list` TOC 跳转 + `SelectionArea` + 多行中文 IME `composing` 实时监测框（待真机输入法实测）
- [x] **APK 体积摸底**：实测 `flutter build apk --release --split-per-abi` 产物：`app-arm64-v8a-release.apk` **18.46 MB**、`app-armeabi-v7a-release.apk` **16.23 MB**、`app-x86_64-release.apk` **19.71 MB**（Lucide 图标字体 tree-shaking 压缩 99.7%）
- [ ] 记录最终真机手测结论（装上刚编出的 `app-arm64-v8a-release.apk` 实测中文输入法、本地通知、Gitee 直连与中文 PDF）

**通过标准**：以上全部 9 项（8 项验证 + 结论记录）完成，且 iOS 构建链能在 30 分钟内从零复现一次（若阶段 0 暂不签 iOS，至少跑通 GitHub Actions `flutter build ios --no-codesign`）。

---

## 阶段 1 · Dart 核心（10–15 人日，无 UI）

### 1.1 领域层（对照 `src/domain/`）

- [x] `lib/domain/types.dart`：WorkspaceData / Task / Project / Note / StickyNote / DocEntry / Attachment（字段名、顺序与 PC 可选 `null` 省略契约对齐）
- [x] `lib/domain/merge.dart`：`mergeWorkspaces` LWW、`normalizeTask`、墓碑 3 天、`stableStringify`、`serializeShard`
- [x] `lib/domain/date.dart` & `lib/domain/project_color.dart`：日期口径、`isoWeekKey`、`weekdayLabel` 双语、项目色稳定派生
- [x] `lib/domain/lunar.dart`：1900–2100 离线农历表（含闰月与初一短标，已过 Golden Fixture）
- [ ] `schedule.dart`：月历 / 周历区间与跨天交集（阶段 2 UI 接入时补齐）
- [x] `lib/domain/review.dart`：5 颗粒度周期、`computeReview` 统计、`resolveReviewDocTarget`（已过 Golden Fixture）
- [ ] `search.dart`：`searchWorkspace` + `searchDocs`（阶段 3 搜索页接入时补齐）
- [x] `lib/domain/docs.dart`：路径工具、`buildDocTree`、`docOrder` 排序
- [ ] `docMove.dart`：跨目录移动 + 相对链接重写（阶段 3 知识库移动接入时补齐）
- [x] `lib/domain/doc_drag.dart`：落点判定（20% / 60% / 50%、跨目录规则，已过 Golden Fixture）
- [x] `lib/domain/doc_sync.dart`：冲突副本命名、附件相对路径、受管文档判定（已过 Golden Fixture）
- [ ] `markdown.dart`：完整 Markdown 解析与 TOC/字数统计（阶段 2/3 阅读器接入时补齐）
- [x] `lib/theme/anchor_tokens.g.dart`：11 套皮肤 + 5 档强调色 + 极性回落（脚本自动生成）
- [ ] `reminders.dart` / `digest.dart` / `changelog.dart`（阶段 2/3 接入）

### 1.2 同步层（对照 `src/sync/`）

- [x] `lib/sync/remote_client.dart`：`RemoteClient` 接口 8 方法 + Base64 去换行编解码 + 路径编码 + `mapRemoteHttpError`
- [x] `lib/sync/repo_path.dart`：按数据源归一化 / 解析（GitLab 多级 + 跨平台拦截，已过 Golden Fixture）
- [x] `lib/sync/gitee_client.dart`：查询参数 `access_token` 认证（日志脱敏）、contents、tree、Base64 去换行解码
- [x] `lib/sync/github_client.dart`：≤1MB contents，>1MB Git Data API（6 步 ref 冲突重试 3 次）、`truncated` 保护、限流识别
- [x] `lib/sync/gitlab_client.dart`：整段编码、树分页、`blob_id` 校验 + `last_commit_id` 乐观锁、回查
- [x] `lib/sync/sync_engine.dart`：Pull → Merge → Push、`stableStringify` 语义比较、`stickies.json` 零触碰保护、`kMaxPushAttempts = 3`、脏文档冲突副本、`pendingDeletes` 目录限定、`linkIndex`/`pendingLinkCheck` 维护
- [ ] `manager.dart`：回前台 / 联网触发、5 分钟间隔、2.5 秒去抖推送（阶段 2 接入状态管理时完成）
- [x] **golden fixtures**：6 份核心契约 JSON（`merge`、`repo_path`、`lunar`、`doc_drag`、`doc_sync`、`review`）+ 同步引擎集成单测，**23/23 全绿**

**通过标准**：`dart test` 全绿；三家客户端用假 transport 覆盖认证头、大文件四步调用、分页、冲突重试。

---

## 阶段 2 · UI 骨架（15–20 人日）

- [x] 工程：`flutter_riverpod 3.5.0` 状态、`LocalFileStorageAdapter`（应用目录原子 JSON / 文档 / 二进制文件缓存）、`shared_preferences`（UI 偏好与非敏感同步配置）、`flutter_secure_storage`（`SyncConfig.token` 安全存储）、`connectivity_plus`（联网恢复触发）、双语字典（中/英实时切换）
- [x] 外壳：顶栏（动态页签图标 / 同步状态徽标 / 立即同步 / 设置）、底部 5 页签液态玻璃浮动栏、跨午夜刷新、回前台/联网自动拉取与 2.5s 去抖自动推送
- [x] 主题系统：`ThemeExtension<AnchorTokens>` + 11 套诗境皮肤切换 + 5 档强调色 + 明暗极性回落 + 4 档字号
- [x] 同步抽屉：数据源三选一（Gitee / GitHub / GitLab）、仓库/分支/加密令牌、自动拉取/推送开关、测试连接、立即同步、清空本地缓存危险操作
- [x] 待办列表与编辑抽屉：6 段筛选实时计数、项目药丸、逾期一键顺延、任务行、FAB、P1–P4 优先级、4 段状态流转、项目内联新建（8 色）、截止日期、软删除 + Toast 撤销
- [x] 随手记：搜索 + 标签筛选、按日分组、一键转今日待办、源码/预览切换编辑抽屉、软删除 + Toast 撤销
- [x] 日程 / 知识库 / 复盘 MVP：月/周日历 + 农历短标 + 未排期池；知识库目录树 + 置顶 + Markdown 阅读/源码编辑 + `pdfx` 原生 PDF 预览；复盘 4 颗粒度 + KPI + 热力日历 + 风险卡 + 复制 Markdown 汇报
- [x] 设置抽屉：同步快捷入口、明暗模式、11 套皮肤预览、5 档强调色、4 档字号、中英切换、关于锚点
- [x] Toast（含撤销动作）+ ConfirmDialog + 通用安全区底部抽屉
- [ ] **真机联调**：装上 `app-arm64-v8a-release.apk`（20.1 MB）配置 Gitee 仓库 → 首轮拉取 → 增删改 → 推送 → PC 端可见

---

## 阶段 3 · 功能补齐（15–25 人日）

- [x] 知识库目录树：展开/收起 + 展开/收起全部 + 筛选 + 收藏置顶 + 冲突副本高亮
- [x] 新建文档 / 目录、重命名、创建副本、复制引用链接、删除（队列写入 `pendingDeletes`，不入回收站）
- [x] 「移动到…」面板（[move_to_sheet.dart](../lib/ui/sheets/move_to_sheet.dart)）+ 跨目录移动与相对链接/附件深度重写（[doc_move.dart](../lib/domain/doc_move.dart)）
- [ ] **拖拽排序与跨目录移动**（长按幽灵与自动滚动，可作为阶段 4 体验精修项按需补齐）
- [x] 文档阅读抽屉：Markdown 渲染 + `scrollable_positioned_list` 悬浮目录精准跳转 + 字数/阅读时长/路径 + 源码编辑
- [x] PDF 预览（`pdfx` 系统原生 `PdfRenderer` / `PDFKit`）+ HTML 安全只读预览（剥离脚本/样式）
- [x] 全局搜索（任务 / 项目 / 随手记 / 文档，最近搜索 8 条，[search_sheet.dart](../lib/ui/sheets/search_sheet.dart)）
- [x] 日程页：月/周切换、农历短标、任务圆点、选中日列表、未排期池、排入新任务
- [x] 复盘页：颗粒度、周期翻页、指标仪表、热力日历（默认单行 + 展开）、精力分布、风险卡、复制 Markdown、一键归档到知识库（覆盖确认）
- [x] 待办页其余：三段视图（列表 / 状态看板 / 项目看板）、今日罗盘、顺延逾期、长按快速改期
- [x] 回收站（恢复 / 彻底删除 / 清空，[trash_sheet.dart](../lib/ui/sheets/trash_sheet.dart)）+ 工作区 JSON 备份导出/导入（不含 Token，LWW 合并）
- [x] 本地提醒双端（30 天窗口、有 `startTime` 按时刻否则 09:00、写盘自动全量重排、[reminder_service.dart](../lib/services/reminder_service.dart)）
- [x] 多语言：中/英双语字典全覆盖与设置页实时切换

---

## 阶段 4 · 双端打包与回归（3–5 人日）

- [ ] 包名与签名决策落定（新包名并行 / 原包名覆盖 + 升级提示）
- [ ] Android：CI 出 APK / AAB（`--split-per-abi` 评估）、版本号注入、看板与更新链接
- [ ] iOS：签名方式落定（免费自签 / ad-hoc / TestFlight），出包并装真机
- [ ] 双端回归：5 页签 × 主流程 + 同步三数据源 + 通知 + PDF 中文 + 输入法中文 + 深浅色与皮肤
- [ ] 与 PC 端互通回归：手机写 → PC 读；PC 写 → 手机读；同一文档两端同改 → 冲突副本
- [ ] 对照 `docs/images/` 截屏做视觉走查（允许合理偏差，记录差异）
- [ ] 旧版 PWA 去留决定（保留 / 下线 / 并行一段时间）

---

## 验收 DoD（与 FEATURES.md 对齐）

- [ ] 功能清单 §1–§13 中标记「已实现」的条目在 Flutter 版全部可用（或明确记录为「本版不做」）
- [ ] golden fixtures 在 TS 与 Dart 两侧同时通过
- [ ] 三家数据源均能完成「测试连接 → 首轮同步 → 写回仓库」
- [ ] Android 与 iOS 各至少一台真机日常自用一周无阻断
- [ ] 中英文切换后主流程可用，无硬编码中文漏网（脚本扫描 Dart 源码中的 CJK 文案）

---

## 附：非功能对照速查

| 现有（Web） | Flutter 对应 |
| --- | --- |
| IndexedDB（`idb`） | `drift`（SQLite）+ 应用目录文件缓存 |
| localStorage | `shared_preferences` / SQLite |
| Cache Storage（cmaps） | assets 或首启解压到应用目录 |
| `vite-plugin-pwa` | 原生离线，无需 SW |
| `/api/gitee` 代理 | 不需要（`dio` 直连） |
| `<iframe sandbox>` | `flutter_widget_from_html_core` |
| `navigator.share` | `share_plus` |
| Canvas 图片压缩 | `flutter_image_compress` |
| `@capacitor/local-notifications` | `flutter_local_notifications` + `timezone` |
| Capacitor Browser | `url_launcher` |
| `lucide-react` | `lucide_icons_flutter`（备选 `lucide_icons`） |
| `pdfjs-dist` | `pdfrx`（PDFium） |
| `lowlight` / `highlight.js` | `highlight` / `flutter_highlight` |
