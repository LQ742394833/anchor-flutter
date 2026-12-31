/// 移动端版本更新日志（离线内置，与 PWA `src/domain/changelog.ts` 同源）。
///
/// 适用场景：设置 →「关于锚点」页的「历史版本」折叠列表（当前版本带圆点标记）。
/// 维护约定：发版时在 [kChangelog] 头部追加新条目，`version` 与 `pubspec.yaml` 的 version 保持一致。
///
/// 协作对象：`ui/sheets/settings_sheet.dart`（关于页历史版本区）。
library;

/// 单条变更（一条 = 一个用户可感知的改动点）。
class ChangelogItem {
  const ChangelogItem({
    required this.type,
    required this.text,
    this.textEn = '',
  });

  /// 变更类别：feat 新增 / fix 修复 / opt 优化
  final String type;

  /// 变更描述（中文原文，面向用户，不使用内部实现术语）
  final String text;

  /// 英文描述（v1.9.6 全量英文化）；英文界面展示它，缺失时回退中文
  final String textEn;

  /// 按界面语言取描述文本
  String textFor(String lang) => lang == 'en' && textEn.isNotEmpty ? textEn : text;
}

/// 单个版本的更新内容。
class ChangelogEntry {
  const ChangelogEntry({
    required this.version,
    required this.date,
    required this.title,
    required this.items,
    this.titleEn = '',
  });

  /// 版本号（不带前导 v）
  final String version;

  /// 发布日期（YYYY-MM-DD）
  final String date;

  /// 版本标题（一句话概括本版主题，中文原文）
  final String title;

  /// 英文版本标题（v1.9.6）；英文界面展示它，缺失时回退中文
  final String titleEn;

  /// 变更条目列表
  final List<ChangelogItem> items;

  /// 按界面语言取版本标题
  String titleFor(String lang) => lang == 'en' && titleEn.isNotEmpty ? titleEn : title;
}

/// 变更类别中文标签。
const Map<String, String> kChangelogTypeLabel = <String, String>{
  'feat': '新增',
  'fix': '修复',
  'opt': '优化',
};

/// 变更类别英文标签（v1.9.6）；英文界面展示它
const Map<String, String> kChangelogTypeLabelEn = <String, String>{
  'feat': 'New',
  'fix': 'Fix',
  'opt': 'Opt',
};

/// 按界面语言取类别标签
String changelogTypeLabel(String type, String lang) =>
    lang == 'en' ? (kChangelogTypeLabelEn[type] ?? type) : (kChangelogTypeLabel[type] ?? type);

/// 更新日志（按版本倒序，首项为当前版本）。
const List<ChangelogEntry> kChangelog = <ChangelogEntry>[
  ChangelogEntry(
    version: '1.13.1',
    date: '2026-12-31',
    title: '知识星球极速归档扫描 + 二段式防误触滑行 + 悬浮球双轨星晕与布局优化',
    titleEn: 'Single-archive Knowledge Planet scan + two-step swipe confirm + dual-orbit assistive aura',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '知识星球新增仓库归档包单次下载与本地零依赖解压扫描（支持 Gitee/GitHub/GitLab），彻底规避高频单文件请求限流，异常时自动回退限流安全扫描', textEn: 'Knowledge Planet now downloads a single repo archive and extracts locally with zero extra dependencies (Gitee/GitHub/GitLab), avoiding per-file rate limits with automatic throttled fallback'),
      ChangelogItem(type: 'opt', text: '待办与日程左右滑手势升级为二段式确认抽屉（0.78× 柔阻尼跟手 + 88dp 停靠），需点按显露的「完成/重开」或「改期」按钮确认，杜绝误触', textEn: 'Upgraded task and schedule swipe gestures to a damped 88dp docked action drawer requiring a tap on Done/Reopen or Reschedule to confirm'),
      ChangelogItem(type: 'opt', text: '待办状态看板底部改为紧凑页码圆点，并将状态/项目双看板页索引整体下移贴近底栏（悬浮球模式自动收紧），释放更大卡片可视高度', textEn: 'Unified status and project board bottom pagers to compact dots positioned lower near the nav bar for taller board cards'),
      ChangelogItem(type: 'opt', text: '待办列表「全部」筛选改为展示全部活跃待办（未完成置顶），角标数字与下方列表条数严格一致', textEn: 'Task list All filter now shows all active tasks (open first) so its badge count matches the displayed list'),
      ChangelogItem(type: 'feat', text: '悬浮球操作盘新增「双轨星晕」视觉：低饱和柔和氛围背光外晕 + RepaintBoundary GPU 缓存的外圈逆转与内圈顺转双星轨微光行星点', textEn: 'Added soft ambient rim aura and GPU-cached counter-rotating outer/inner dashed star-orbit rings with planet dots to the assistive touch disc'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.13.1', textEn: 'Aligned version number with PWA at 1.13.1'),
    ],
  ),
  ChangelogEntry(
    version: '1.13.0',
    date: '2026-12-31',
    title: '待办/日程手势效率升级 + 复盘长图海报与知识星球体验打磨',
    titleEn: 'Swipe gestures & efficiency upgrades + review poster & knowledge planet polish',
    items: <ChangelogItem>[
      ChangelogItem(type: 'opt', text: '待办与复盘副文本智能去重，自动剥离开头重复的主标题文字（含连续多行重复），只保留精简来源与正文', textEn: 'Smart deduplication of secondary text in tasks and reviews strips repeated leading titles (including consecutive duplicate lines), keeping only concise source and body'),
      ChangelogItem(type: 'feat', text: '新增横向滑动手势：待办与日程卡片支持右滑完成/重开、左滑快捷改期，带方向锁与阈值触感反馈', textEn: 'Added swipe gestures on task and schedule cards: swipe right to complete/reopen, swipe left to reschedule, with direction lock and threshold haptics'),
      ChangelogItem(type: 'opt', text: '待办、日程、复盘列表滚动时右下角悬浮按钮自动缩小半透明避让，底部留足安全距离', textEn: 'Floating action button shrinks and turns translucent while scrolling task, schedule and review lists, with extra bottom safe spacing'),
      ChangelogItem(type: 'opt', text: '待办状态看板底部补齐可点击列名称，今日为 0 时展示温暖总结引导卡；日程选中日补「共 N 项」计数角标与「隐藏已完成」轻切换', textEn: 'Added tappable column labels to the task status board and a warm summary card when today is empty; selected date now shows an item-count badge and a Hide Completed toggle'),
      ChangelogItem(type: 'opt', text: '随手记新建页空正文禁用保存、去掉桌面端 resize 拖拽角，新增常用 #标签 快捷点选条', textEn: 'Note editor disables saving on empty body, removes the desktop resize handle, and adds a quick-pick bar for common #tags'),
      ChangelogItem(type: 'feat', text: '复盘 KPI 完成率改 44×44 迷你圆环进度，28 天热力图补齐周一~周日列头与点击日期磨砂浮层提示，明细长标题限制 2 行省略', textEn: 'Review KPI completion now uses a 44x44 mini ring, the 28-day heatmap adds Mon-Sun headers and a frosted tooltip on tap, and long detail titles clamp to two lines'),
      ChangelogItem(type: 'feat', text: '新增纯离线复盘磨砂长图海报一键导出（KPI 圆环、28 天热力图、项目精力分布、最多 30 条已完成待办、25 条新建待办与 20 篇知识库文档）', textEn: 'Added one-tap fully offline frosted review poster export (KPI ring, 28-day heatmap, project energy split, up to 30 completed tasks, 25 new tasks and 20 knowledge docs)'),
      ChangelogItem(type: 'opt', text: '知识星球去除重复返回键，未扫描时底部浮出引导胶囊，扫描中展示中心脉冲雷达光环，并加入 Gitee 限流节流（2 并发 + 120ms 间隔 + 退避重试 + 连续失败 5 次自动熔断续扫）', textEn: 'Knowledge Planet removes duplicate back buttons, shows a bottom guidance pill before scanning and a pulsing radar halo while scanning, plus Gitee throttling (2 concurrent requests, 120ms spacing, backoff retry and circuit-break resume after 5 consecutive failures)'),
      ChangelogItem(type: 'opt', text: '知识库搜索占位符精简为「搜索文档标题或正文…」并去除重复新建入口；设置页导航样式说明去工程术语，字体设置升级为真实待办小卡 + 正文段落预览', textEn: 'Simplified knowledge search placeholder and removed duplicate create entry; settings navigation copy drops engineering jargon and font settings preview a real task card plus body paragraph'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.13.0', textEn: 'Aligned version number with PWA at 1.13.0'),
    ],
  ),
  ChangelogEntry(
    version: '1.12.3',
    date: '2026-12-30',
    title: '日程方格与弹簧优化 + 四处分段切换卡顿根治',
    titleEn: 'Calendar cells & spring tuning + lag-free segmented switching',
    items: <ChangelogItem>[
      ChangelogItem(type: 'opt', text: '日程月历与周历同步完成 3 项优化：统一 48dp 格高、居中圆润正方形滑块（14dp 圆角）、15.5 字号与 11.5 丝滑弹簧，展开与收起比例完全一致', textEn: 'Synced month and week calendar refinements: unified 48dp cell height, centered rounded-square slider (14dp radius), 15.5 date font and 11.5 smooth spring, with consistent expand/collapse proportions'),
      ChangelogItem(type: 'fix', text: '彻底根治明暗模式、字体大小、待办看板、复盘维度 4 处分段切换卡顿：撤销半路延迟定时器，明暗模式与字体大小改为滑块 120fps 完整落位后再提交（commitAfterSettle）', textEn: 'Eliminated lag in segmented switching across theme, font size, task board and review dimensions: removed mid-flight delayed timers; theme and font size now commit after the 120fps thumb settles'),
      ChangelogItem(type: 'opt', text: '待办视图切换改为本地即时切换 + 静默持久化，不再全局广播唤醒后台 4 页签；复盘页 computeReview/热力图与日程页任务计数增加引用记忆缓存，大幅降低后台重建耗时', textEn: 'Task view switching is now local and instant with silent persistence instead of global broadcast waking 4 background tabs; added reference-memo caches for review computation/heatmap and schedule task counts to cut background rebuild cost'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.12.3', textEn: 'Aligned version number with PWA at 1.12.3'),
    ],
  ),
  ChangelogEntry(
    version: '1.12.2',
    date: '2026-12-30',
    title: '日程 2D 弹簧液态方囊滑块 + 分段条零延迟起跑与去抖',
    titleEn: '2D spring liquid calendar slider + zero-latency segmented bars',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '日程月历与周历同步升级为 2D 临界阻尼弹簧圆润方囊（14dp）液态玻璃滑块，跨行斜滑丝滑无卡顿、切月防乱飞', textEn: 'Upgraded month and week calendar selection to a 2D critically-damped spring rounded-square (14dp) liquid glass slider with smooth diagonal gliding and stable month switching'),
      ChangelogItem(type: 'opt', text: '优化明暗模式、字体大小、待办视图切换、复盘维度切换 4 处分段条流畅度：滑块零延迟乐观起跑并避让重渲染窗口，关闭默认 200ms 全树主题插值消除掉帧', textEn: 'Smoother segmented bars across theme, font size, task view and review dimension: zero-latency optimistic thumb start, avoiding rebuild windows, and disabling the default 200ms whole-tree theme lerp'),
      ChangelogItem(type: 'fix', text: '修复复盘页维度切换偶尔触发两次震动反馈的问题', textEn: 'Fixed review dimension switching occasionally triggering haptic feedback twice'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.12.2', textEn: 'Aligned version number with PWA at 1.12.2'),
    ],
  ),
  ChangelogEntry(
    version: '1.12.1',
    date: '2026-12-30',
    title: '回收站清空按钮移至右上角（纯图标 + 二次确认）',
    titleEn: 'Trash empty action moved to top-right (icon-only + confirmation)',
    items: <ChangelogItem>[
      ChangelogItem(type: 'opt', text: '回收站「清空」入口改为顶栏右上角 36×36 红色纯图标按钮，仅在回收站非空时显示，点击后仍需二次确认，与 PWA 端一致', textEn: 'Moved the Empty Trash action to a 36x36 red icon-only button in the top-right header (shown only when trash is non-empty), still requiring confirmation, matching PWA'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.12.1', textEn: 'Aligned version number with PWA at 1.12.1'),
    ],
  ),
  ChangelogEntry(
    version: '1.12.0',
    date: '2026-12-30',
    title: '导航样式实时预览卡 + 悬浮球双环反向光弧与星轨螺旋展开',
    titleEn: 'Live nav style preview card + counter-rotating dual-ring orbital swirl',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置 → 外观「导航样式」下方新增实时可交互预览画布：水波底栏真实渲染三圆弧凹湾与邻项排斥，液态胶囊可点选滑块，悬浮球直观呈现全屏空间、贴边圆柱与圆形面板', textEn: 'Added a live interactive preview canvas below Navigation Style in Settings showcasing real 3-arc Wave Bar, Liquid Capsule, and Assistive Ball modes'),
      ChangelogItem(type: 'feat', text: '悬浮球展开动效升级为「双环反向光弧 + 星轨螺旋旋出」融合版：外环双弧顺时针旋绘、内环双弧逆时针反向呼应，5 个菜单图标与中央关闭键同步沿星轨螺旋展开落位', textEn: 'Upgraded Assistive Ball expansion to counter-rotating dual-ring arcs with orbital swirl bloom for all 5 tabs and the center close button'),
      ChangelogItem(type: 'fix', text: '同步修正内置版本号常量与更新日志对齐，并包含 v1.11.1 全圆角液态胶囊分段切换器升级', textEn: 'Synced built-in kAppVersion with changelog and included the v1.11.1 full-pill liquid segmented controls'),
    ],
  ),
  ChangelogEntry(
    version: '1.11.1',
    date: '2026-12-30',
    title: '全圆角液态胶囊分段切换器 + 临界阻尼丝滑滑块动效',
    titleEn: 'Full-pill liquid glass segmented controls with silky spring slider',
    items: <ChangelogItem>[
      ChangelogItem(type: 'opt', text: '待办页「列表 | 状态看板 | 项目看板」切换栏升级为全圆角液态玻璃胶囊造型，临界阻尼弹簧单滑块连续滑移并带轻微速度感横向拉伸', textEn: 'Upgraded the Tasks view switcher (List / Status / Project) to a full-pill liquid glass segmented control with a critically-damped spring thumb and subtle velocity stretch'),
      ChangelogItem(type: 'opt', text: '设置页中的主题/深浅模式切换、字体大小切换、导航样式切换全面统一为同一套全圆角丝滑液态胶囊分段切换器，动态跟随当前强调色与 11 套诗意皮肤', textEn: 'Unified Theme mode, Font size, and Navigation style switchers in Settings with the same full-pill silky liquid glass segmented control'),
    ],
  ),
  ChangelogEntry(
    version: '1.11.0',
    date: '2026-12-30',
    title: '三模式导航自由切换：水波 9px 排斥 / 液态胶囊 / 悬浮小白点',
    titleEn: '3 switchable navigation styles: Wave 9px Repulsion, Liquid Capsule & Assistive Ball',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置 → 外观新增「导航样式」三选一切换（水波底栏 / 液态胶囊 / 悬浮球），仅存本机偏好，全部动态跟随当前强调色、深浅色与 11 套诗意皮肤', textEn: 'Added 3 switchable navigation styles in Settings (Wave Bar / Liquid Capsule / Assistive Ball), persisted locally and synced to accent & poetic skins'),
      ChangelogItem(type: 'feat', text: '水波底栏新增 9px 连续水波排斥微交互，滑动悬浮球时左右相邻页签平滑向两侧让位，边缘页签自动柔性感限幅防贴边', textEn: 'Added 9px continuous water-ripple repulsion micro-interaction on the Wave Bar so adjacent tabs smoothly part away from the gliding orb'),
      ChangelogItem(type: 'feat', text: '新增悬浮液态玻璃胶囊导航（iOS 26 风格）：临界阻尼弹簧滑动透镜，带速度感横向液态拉伸与顶边折射高光', textEn: 'Added floating Liquid Glass Capsule navigation (iOS 26 style) with critically-damped sliding lens and velocity stretch'),
      ChangelogItem(type: 'feat', text: '新增悬浮小白点导航（AssistiveTouch 风格）：隐藏底栏释放全屏高度，支持自由拖拽、靠近左右边框自动丝滑变形为竖向圆柱，点击从原位滑飞绽放圆形五宫菜单', textEn: 'Added AssistiveTouch floating ball navigation with full-screen height, free drag, edge vertical cylinder morph, and radial 5-tab menu'),
    ],
  ),
  ChangelogEntry(
    version: '1.10.0',
    date: '2026-12-30',
    title: '纯平海平线水波凹湾悬浮球底部导航',
    titleEn: 'Flush-bottom water-ripple floating orb navigation bar',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '底部导航升级为 PC 同源三圆弧 G1 相切水波凹湾与 52px 液态发光悬浮球，采用临界阻尼弹簧零回弹顺滑切换', textEn: 'Upgraded bottom navigation to PC-matched 3-arc G1 tangent concave cove with a 52px glowing liquid orb and critically-damped spring'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.9',
    date: '2026-12-29',
    title: '复盘三卡可点击跳转 + 文档统计与排序对齐 PC 端',
    titleEn: 'Tappable review cards + doc count and ordering aligned with PC',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '复盘页「已完成待办明细」「新建待办明细」「知识库文档记录」三张卡片支持点击：待办打开对应详情编辑，文档打开阅读页', textEn: 'All three review detail cards (completed tasks, new tasks, knowledge-base docs) are now tappable: tasks open their editor, docs open the reader'),
      ChangelogItem(type: 'fix', text: '修复复盘文档统计比 PC 端多出归档文档的问题：自动生成的「复盘/」「Reviews/」归档文档不再计入文档数与明细', textEn: 'Fix the review document count exceeding PC: auto-generated review archive docs are excluded from both the count and the doc list'),
      ChangelogItem(type: 'fix', text: '复盘页与知识库文档记录排序对齐 PC 端：同步时用提交历史还原每篇文档的最后变更时间，按更新时间降序展示，同时间按路径升序保证顺序稳定', textEn: 'Review and document ordering now matches PC: sync reconstructs each document last-modified time from commit history and sorts by update time descending with path ascending as a stable tie-breaker'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.9.9', textEn: 'Aligned version number with PWA at 1.9.9'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.8',
    date: '2026-12-29',
    title: '界面细节对齐 PWA + 空目录与空正文同步修复 + 复盘文档统计修复',
    titleEn: 'UI details aligned with PWA + empty-folder/empty-doc sync fixes + Review doc stats fix',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '修复新建目录后同步失败的问题：根因是远端 Gitee 接口不接受空内容占位文件（返回 400），现在改为写入换行内容后再提交，目录与月/年复盘归档均可正常创建', textEn: 'Fix folder creation failing on sync: Gitee rejects an empty placeholder file (HTTP 400), so the placeholder is now written with a single newline and monthly/yearly review archiving works again'),
      ChangelogItem(type: 'fix', text: '修复清空文档后推送、复制或移动目录时因空正文导致同步报错的问题，空正文统一改写为单个换行再提交；同步错误提示改为显示服务端真实原因（如 content is empty）', textEn: 'Fix empty documents failing to push and copy/move folder sync errors: blank content is now submitted as a single newline, and sync errors show the real server reason (e.g. content is empty)'),
      ChangelogItem(type: 'fix', text: '修复月/年复盘「文档」统计恒为 0 的问题：文档更新时间改用同步缓存兜底，复盘能正确统计本期更新过的文档', textEn: 'Fix the Documents count in monthly/yearly reviews always showing 0: document timestamps now fall back to the sync cache so docs updated in the period are counted'),
      ChangelogItem(type: 'feat', text: '待办与随手记详情的「删除」只在编辑态出现，预览态不再暴露破坏性操作；右上角「编辑」按钮改回中性图标按钮（不再用强调色底）', textEn: 'Delete in task and note previews is only available in edit mode, so previews no longer expose destructive actions; the Edit button in the header is now a neutral icon button instead of an accented one'),
      ChangelogItem(type: 'feat', text: '待办卡片改扁平卡面：左侧进度色条、用项目色勾选圈、固定标签顺序「优先级 → 项目 → 日期 → 状态」；看板列整屏分页并新增状态流转按钮', textEn: 'Task cards are now flat with a left color bar, project-colored check ring and fixed tag order (priority → project → date → status); board columns page full-screen with status flow buttons'),
      ChangelogItem(type: 'feat', text: '主题设置页对齐 PWA：皮肤网格按 PWA 顺序排列并统一改名（海月潮生 / 雨过天青 / 茂林修竹 / 云帆沧海 / 红炉点雪 / 方塘一鉴 / 晴窗日暖 / 秋水文章 / 松烟点绛 / 满船星河 / 淡墨留白），强调色改为 5 个纯色圆点（黄铜 / 系统蓝 / 海图蓝 / 航标绿 / 石墨），底部补「仅本机保存」说明', textEn: 'Theme page aligned with PWA: skin grid follows the PWA order and names (Tidal Moon / Celadon Sky / Bamboo Grove / Ocean Sail / Crimson Snow / Mirror Pond / Sunny Window / Autumn Prose / Pine Cinnabar / Starlit Boat / Pale Ink); accents are now 5 solid color dots (Brass / Blue / Chart / Green / Graphite) plus a local-only note at the bottom'),
      ChangelogItem(type: 'feat', text: '复盘页补全统计卡：已完成待办、新建待办、更新文档、周期灵感各自成卡并支持展开全部条目；日程日历高度按周/月视图区分并补农历全称', textEn: 'Review now shows separate cards for completed tasks, created tasks, updated docs and period notes, each expandable to all entries; the calendar grid adapts its height to week/month view and shows the full lunar date'),
      ChangelogItem(type: 'opt', text: '页面底部页签栏的玻璃质感对齐 PWA：补顶部高光与四段渐变描边，浅色/深色各用一档透明玻璃底', textEn: 'Bottom tab bar glass now matches PWA: top highlight plus a four-stop gradient border, with separate light/dark translucent glass fills'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.9.8', textEn: 'Aligned version number with PWA at 1.9.8'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.7',
    date: '2026-12-28',
    title: '标题栏严格居中 + 长正文卡片完整展示 + 日历红绿状态点与当天绿底',
    titleEn: 'Strictly centered page titles + long content cards no longer clipped + red/green calendar status dots with today green circle',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '修复全屏页面标题栏没有居中、左右按钮宽度不等时标题被带偏的问题：统一改为 AnchorPageHeader，标题严格居中于屏幕中线，过长时单行省略且不遮挡两侧按钮', textEn: 'Fix page titles not centered and shifting when left/right actions differ in width: all full-screen pages now use AnchorPageHeader so the title is centered on the screen midline and ellipsizes instead of covering buttons'),
      ChangelogItem(type: 'fix', text: '修复待办、随手记、文档预览的长正文卡片被压缩、内容溢出遮挡下方「图片附件」等区块的问题：正文卡片按内容完整展示', textEn: 'Fix long content cards in task, note and document pages being shrunk and overflowing over the attachments block below: content cards now grow to fit their content'),
      ChangelogItem(type: 'feat', text: '日程日历状态点改为红绿双色：有待办未完成显示红点，全部完成显示绿点，当天没有任务则不显示圆点；跨天任务覆盖中间每一天', textEn: 'Calendar status dots are now red/green: red if a day has unfinished tasks, green if all done, nothing if no tasks; multi-day tasks mark every day in between'),
      ChangelogItem(type: 'feat', text: '日程日历中「今天」的日期数字改为绿色圆底 + 反白字，同时当天格子带一圈淡绿描边，一眼可辨', textEn: 'Today\'s date number now sits on a green circle with high-contrast text, and the day cell gets a soft green border'),
      ChangelogItem(type: 'opt', text: '同步设置页的「上次同步时间」由顶栏右侧移入正文首行，避免两侧按钮不对称挤压标题', textEn: 'Move "Last sync" from the Sync header into the first line of content so asymmetric actions no longer squeeze the title'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.9.7', textEn: 'Aligned version number with PWA at 1.9.7'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.6',
    date: '2026-12-28',
    title: '内容型弹层改全屏页 + 页面转场动画 + 全量中英双语',
    titleEn: 'Content sheets become full-screen pages + page transitions + full English support',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '待办、随手记、同步设置、回收站、搜索、移动到、文档阅读、知识星球与设置各二级页全部改为全屏页面：右滑入场 + 底层视差 + 返回键逐层返回', textEn: 'Tasks, notes, sync, trash, search, move-to, document reader, Knowledge Planet and all Settings sub-pages are now full-screen pages with a slide-in transition, parallax and layered back'),
      ChangelogItem(type: 'feat', text: '知识库新建文档 / 新建目录 / 重命名由居中弹窗改为全屏输入页，键盘自动聚焦、确认即提交', textEn: 'New doc / new folder / rename in Docs are now full-screen input pages with auto-focus and submit on confirm'),
      ChangelogItem(type: 'feat', text: '界面语言选择改为设置页内全屏二级页：点选即切换，按目标语言提示并返回设置主列表', textEn: 'Interface language is now a full-screen sub-page in Settings: tap to switch, toast in the target language and return to Settings'),
      ChangelogItem(type: 'feat', text: '英文界面全面补齐：界面文案、更新日志、同步与网络错误提示、通知标题、更新器异常全部双语', textEn: 'English is now complete across the UI, changelog, sync and network errors, notification titles and updater messages'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.9.6', textEn: 'Aligned version number with PWA at 1.9.6'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.5',
    date: '2026-12-27',
    title: '更新说明显示版本变更 + 开关触感对齐 + 存储统计修复 + 启动过渡页 + 知识星球顶栏对齐 PWA',
    titleEn: 'Update notes show this version\'s changes + switch haptics aligned + storage stats fix + startup transition + Planet top bar aligned with PWA',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '关于页更新卡改为显示本版本的逐条变更内容，不再展示 APK 下载链接与校验信息', textEn: 'The About page update card now lists this version\'s changes instead of the APK download link and checksum'),
      ChangelogItem(type: 'fix', text: '修复「本地待办提醒」开关切换卡顿：开关状态先落库并立即提示，权限申请与提醒重排放到后台执行，启动时预热提醒服务', textEn: 'Fix stutter when toggling Local Reminders: persist the switch and toast instantly, move permission request and rescheduling to the background, warm up the reminder service at startup'),
      ChangelogItem(type: 'fix', text: '修复两个开关的触感反馈不一致：提醒与触感开关开启、关闭时都会按开关值给一次触感反馈', textEn: 'Fix inconsistent haptics between the two switches: both reminder and haptics switches now give one haptic tick per toggle on and off'),
      ChangelogItem(type: 'fix', text: '修复存储空间页「Anchor 已用」始终显示 0 B 的问题（软链目录被误跳过导致缓存与数据文件全部漏算）', textEn: 'Fix Anchor used always showing 0 B on the Storage page (symlinked dirs were skipped so cache and data files were not counted)'),
      ChangelogItem(type: 'feat', text: '首次启动新增品牌过渡页（图标 + 应用名 + 加载提示），并默认进入「待办」页签，消除底部菜单栏从日程滑到知识库的跳变', textEn: 'Add a branded startup transition (icon + app name + loading hint) and open on the Tasks tab by default, removing the tab bar slide from Schedule to Docs'),
      ChangelogItem(type: 'opt', text: '知识星球顶栏改版对齐 PWA：贴顶全宽玻璃条 + 星球徽章 + 标题与「N 星球 · M 航线 · K 篇待扫描」副标题 + 关闭按钮，第二行常驻搜索框与 5 个功能按钮', textEn: 'Knowledge Planet top bar redesigned to match PWA: full-width edge-to-edge glass bar + planet badge + title with "N planets · M routes · K to scan" subtitle + close button, plus a permanent search field and 5 tool buttons on the second row'),
      ChangelogItem(type: 'opt', text: '与 PWA 版本号统一为 1.9.5', textEn: 'Aligned version number with PWA at 1.9.5'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.4',
    date: '2026-12-26',
    title: '存储空间补齐 + 关于页改版 + 语言选择 + 日程 FAB + 开关卡顿与返回键修复',
    titleEn: 'Storage page completed + About redesign + language picker + Schedule FAB + switch stutter and back-key fixes',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '存储空间页对齐 PWA：新增占用分布卡（Anchor 已用 / 其他已用 / 剩余可用）、缓存总数与「全部清除」按钮，四类缓存分区（知识库文档 / PDF 文档 / 图片附件 / 离线资源）各自可清', textEn: 'Storage page aligned with PWA: new usage breakdown card (Anchor used / Others used / Free space), total cache and Clear All button, four cache sections (docs / PDF / image attachments / runtime) each clearable'),
      ChangelogItem(type: 'fix', text: '设置页二级子页按系统返回键先回到设置主列表，不再直接退出到知识库', textEn: 'Back on a Settings sub-page now returns to the Settings list instead of exiting to Docs'),
      ChangelogItem(type: 'opt', text: '修复「本地待办提醒」「触感反馈」两个开关切换时的卡顿：偏好写入并行化、提醒开关乐观切换、主题订阅收窄到真正用到的字段', textEn: 'Fix stutter when toggling Local Reminders / Haptic Feedback: parallel preference writes, optimistic reminder switch, narrowed theme subscription'),
      ChangelogItem(type: 'feat', text: '界面语言改为点击后弹出选择面板，选中确认后才切换', textEn: 'Interface language is now picked from a panel that only switches after you confirm'),
      ChangelogItem(type: 'opt', text: '日程页移除「排入新任务」按钮，改为与其他页面一致的右下角 44 直径 + 号悬浮按钮', textEn: 'Remove the Add Task button on Schedule and use the same 44dp round + FAB as other pages'),
      ChangelogItem(type: 'feat', text: '关于锚点页改版：「检测新版本」行（有新版本时红点）+ 当前版本介绍（版本号 + 本版逐条变更），不再展示历史版本', textEn: 'About page redesigned: Check for Updates row (red dot when a new version exists) plus current version details (version + per-item changes), no longer listing older versions'),
      ChangelogItem(type: 'feat', text: '启动检测到新版本不再自动下载：跳转到「关于锚点」页并点亮「检测新版本」红点，由用户选择「下载并安装」或「暂不更新」（暂不更新不写忽略版本，下次仍提示）', textEn: 'New version no longer auto-downloads at startup: jump to About and light up the Check for Updates dot, leaving Download & Install or Later to the user (Later does not ignore the version)'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.3',
    date: '2026-12-26',
    title: '启动升级改为居中进度弹框 + 日程/热力图去顶部空白 + 知识星球工具图标与回到中心 + 热力图默认一行 7 天',
    titleEn: 'Startup upgrade as a centered progress dialog + Schedule/heatmap top blank removed + Planet tool icons and Center Focus + heatmap defaults to one 7-day row',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '启动检测到新版本改为居中弹框：展示新版本号、当前版本与更新说明，点「立即更新」后在弹框内原地显示下载进度条与百分比，失败可重试；不再直接跳到关于锚点页', textEn: 'Startup update prompt became a centered dialog with version numbers and notes, in-place progress bar and percentage, retry on failure; no longer jumps to the About page'),
      ChangelogItem(type: 'fix', text: '修复日程页月历卡片顶部、复盘热力图卡片顶部出现一整块空白的问题', textEn: 'Fix a blank block at the top of the Schedule month card and the Review heatmap card'),
      ChangelogItem(type: 'feat', text: '知识星球横竖屏切换按钮换成「竖屏实线手机 + 右侧虚线横屏手机」图标；进入横屏后隐藏返回按钮，回到竖屏恢复显示', textEn: 'Knowledge Planet orientation toggle now uses a portrait phone with a dashed landscape phone icon; hide the back button in landscape and restore it in portrait'),
      ChangelogItem(type: 'feat', text: '知识星球「回到中心」按钮换成圆环 + 四向内刻度的准星图标，点击后图谱按顶栏与底部缩放条/信息卡遮挡后的可见区域真正居中', textEn: 'Knowledge Planet Center Focus button is now a ring with four inward ticks and centers the graph inside the area not covered by the top bar, zoom bar and info card'),
      ChangelogItem(type: 'opt', text: '知识星球顶栏功能按钮同一行排布并保留间隙，不再紧贴', textEn: 'Knowledge Planet top bar tool buttons are laid out on one row with spacing instead of touching'),
      ChangelogItem(type: 'opt', text: '复盘热力图默认只显示一行 7 天（一周），展开后按 7 列换行显示完整区间', textEn: 'Review heatmap defaults to a single 7-day row (one week) and wraps into 7 columns when expanded'),
      ChangelogItem(type: 'opt', text: '与 PWA 移动端版本号统一为 1.9.3', textEn: 'Aligned version number with PWA mobile at 1.9.3'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.2',
    date: '2026-12-26',
    title: '关于页折叠历史 + 启动自动升级 + 日程更紧凑 + 知识星球顶栏 + 圆形悬浮按钮 + 热力图对齐原型',
    titleEn: 'About history folded + auto upgrade at launch + denser Schedule + Planet top bar + round FABs + heatmap aligned with prototype',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '关于锚点页只保留当前版本与最新版本（含更新卡），以往历史版本收进不显眼的「更多 · 历史版本」折叠入口', textEn: 'About page keeps only the current and latest version (with update card); older versions moved into a quiet More / version history fold'),
      ChangelogItem(type: 'feat', text: '每次启动检查更新：发现新版本且未被忽略时自动进入「关于锚点」页并直接开始下载安装，不再需要手动点检查更新', textEn: 'Check for updates at every launch: when a newer version exists and is not ignored, open About and start downloading automatically'),
      ChangelogItem(type: 'opt', text: '日程页日历更紧凑并默认只显示本周（月历不再出现整行空白周），下方任务区可见高度明显增加', textEn: 'Schedule calendar is more compact and defaults to the current week (no more empty week rows in month view), leaving more room for the task list'),
      ChangelogItem(type: 'fix', text: '知识星球顶栏重排为两行，标题不再被返回按钮与工具按钮挤压遮挡；横竖屏切换图标随状态对调', textEn: 'Knowledge Planet top bar split into two rows so the title is no longer squeezed by the back and tool buttons; orientation icon follows state'),
      ChangelogItem(type: 'feat', text: '待办 / 知识库 / 随手记 / 复盘右下角悬浮按钮统一为更小的正圆按钮，知识库图标改为加号', textEn: 'All bottom-right FABs (Tasks / Docs / Notes / Review) unified into a smaller perfect circle; Docs uses a plus icon'),
      ChangelogItem(type: 'opt', text: '复盘完整热力图对齐原型：14 列小方块、无日期数字、4 档填充、少/多图例，默认显示最近两周', textEn: 'Full Review heatmap aligned with the prototype: 14 columns of small blocks, no date numbers, 4 fill levels, Less/More legend, defaults to the last two weeks'),
      ChangelogItem(type: 'feat', text: '待办视图切换条加入滑动指示动画与触感反馈；状态看板与项目看板改为整屏横向滑动、邻页风琴缩放并带底部页码索引', textEn: 'Tasks view switcher gains a sliding indicator and haptics; status and project boards swipe horizontally across the whole screen with a scale effect on neighbors and a page index'),
      ChangelogItem(type: 'fix', text: '知识库检索无结果时不再渲染空卡片，直接提示未找到匹配的文档', textEn: 'Docs search with no results no longer renders an empty card and shows a No matching documents hint'),
      ChangelogItem(type: 'opt', text: '与 PWA 移动端版本号统一为 1.9.2', textEn: 'Aligned version number with PWA mobile at 1.9.2'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.1',
    date: '2026-12-25',
    title: '设置全屏化 + 页签切换顺滑 + 卡片投影减淡 + 知识库行回归',
    titleEn: 'Full-screen Settings + smoother tab switching + softer card shadows + Docs rows restored',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置改为全屏页面（跳转新页面，顶部为方形圆角返回/关闭按钮），去掉可视滚动条，二级页与同步/回收站弹层交互保持不变', textEn: 'Settings became a full-screen page (pushes a new page with a square rounded back/close button), scrollbars removed, sub-pages and sync/trash overlays unchanged'),
      ChangelogItem(type: 'feat', text: '所有关闭 / 返回按钮统一为立体方形圆角图标按钮，与卡片同一套渐变 + 描边 + 小投影，按压收紧', textEn: 'All close and back buttons unified as raised square rounded icon buttons sharing the card gradient, border and small shadow, tightening on press'),
      ChangelogItem(type: 'opt', text: '修复底部菜单切换卡顿：切页签不再触发主题与全部页签重建、去掉整页淡入缩放动画，仅保留底部滑块过渡', textEn: 'Fix tab switch stutter: switching tabs no longer rebuilds the theme and all tabs; removed the page fade/scale animation and kept only the bottom indicator'),
      ChangelogItem(type: 'opt', text: '全局卡片立体投影整体调淡，层次保留但阴影对比不再过重', textEn: 'Softened global card shadows overall while keeping depth'),
      ChangelogItem(type: 'opt', text: '知识库恢复为单张分组卡片内平铺行（置顶区 / 目录树），不再逐行独立卡片', textEn: 'Docs restored to flat rows inside a single grouped card (pinned section / folder tree) instead of one card per row'),
      ChangelogItem(type: 'opt', text: '与 PWA 移动端版本号统一为 1.9.1', textEn: 'Aligned version number with PWA mobile at 1.9.1'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.0',
    date: '2026-12-25',
    title: '立体卡片 + 设置与关于页重构 + 知识星球横屏',
    titleEn: 'Raised cards + Settings and About restructure + Planet landscape',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '全局卡片升级为立体质感：渐变纸面 + 顶部内高光 + 分级投影，按压时投影收紧；纯印皮肤保持平面零投影', textEn: 'All cards upgraded to a raised look: gradient paper, top inner highlight, layered shadows that tighten on press; Pure Print skin stays flat'),
      ChangelogItem(type: 'feat', text: '设置页改为 iOS 分组内嵌卡片（外观 / 系统 / 数据 / 关于四组），开关与图标统一为移动端样式；新增「本地待办提醒」与「触感反馈」两个开关', textEn: 'Settings page became inset iOS-style grouped cards (Appearance / System / Data / About) with unified switches and icons; added Local Reminders and Haptic Feedback switches'),
      ChangelogItem(type: 'feat', text: '「关于锚点」与版本号合并成一行，右侧显示当前版本，发现新版本时带红点；更新日志并入「关于锚点」页：品牌头 → 版本与更新 → 历史版本（可折叠）→ 版权', textEn: 'About Anchor and the version number merged into one row with a red dot on new versions; changelog moved into About: brand header, version & updates, version history (collapsible), copyright'),
      ChangelogItem(type: 'feat', text: '知识库文档/目录行改为独立卡片并拉开行缝，计数只保留数字并右对齐；更多按钮视觉缩小到 30，点击区域仍保持 40', textEn: 'Docs document and folder rows became separate cards with wider gaps, counts show digits only and right-align; more button visually shrunk to 30 with a 40 tap target'),
      ChangelogItem(type: 'feat', text: '知识星球成为唯一支持横屏的页面：顶栏一键切换横竖屏，切屏后自动重排全图，退出页面恢复竖屏', textEn: 'Knowledge Planet is the only page supporting landscape: toggle it from the top bar, the graph re-lays out and portrait is restored on exit'),
      ChangelogItem(type: 'feat', text: '新增轻触感反馈（勾选完成、拖拽激活、设置开关切换），可在设置中关闭，默认开启', textEn: 'Added light haptic feedback (task completion, drag activation, settings switches), toggleable in Settings and on by default'),
      ChangelogItem(type: 'opt', text: '与 Flutter 原生端版本号统一为 1.9.0', textEn: 'Aligned version number with Flutter native at 1.9.0'),
    ],
  ),
  ChangelogEntry(
    version: '1.8.0',
    date: '2026-12-25',
    title: '诗境纸色升级 + 图片与排版容错',
    titleEn: 'Poetic paper colors upgrade + image and typography resilience',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '11 套诗境皮肤纸面底色、正文对比度与主按钮强调色整体精修，暖纸系皮肤的玻璃高光与投影层次更细腻', textEn: 'Refined paper tones, body contrast and primary button accents across 11 poetic skins; warmer glass highlights and softer shadows on warm paper skins'),
      ChangelogItem(type: 'feat', text: 'Markdown 排版语义升级：提示块改用专属语义配色，行内代码改用中性墨底不再与链接撞色，四级及以下标题层级更清晰，中文斜体改为着重号，纯印皮肤零底色填充', textEn: 'Markdown typography upgrade: callouts use dedicated semantic colors, inline code uses a neutral ink background that no longer clashes with links, heading levels 4 and below are clearer, Chinese italics render as emphasis dots, Pure Print has zero fills'),
      ChangelogItem(type: 'feat', text: '代码块支持按逻辑行折行，长行续行自动悬挂缩进，不再被横向挤出屏幕', textEn: 'Code blocks wrap on logical lines with hanging indent on continuation lines instead of overflowing horizontally'),
      ChangelogItem(type: 'fix', text: '修复图片路径含圆括号、空格或说明文字含嵌套方括号时图片不加载并残留原始语法的问题', textEn: 'Fix images failing to load and leaving raw Markdown when the path contains parentheses or spaces, or the alt text contains nested brackets'),
      ChangelogItem(type: 'feat', text: '支持安全的居中/左右对齐排版块（段落、div、center 与 HTML 标题），HTML 块级标题也能被目录识别', textEn: 'Support safe centered and aligned blocks (paragraphs, div, center and HTML headings); HTML block headings are picked up by the table of contents'),
      ChangelogItem(type: 'feat', text: '目录与图片资源扫描补齐 HTML 标题与全部安全图片目标', textEn: 'Table of contents and image scanning now cover HTML headings and all safe image targets'),
      ChangelogItem(type: 'opt', text: '与 Flutter 原生端版本号统一为 1.8.0', textEn: 'Aligned version number with Flutter native at 1.8.0'),
    ],
  ),
  ChangelogEntry(
    version: '1.7.0',
    date: '2026-12-25',
    title: '目录浮层修复 + 交互细节打磨',
    titleEn: 'Table of contents overlay fix + interaction polish',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '修复知识库预览页「目录」悬浮面板错位、被正文裁切与遮挡的问题：面板改为固定在右上角的浮层，带半透明遮罩，点击空白处即可收起', textEn: 'Fix Docs preview table of contents overlay being misaligned, clipped or covered: it is now pinned to the top-right with a translucent scrim and closes on outside tap'),
      ChangelogItem(type: 'feat', text: '目录面板支持按标题层级缩进，层级结构一目了然', textEn: 'Table of contents indents by heading level so the structure is clear at a glance'),
      ChangelogItem(type: 'opt', text: '与 Flutter 原生端版本号统一为 1.7.0', textEn: 'Aligned version number with Flutter native at 1.7.0'),
    ],
  ),
  ChangelogEntry(
    version: '1.6.0',
    date: '2026-12-25',
    title: '知识星球关系图谱 + 附件格式补齐',
    titleEn: 'Knowledge Planet graph + attachment format coverage',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '知识库新增「知识星球」关系图谱：把文档之间的引用关系画成可拖拽、可缩放的星图，一眼看清哪些知识是枢纽、哪些是孤岛', textEn: 'Docs adds Knowledge Planet: document references are drawn as a draggable, zoomable star map that shows which notes are hubs and which are islands'),
      ChangelogItem(type: 'feat', text: '星球支持按文件夹自动分簇、四类天体视觉分级（核心枢纽行星 / 关联行星 / 独立孤星 / PDF 晶星），并可用搜索框飞跃定位到任意文档', textEn: 'Planets cluster automatically by folder, four celestial types (hub gas giant / terrestrial / orphan rocky planet / PDF crystal) and a search box to fly to any document'),
      ChangelogItem(type: 'feat', text: '一键「扫描全库建图」：自动拉取未缓存的文档正文并补全航线，不需要手动逐篇打开', textEn: 'One-tap Scan Library: fetches uncached document bodies and fills in routes without opening each document'),
      ChangelogItem(type: 'feat', text: '支持 .bmp 与 .avif 两种图片附件：与 PC 端互通的这两种格式图片现在可以正常识别、预览与上传', textEn: 'Support .bmp and .avif image attachments interoperable with desktop: recognize, preview and upload both formats'),
      ChangelogItem(type: 'opt', text: '浏览器不支持 avif 编码时，上传会自动回退到其他常见格式，不会失败', textEn: 'When the browser cannot encode avif, uploads fall back to common formats instead of failing'),
    ],
  ),
  ChangelogEntry(
    version: '1.5.0',
    date: '2026-12-24',
    title: '同步数据源三选一：Gitee / GitHub / GitLab',
    titleEn: 'Three sync providers: Gitee / GitHub / GitLab',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '同步设置新增「数据源」三选一：除 Gitee 外，现在也可以选 GitHub 或 GitLab 作为同步仓库', textEn: 'Sync settings add a data source choice: GitHub and GitLab are now supported besides Gitee'),
      ChangelogItem(type: 'feat', text: 'GitHub 支持超过 1MB 的图片 / PDF 附件写入：小文件照常上传，大文件自动改走分块提交，不再因大小限制失败', textEn: 'GitHub supports image and PDF attachments larger than 1 MB via chunked commits instead of failing on size limits'),
      ChangelogItem(type: 'feat', text: 'GitLab 支持多级分组路径（group/sub/repo），项目路径整段填写即可识别', textEn: 'GitLab supports nested group paths (group/sub/repo) entered as one path'),
      ChangelogItem(type: 'feat', text: '可直接粘贴完整仓库地址：按当前数据源自动截取路径，填错平台地址会明确提示', textEn: 'Paste a full repository URL: the path is extracted for the selected provider and wrong hosts are reported clearly'),
      ChangelogItem(type: 'opt', text: '同步设置里的标题、仓库路径提示、令牌说明与通道说明随所选数据源自动切换，测试连接与错误提示同步显示对应平台名称', textEn: 'Sync settings titles, repo hints, token notes and channel notes now follow the selected provider; connection tests and errors show the matching platform name'),
      ChangelogItem(type: 'opt', text: '设置页与知识库的同步入口文案随当前数据源显示；备份导出提示改为「不含同步令牌」', textEn: 'Settings and Docs sync entry labels show the current provider; backup export hint now says no sync token'),
    ],
  ),
  ChangelogEntry(
    version: '1.4.0',
    date: '2026-12-24',
    title: '提醒来了 + 回收站 + 复盘归档',
    titleEn: 'Reminders + Trash + Review archive',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置新增「回收站」：被删除的待办与随手记会先留在这里，可逐条恢复、彻底删除或一键清空', textEn: 'Settings adds Trash: deleted tasks and notes stay there with restore, permanent delete or empty all'),
      ChangelogItem(type: 'feat', text: '复盘页新增「归档」：一键把当前周期的复盘报告写入知识库「复盘/周复盘」等对应目录，已存在时先确认再覆盖', textEn: 'Review adds Archive: write the current period report into Docs folders such as Reviews/Weekly, asking before overwriting'),
      ChangelogItem(type: 'feat', text: '每天首次打开应用时弹出「今日摘要」：一眼看到今日待办、已逾期、未排期与今日已完成数量', textEn: 'Show a Today digest on the first open each day: today\'s tasks, overdue, unscheduled and completed counts'),
      ChangelogItem(type: 'feat', text: 'Android 原生端新增待办到期本地提醒：到点弹出系统通知，未授权时在待办页顶部给出开启引导', textEn: 'Android adds local due-date reminders with system notifications and an enable prompt at the top of Tasks when permission is missing'),
    ],
  ),
  ChangelogEntry(
    version: '1.3.1',
    date: '2026-12-24',
    title: '旧机型兼容性兜底：不再白屏',
    titleEn: 'Old device compatibility fallback: no more white screens',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '修复部分 Android 手机安装后白屏：系统 WebView 版本过低时改为显示可读的「启动诊断」页面，给出更新 WebView 的指引与诊断信息，不再整页空白', textEn: 'Fix white screens on some Android phones: old WebViews now show a readable startup diagnostics page with update guidance instead of a blank page'),
      ChangelogItem(type: 'fix', text: '启动阶段发生异常时直接展示错误信息与「重新加载」按钮，便于定位问题', textEn: 'Startup exceptions now show the error message with a Reload button so problems are easy to diagnose'),
      ChangelogItem(type: 'opt', text: '为旧版 WebView 补齐脚本运行时能力，并降低脚本语法目标，提升老旧机型启动成功率', textEn: 'Polyfilled script runtime capabilities for old WebViews and lowered the JS syntax target to improve launch success on older devices'),
    ],
  ),
  ChangelogEntry(
    version: '1.3.0',
    date: '2026-12-24',
    title: '数据安全感 + 效率提升 + 细节打磨',
    titleEn: 'Data safety + productivity + polish',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置新增「导出备份」与「从备份恢复」：导出 JSON 备份文件（不含 Gitee 令牌），恢复前校验文件并二次确认', textEn: 'Settings adds Export Backup and Restore Backup: export a JSON backup (without the Gitee token), validate and confirm before restoring'),
      ChangelogItem(type: 'feat', text: '待办删除后 Toast 提供「撤销」按钮，可在数秒内恢复刚删除的待办', textEn: 'Deleting a task now shows an Undo button in the toast to restore it within a few seconds'),
      ChangelogItem(type: 'feat', text: '离线状态实时可见：断网时顶部状态点转为「离线」，恢复联网后自动同步本地改动并提示', textEn: 'Offline state is visible in real time: the top status dot turns Offline when disconnected and local edits sync automatically on reconnect'),
      ChangelogItem(type: 'feat', text: '待办列表新增「改期」快捷入口：今天 / 明天 / 本周末 / 下周一 / 清除排期，一步完成调整', textEn: 'Tasks list adds a quick reschedule entry: Today / Tomorrow / This Weekend / Next Monday / Clear date'),
      ChangelogItem(type: 'feat', text: '搜索新增「最近搜索」：自动记住最近 8 条关键词，点击即可复搜，可一键清除', textEn: 'Search adds Recent Searches: remembers the last 8 keywords for one-tap re-search and can be cleared'),
      ChangelogItem(type: 'feat', text: '顶部同步状态点可直接点击进入同步设置；异常时在旁边显示「离线」「待推送 N」「超 48h 未同步」', textEn: 'The top sync status dot opens sync settings; issues show Offline, N pending or >48h stale beside it'),
      ChangelogItem(type: 'fix', text: '复盘页移除无法分享到微信的系统分享按钮（与复制按钮尺寸不统一），保留复制 Markdown 汇报', textEn: 'Removed the broken system share button on Review (size mismatch with Copy) and kept Copy Markdown report'),
      ChangelogItem(type: 'feat', text: '随手记支持一键「转文档」：内容原样写入知识库 notes/ 目录，文件名称自动生成', textEn: 'Notes can be converted to a document in one tap: content is written into Docs notes/ with a generated file name'),
      ChangelogItem(type: 'feat', text: '长按主屏图标新增快捷方式：新建待办、新建随手记、直达知识库', textEn: 'Long-press home icon shortcuts: New Task, New Note and Docs'),
      ChangelogItem(type: 'opt', text: '知识库目录展开 / 收起新增平滑高度过渡动画，箭头旋转同步跟随（系统「减弱动态效果」下自动关闭）', textEn: 'Docs folder expand and collapse gained a smooth height transition with a rotating chevron (disabled with reduced motion)'),
      ChangelogItem(type: 'opt', text: '知识库空状态区分「未配置同步」与「已配置但暂无索引」，并提供「去配置同步」直达按钮', textEn: 'Docs empty state distinguishes not configured from nothing indexed and offers a go-to-sync button'),
      ChangelogItem(type: 'opt', text: '文档搜索明确提示正文检索范围（仅覆盖已打开过的文档），避免误以为漏搜', textEn: 'Document search states its body search scope (opened documents only) so missed hits are not misleading'),
      ChangelogItem(type: 'opt', text: '顶部罗盘去掉重复的今日完成计数，改为细进度条展示完成比例', textEn: 'Removed the duplicate today completion count on the top compass and showed the ratio with a thin progress bar'),
      ChangelogItem(type: 'opt', text: '复盘热力日历默认只显示包含今天的一周（7 天），点「展开全部」查看完整周期', textEn: 'Review heatmap defaults to the week containing today (7 days); tap Expand to see the full period'),
      ChangelogItem(type: 'opt', text: '知识库拖拽时的浮动行缩小并靠右贴合，插入位置指示线不再被遮挡', textEn: 'Dragged row in Docs is smaller and hugs the right edge; the insert indicator is no longer covered'),
      ChangelogItem(type: 'opt', text: '文档预览的文内目录改为悬浮在正文右上角，不再占用正文开头空间', textEn: 'Document table of contents floats at the top-right of the body instead of pushing content down'),
      ChangelogItem(type: 'opt', text: '知识库移动进行中改为全屏遮罩与加载提示，避免误触', textEn: 'Docs move-in-progress now shows a full-screen scrim with a loading hint to prevent mis-taps'),
    ],
  ),
  ChangelogEntry(
    version: '1.2.0',
    date: '2026-12-24',
    title: '知识库拖拽体感重做 + 目录置顶 + iOS 分享',
    titleEn: 'Docs drag rework + folder pinning + iOS share',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '知识库新增「移动到…」目标目录选择面板，一步完成跨目录移动，不再依赖长按拖拽', textEn: 'Docs adds Move to: pick a target folder in one step instead of long-press dragging'),
      ChangelogItem(type: 'feat', text: '移动 / 排序成功后 Toast 新增「撤销」按钮，可在数秒内撤回误操作', textEn: 'Move and reorder now offer Undo in the toast to revert mistakes within a few seconds'),
      ChangelogItem(type: 'feat', text: '知识库收藏置顶支持目录：目录与文件都可置顶，置顶目录点击可展开并定位到目录树', textEn: 'Docs pinning supports folders too: pinning a folder expands and locates it in the tree'),
      ChangelogItem(type: 'feat', text: 'iOS 设置新增「分享给好友」，直接调起系统分享面板把应用链接发给微信好友（仅 iOS 显示）', textEn: 'iOS settings add Share with Friends: opens the system share sheet to send the app link to WeChat contacts (iOS only)'),
      ChangelogItem(type: 'opt', text: '拖拽排序重做：触屏长按更跟手、自动滚屏加速、文件可插入到目录前后、落点判定更稳', textEn: 'Drag-to-reorder rework: more responsive long-press, faster auto scroll, insert before or after folders, steadier drop detection'),
      ChangelogItem(type: 'opt', text: '文件与目录行高加大、操作按钮命中区增大，减少误触与点不中', textEn: 'Taller rows and larger tap targets for files and folders, fewer mis-taps'),
      ChangelogItem(type: 'opt', text: 'Gitee 同步设置改为整行输入框、令牌眼睛图标内嵌在输入框末尾，保存改为输入即自动保存', textEn: 'Gitee sync settings use full-width fields with the eye icon inside the token field, saving automatically as you type'),
      ChangelogItem(type: 'opt', text: '「测试连接」缩为窄按钮并前置到「立即双向同步」左侧，按钮区更紧凑', textEn: 'Test connection shrank to a narrow button placed left of Sync Now, making the button row more compact'),
      ChangelogItem(type: 'opt', text: '复盘完成率竖向水深计去掉「完成率」文字，高度更紧凑', textEn: 'Removed the Completion label from the vertical completion gauge on Review to save height'),
    ],
  ),
  ChangelogEntry(
    version: '1.1.0',
    date: '2026-12-24',
    title: '知识库全能力 + 项目看板 + 设置改版',
    titleEn: 'Docs full feature set + project board + Settings redesign',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '知识库支持 PDF / HTML 只读预览（HTML 预览禁用脚本执行），编辑仅支持 Markdown', textEn: 'Docs supports read-only preview for PDF and HTML (scripts disabled), editing stays Markdown only'),
      ChangelogItem(type: 'feat', text: '知识库新增新建文档 / 新建目录、重命名、创建副本、收藏置顶、复制引用链接', textEn: 'Docs adds new document, new folder, rename, duplicate, pin and copy reference link'),
      ChangelogItem(type: 'feat', text: '全局搜索支持检索知识库文档（标题 / 路径 / 正文片段），点击直接打开阅读', textEn: 'Global search covers Docs (title, path, body snippets) and opens the document on tap'),
      ChangelogItem(type: 'feat', text: '待办新增「项目看板」：横向多列看板、完成进度、列内直接新建待办；新建待办时可直接创建项目', textEn: 'Tasks adds a project board: horizontal columns, completion progress, inline new task per column, and creating a project from the task editor'),
      ChangelogItem(type: 'feat', text: '设置改为分组列表 + 二级详情：主题设置、字体设置、Gitee 同步、存储空间、关于锚点、更新日志', textEn: 'Settings split into grouped list and detail pages: theme, font, Gitee sync, storage, About, changelog'),
      ChangelogItem(type: 'feat', text: '存储空间支持分项清理（文档 / PDF / 图片 / 离线资源），清除缓存保留未推送的本地编辑', textEn: 'Storage supports per-section cleanup (docs / PDF / images / runtime) and keeps unsynced local edits'),
      ChangelogItem(type: 'opt', text: '顶栏精简为搜索 / 立即同步 / 设置三个入口', textEn: 'Top bar simplified to search, sync now and settings'),
      ChangelogItem(type: 'opt', text: '知识库拖拽排序新增贯穿整行的插入指示线，并支持目录改名与排序调整', textEn: 'Docs drag reordering adds a full-width insert indicator and supports folder rename and ordering'),
      ChangelogItem(type: 'opt', text: '强调色 5 档在所有诗境皮肤下统一生效；浅色 / 深色 / 自动三态可自由切换', textEn: 'Five accent colors now apply across all poetic skins; light, dark and auto modes switch freely'),
      ChangelogItem(type: 'fix', text: '修复目录改名后旧目录节点残留在目录索引中的问题', textEn: 'Fix old folder nodes remaining in the Docs index after a folder rename'),
      ChangelogItem(type: 'fix', text: '修复目录树中长文件名挤压前后操作按钮、以及竖排省略号显示问题', textEn: 'Fix long file names squeezing row action buttons and vertical ellipsis display'),
    ],
  ),
  ChangelogEntry(
    version: '1.0.1',
    date: '2026-12-23',
    title: '移动端首个原生包与知识库基础能力',
    titleEn: 'First native mobile release and Docs basics',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: 'Android 原生壳接入更新检查（GitHub Release），启动后自动提示新版本', textEn: 'Android native shell adds update checks (GitHub Release) and prompts on new versions at startup'),
      ChangelogItem(type: 'feat', text: '知识库支持目录树、按需阅读与编辑、冲突副本、图片附件压缩上传', textEn: 'Docs supports a folder tree, on-demand reading and editing, conflict copies and compressed image uploads'),
      ChangelogItem(type: 'feat', text: '知识库支持长按拖拽排序与跨目录移动', textEn: 'Docs supports long-press drag reordering and moving across folders'),
      ChangelogItem(type: 'feat', text: 'Gitee 同步配置支持令牌明文显示，并在本地保留配置镜像避免重新配置', textEn: 'Gitee sync settings show the token in plain text and keep a local config mirror so you do not reconfigure'),
      ChangelogItem(type: 'opt', text: '复盘、待办、顶部罗盘、深色模式与 Markdown 样式全面对齐 PC 端', textEn: 'Review, Tasks, top compass, dark mode and Markdown styles aligned with desktop'),
    ],
  ),
];

/// 按版本号查找对应更新日志（忽略前导 v，找不到返回 null）。
ChangelogEntry? getChangelogByVersion(String version) {
  final clean = version.trim().replaceFirst(RegExp(r'^[vV]'), '');
  for (final e in kChangelog) {
    if (e.version == clean) return e;
  }
  return null;
}

/// 取当前版本的更新日志（找不到则回退到最新一条）。
ChangelogEntry? getCurrentChangelog(String version) {
  return getChangelogByVersion(version) ?? (kChangelog.isEmpty ? null : kChangelog.first);
}

/// 判断远端 Release 正文中的某一行是否属于「下载信息噪音」。
///
/// 背景（v1.9.5）：Android release workflow 会把 APK 国内镜像 / GitHub 直连 /
/// SHA-256 三行链接写进 Release 正文，启动更新弹框与「关于锚点」更新卡若直接展示
/// Release 正文，用户看到的就是下载地址而不是版本变更内容。以下行一律过滤：
/// - 含 URL（http/https）
/// - 含 APK / SHA-256 / Anchor Flutter 等构建产物说明
/// - Markdown 标题（#）、分隔线（---）、纯符号行
bool _isReleaseNoiseLine(String line) {
  final l = line.trim();
  if (l.isEmpty) return true;
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(l)) return true;
  final lower = l.toLowerCase();
  if (lower.contains('http://') || lower.contains('https://')) return true;
  if (lower.contains('.apk')) return true;
  if (l.contains('APK（') || l.contains('APK(') || lower.contains('sha-256') || lower.contains('sha256')) {
    return true;
  }
  if (lower.contains('anchor flutter') || l.contains('国内镜像') || l.contains('直连')) return true;
  if (RegExp(r'^#{1,6}\s').hasMatch(l)) return true;
  if (RegExp(r'^[-=*_]{3,}$').hasMatch(l)) return true;
  return false;
}

/// 从远端 Release 正文中抽取「可读的版本变更条目」。
///
/// 规则：
/// 1. 优先取内置 [kChangelog] 中该版本（去掉前导 v）的逐条变更，保持与关于页、
///    PWA 同一口径；内置无记录时（例如刚打 tag 尚未补 changelog 的版本）再回退。
/// 2. 回退时按行解析 Release 正文：过滤链接 / APK / SHA-256 等下载信息噪音，
///    去掉列表前缀（`- ` / `* ` / `• ` / `1. `），保留纯文本条目，最多 12 条。
/// 3. 回退条目的 [ChangelogItem.type] 置为空串，界面不渲染类别标签（远端正文
///    没有 feat/fix/opt 分类，硬贴标签会误导）。
List<ChangelogItem> updateHighlights(String version, String releaseNotes) {
  final entry = getChangelogByVersion(version);
  if (entry != null && entry.items.isNotEmpty) {
    return entry.items;
  }
  final out = <ChangelogItem>[];
  for (final raw in releaseNotes.split(RegExp(r'\r?\n'))) {
    if (_isReleaseNoiseLine(raw)) continue;
    var text = raw.trim();
    text = text.replaceFirst(RegExp(r'^[-*•]\s+'), '');
    text = text.replaceFirst(RegExp(r'^\d+[.、)]\s*'), '');
    text = text.trim();
    if (text.isEmpty) continue;
    // v1.9.5 起 Release 正文由 tools/release_notes.dart 生成，条目形如
    // `- 【修复】…` / `- 【新增】…` / `- 【优化】…`：解析回类别标签，未来新版本
    // 即使客户端尚未内置 changelog 条目，也能和内置条目一样显示标签。
    var type = '';
    final m = RegExp(r'^【(新增|修复|优化)】\s*').firstMatch(text);
    if (m != null) {
      type = switch (m.group(1)) {
        '新增' => 'feat',
        '修复' => 'fix',
        _ => 'opt',
      };
      text = text.substring(m.end).trim();
      if (text.isEmpty) continue;
    }
    out.add(ChangelogItem(type: type, text: text));
    if (out.length >= 12) break;
  }
  return out;
}
