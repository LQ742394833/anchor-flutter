/// 移动端版本更新日志（离线内置，与 PWA `src/domain/changelog.ts` 同源）。
///
/// 适用场景：设置 →「关于锚点」页的「历史版本」折叠列表（当前版本带圆点标记）。
/// 维护约定：发版时在 [kChangelog] 头部追加新条目，`version` 与 `pubspec.yaml` 的 version 保持一致。
///
/// 协作对象：`ui/sheets/settings_sheet.dart`（关于页历史版本区）。
library;

/// 单条变更（一条 = 一个用户可感知的改动点）。
class ChangelogItem {
  const ChangelogItem({required this.type, required this.text});

  /// 变更类别：feat 新增 / fix 修复 / opt 优化
  final String type;

  /// 变更描述（面向用户，不使用内部实现术语）
  final String text;
}

/// 单个版本的更新内容。
class ChangelogEntry {
  const ChangelogEntry({
    required this.version,
    required this.date,
    required this.title,
    required this.items,
  });

  /// 版本号（不带前导 v）
  final String version;

  /// 发布日期（YYYY-MM-DD）
  final String date;

  /// 版本标题（一句话概括本版主题）
  final String title;

  /// 变更条目列表
  final List<ChangelogItem> items;
}

/// 变更类别中文标签。
const Map<String, String> kChangelogTypeLabel = <String, String>{
  'feat': '新增',
  'fix': '修复',
  'opt': '优化',
};

/// 更新日志（按版本倒序，首项为当前版本）。
const List<ChangelogEntry> kChangelog = <ChangelogEntry>[
  ChangelogEntry(
    version: '1.9.5',
    date: '2026-12-27',
    title: '更新说明显示版本变更 + 开关触感对齐 + 存储统计修复 + 启动过渡页 + 知识星球顶栏对齐 PWA',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '关于页更新卡改为显示本版本的逐条变更内容，不再展示 APK 下载链接与校验信息'),
      ChangelogItem(type: 'fix', text: '修复「本地待办提醒」开关切换卡顿：开关状态先落库并立即提示，权限申请与提醒重排放到后台执行，启动时预热提醒服务'),
      ChangelogItem(type: 'fix', text: '修复两个开关的触感反馈不一致：提醒与触感开关开启、关闭时都会按开关值给一次触感反馈'),
      ChangelogItem(type: 'fix', text: '修复存储空间页「Anchor 已用」始终显示 0 B 的问题（软链目录被误跳过导致缓存与数据文件全部漏算）'),
      ChangelogItem(type: 'feat', text: '首次启动新增品牌过渡页（图标 + 应用名 + 加载提示），并默认进入「待办」页签，消除底部菜单栏从日程滑到知识库的跳变'),
      ChangelogItem(type: 'opt', text: '知识星球顶栏改版对齐 PWA：贴顶全宽玻璃条 + 星球徽章 + 标题与「N 星球 · M 航线 · K 篇待扫描」副标题 + 关闭按钮，第二行常驻搜索框与 5 个功能按钮'),
      ChangelogItem(type: 'opt', text: '与 PWA 移动端版本号统一为 1.9.5'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.4',
    date: '2026-12-26',
    title: '存储空间补齐 + 关于页改版 + 语言选择 + 日程 FAB + 开关卡顿与返回键修复',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '存储空间页对齐 PWA：新增占用分布卡（Anchor 已用 / 其他已用 / 剩余可用）、缓存总数与「全部清除」按钮，四类缓存分区（知识库文档 / PDF 文档 / 图片附件 / 离线资源）各自可清'),
      ChangelogItem(type: 'fix', text: '设置页二级子页按系统返回键先回到设置主列表，不再直接退出到知识库'),
      ChangelogItem(type: 'opt', text: '修复「本地待办提醒」「触感反馈」两个开关切换时的卡顿：偏好写入并行化、提醒开关乐观切换、主题订阅收窄到真正用到的字段'),
      ChangelogItem(type: 'feat', text: '界面语言改为点击后弹出选择面板，选中确认后才切换'),
      ChangelogItem(type: 'opt', text: '日程页移除「排入新任务」按钮，改为与其他页面一致的右下角 44 直径 + 号悬浮按钮'),
      ChangelogItem(type: 'feat', text: '关于锚点页改版：「检测新版本」行（有新版本时红点）+ 当前版本介绍（版本号 + 本版逐条变更），不再展示历史版本'),
      ChangelogItem(type: 'feat', text: '启动检测到新版本不再自动下载：跳转到「关于锚点」页并点亮「检测新版本」红点，由用户选择「下载并安装」或「暂不更新」（暂不更新不写忽略版本，下次仍提示）'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.3',
    date: '2026-12-26',
    title: '启动升级改为居中进度弹框 + 日程/热力图去顶部空白 + 知识星球工具图标与回到中心 + 热力图默认一行 7 天',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '启动检测到新版本改为居中弹框：展示新版本号、当前版本与更新说明，点「立即更新」后在弹框内原地显示下载进度条与百分比，失败可重试；不再直接跳到关于锚点页'),
      ChangelogItem(type: 'fix', text: '修复日程页月历卡片顶部、复盘热力图卡片顶部出现一整块空白的问题'),
      ChangelogItem(type: 'feat', text: '知识星球横竖屏切换按钮换成「竖屏实线手机 + 右侧虚线横屏手机」图标；进入横屏后隐藏返回按钮，回到竖屏恢复显示'),
      ChangelogItem(type: 'feat', text: '知识星球「回到中心」按钮换成圆环 + 四向内刻度的准星图标，点击后图谱按顶栏与底部缩放条/信息卡遮挡后的可见区域真正居中'),
      ChangelogItem(type: 'opt', text: '知识星球顶栏功能按钮同一行排布并保留间隙，不再紧贴'),
      ChangelogItem(type: 'opt', text: '复盘热力图默认只显示一行 7 天（一周），展开后按 7 列换行显示完整区间'),
      ChangelogItem(type: 'opt', text: '与 PWA 移动端版本号统一为 1.9.3'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.2',
    date: '2026-12-26',
    title: '关于页折叠历史 + 启动自动升级 + 日程更紧凑 + 知识星球顶栏 + 圆形悬浮按钮 + 热力图对齐原型',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '关于锚点页只保留当前版本与最新版本（含更新卡），以往历史版本收进不显眼的「更多 · 历史版本」折叠入口'),
      ChangelogItem(type: 'feat', text: '每次启动检查更新：发现新版本且未被忽略时自动进入「关于锚点」页并直接开始下载安装，不再需要手动点检查更新'),
      ChangelogItem(type: 'opt', text: '日程页日历更紧凑并默认只显示本周（月历不再出现整行空白周），下方任务区可见高度明显增加'),
      ChangelogItem(type: 'fix', text: '知识星球顶栏重排为两行，标题不再被返回按钮与工具按钮挤压遮挡；横竖屏切换图标随状态对调'),
      ChangelogItem(type: 'feat', text: '待办 / 知识库 / 随手记 / 复盘右下角悬浮按钮统一为更小的正圆按钮，知识库图标改为加号'),
      ChangelogItem(type: 'opt', text: '复盘完整热力图对齐原型：14 列小方块、无日期数字、4 档填充、少/多图例，默认显示最近两周'),
      ChangelogItem(type: 'feat', text: '待办视图切换条加入滑动指示动画与触感反馈；状态看板与项目看板改为整屏横向滑动、邻页风琴缩放并带底部页码索引'),
      ChangelogItem(type: 'fix', text: '知识库检索无结果时不再渲染空卡片，直接提示未找到匹配的文档'),
      ChangelogItem(type: 'opt', text: '与 PWA 移动端版本号统一为 1.9.2'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.1',
    date: '2026-12-25',
    title: '设置全屏化 + 页签切换顺滑 + 卡片投影减淡 + 知识库行回归',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置改为全屏页面（跳转新页面，顶部为方形圆角返回/关闭按钮），去掉可视滚动条，二级页与同步/回收站弹层交互保持不变'),
      ChangelogItem(type: 'feat', text: '所有关闭 / 返回按钮统一为立体方形圆角图标按钮，与卡片同一套渐变 + 描边 + 小投影，按压收紧'),
      ChangelogItem(type: 'opt', text: '修复底部菜单切换卡顿：切页签不再触发主题与全部页签重建、去掉整页淡入缩放动画，仅保留底部滑块过渡'),
      ChangelogItem(type: 'opt', text: '全局卡片立体投影整体调淡，层次保留但阴影对比不再过重'),
      ChangelogItem(type: 'opt', text: '知识库恢复为单张分组卡片内平铺行（置顶区 / 目录树），不再逐行独立卡片'),
      ChangelogItem(type: 'opt', text: '与 PWA 移动端版本号统一为 1.9.1'),
    ],
  ),
  ChangelogEntry(
    version: '1.9.0',
    date: '2026-12-25',
    title: '立体卡片 + 设置与关于页重构 + 知识星球横屏',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '全局卡片升级为立体质感：渐变纸面 + 顶部内高光 + 分级投影，按压时投影收紧；纯印皮肤保持平面零投影'),
      ChangelogItem(type: 'feat', text: '设置页改为 iOS 分组内嵌卡片（外观 / 系统 / 数据 / 关于四组），开关与图标统一为移动端样式；新增「本地待办提醒」与「触感反馈」两个开关'),
      ChangelogItem(type: 'feat', text: '「关于锚点」与版本号合并成一行，右侧显示当前版本，发现新版本时带红点；更新日志并入「关于锚点」页：品牌头 → 版本与更新 → 历史版本（可折叠）→ 版权'),
      ChangelogItem(type: 'feat', text: '知识库文档/目录行改为独立卡片并拉开行缝，计数只保留数字并右对齐；更多按钮视觉缩小到 30，点击区域仍保持 40'),
      ChangelogItem(type: 'feat', text: '知识星球成为唯一支持横屏的页面：顶栏一键切换横竖屏，切屏后自动重排全图，退出页面恢复竖屏'),
      ChangelogItem(type: 'feat', text: '新增轻触感反馈（勾选完成、拖拽激活、设置开关切换），可在设置中关闭，默认开启'),
      ChangelogItem(type: 'opt', text: '与 Flutter 原生端版本号统一为 1.9.0'),
    ],
  ),
  ChangelogEntry(
    version: '1.8.0',
    date: '2026-12-25',
    title: '诗境纸色升级 + 图片与排版容错',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '11 套诗境皮肤纸面底色、正文对比度与主按钮强调色整体精修，暖纸系皮肤的玻璃高光与投影层次更细腻'),
      ChangelogItem(type: 'feat', text: 'Markdown 排版语义升级：提示块改用专属语义配色，行内代码改用中性墨底不再与链接撞色，四级及以下标题层级更清晰，中文斜体改为着重号，纯印皮肤零底色填充'),
      ChangelogItem(type: 'feat', text: '代码块支持按逻辑行折行，长行续行自动悬挂缩进，不再被横向挤出屏幕'),
      ChangelogItem(type: 'fix', text: '修复图片路径含圆括号、空格或说明文字含嵌套方括号时图片不加载并残留原始语法的问题'),
      ChangelogItem(type: 'feat', text: '支持安全的居中/左右对齐排版块（段落、div、center 与 HTML 标题），HTML 块级标题也能被目录识别'),
      ChangelogItem(type: 'feat', text: '目录与图片资源扫描补齐 HTML 标题与全部安全图片目标'),
      ChangelogItem(type: 'opt', text: '与 Flutter 原生端版本号统一为 1.8.0'),
    ],
  ),
  ChangelogEntry(
    version: '1.7.0',
    date: '2026-12-25',
    title: '目录浮层修复 + 交互细节打磨',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '修复知识库预览页「目录」悬浮面板错位、被正文裁切与遮挡的问题：面板改为固定在右上角的浮层，带半透明遮罩，点击空白处即可收起'),
      ChangelogItem(type: 'feat', text: '目录面板支持按标题层级缩进，层级结构一目了然'),
      ChangelogItem(type: 'opt', text: '与 Flutter 原生端版本号统一为 1.7.0'),
    ],
  ),
  ChangelogEntry(
    version: '1.6.0',
    date: '2026-12-25',
    title: '知识星球关系图谱 + 附件格式补齐',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '知识库新增「知识星球」关系图谱：把文档之间的引用关系画成可拖拽、可缩放的星图，一眼看清哪些知识是枢纽、哪些是孤岛'),
      ChangelogItem(type: 'feat', text: '星球支持按文件夹自动分簇、四类天体视觉分级（核心枢纽行星 / 关联行星 / 独立孤星 / PDF 晶星），并可用搜索框飞跃定位到任意文档'),
      ChangelogItem(type: 'feat', text: '一键「扫描全库建图」：自动拉取未缓存的文档正文并补全航线，不需要手动逐篇打开'),
      ChangelogItem(type: 'feat', text: '支持 .bmp 与 .avif 两种图片附件：与 PC 端互通的这两种格式图片现在可以正常识别、预览与上传'),
      ChangelogItem(type: 'opt', text: '浏览器不支持 avif 编码时，上传会自动回退到其他常见格式，不会失败'),
    ],
  ),
  ChangelogEntry(
    version: '1.5.0',
    date: '2026-12-24',
    title: '同步数据源三选一：Gitee / GitHub / GitLab',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '同步设置新增「数据源」三选一：除 Gitee 外，现在也可以选 GitHub 或 GitLab 作为同步仓库'),
      ChangelogItem(type: 'feat', text: 'GitHub 支持超过 1MB 的图片 / PDF 附件写入：小文件照常上传，大文件自动改走分块提交，不再因大小限制失败'),
      ChangelogItem(type: 'feat', text: 'GitLab 支持多级分组路径（group/sub/repo），项目路径整段填写即可识别'),
      ChangelogItem(type: 'feat', text: '可直接粘贴完整仓库地址：按当前数据源自动截取路径，填错平台地址会明确提示'),
      ChangelogItem(type: 'opt', text: '同步设置里的标题、仓库路径提示、令牌说明与通道说明随所选数据源自动切换，测试连接与错误提示同步显示对应平台名称'),
      ChangelogItem(type: 'opt', text: '设置页与知识库的同步入口文案随当前数据源显示；备份导出提示改为「不含同步令牌」'),
    ],
  ),
  ChangelogEntry(
    version: '1.4.0',
    date: '2026-12-24',
    title: '提醒来了 + 回收站 + 复盘归档',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置新增「回收站」：被删除的待办与随手记会先留在这里，可逐条恢复、彻底删除或一键清空'),
      ChangelogItem(type: 'feat', text: '复盘页新增「归档」：一键把当前周期的复盘报告写入知识库「复盘/周复盘」等对应目录，已存在时先确认再覆盖'),
      ChangelogItem(type: 'feat', text: '每天首次打开应用时弹出「今日摘要」：一眼看到今日待办、已逾期、未排期与今日已完成数量'),
      ChangelogItem(type: 'feat', text: 'Android 原生端新增待办到期本地提醒：到点弹出系统通知，未授权时在待办页顶部给出开启引导'),
    ],
  ),
  ChangelogEntry(
    version: '1.3.1',
    date: '2026-12-24',
    title: '旧机型兼容性兜底：不再白屏',
    items: <ChangelogItem>[
      ChangelogItem(type: 'fix', text: '修复部分 Android 手机安装后白屏：系统 WebView 版本过低时改为显示可读的「启动诊断」页面，给出更新 WebView 的指引与诊断信息，不再整页空白'),
      ChangelogItem(type: 'fix', text: '启动阶段发生异常时直接展示错误信息与「重新加载」按钮，便于定位问题'),
      ChangelogItem(type: 'opt', text: '为旧版 WebView 补齐脚本运行时能力，并降低脚本语法目标，提升老旧机型启动成功率'),
    ],
  ),
  ChangelogEntry(
    version: '1.3.0',
    date: '2026-12-24',
    title: '数据安全感 + 效率提升 + 细节打磨',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '设置新增「导出备份」与「从备份恢复」：导出 JSON 备份文件（不含 Gitee 令牌），恢复前校验文件并二次确认'),
      ChangelogItem(type: 'feat', text: '待办删除后 Toast 提供「撤销」按钮，可在数秒内恢复刚删除的待办'),
      ChangelogItem(type: 'feat', text: '离线状态实时可见：断网时顶部状态点转为「离线」，恢复联网后自动同步本地改动并提示'),
      ChangelogItem(type: 'feat', text: '待办列表新增「改期」快捷入口：今天 / 明天 / 本周末 / 下周一 / 清除排期，一步完成调整'),
      ChangelogItem(type: 'feat', text: '搜索新增「最近搜索」：自动记住最近 8 条关键词，点击即可复搜，可一键清除'),
      ChangelogItem(type: 'feat', text: '顶部同步状态点可直接点击进入同步设置；异常时在旁边显示「离线」「待推送 N」「超 48h 未同步」'),
      ChangelogItem(type: 'fix', text: '复盘页移除无法分享到微信的系统分享按钮（与复制按钮尺寸不统一），保留复制 Markdown 汇报'),
      ChangelogItem(type: 'feat', text: '随手记支持一键「转文档」：内容原样写入知识库 notes/ 目录，文件名称自动生成'),
      ChangelogItem(type: 'feat', text: '长按主屏图标新增快捷方式：新建待办、新建随手记、直达知识库'),
      ChangelogItem(type: 'opt', text: '知识库目录展开 / 收起新增平滑高度过渡动画，箭头旋转同步跟随（系统「减弱动态效果」下自动关闭）'),
      ChangelogItem(type: 'opt', text: '知识库空状态区分「未配置同步」与「已配置但暂无索引」，并提供「去配置同步」直达按钮'),
      ChangelogItem(type: 'opt', text: '文档搜索明确提示正文检索范围（仅覆盖已打开过的文档），避免误以为漏搜'),
      ChangelogItem(type: 'opt', text: '顶部罗盘去掉重复的今日完成计数，改为细进度条展示完成比例'),
      ChangelogItem(type: 'opt', text: '复盘热力日历默认只显示包含今天的一周（7 天），点「展开全部」查看完整周期'),
      ChangelogItem(type: 'opt', text: '知识库拖拽时的浮动行缩小并靠右贴合，插入位置指示线不再被遮挡'),
      ChangelogItem(type: 'opt', text: '文档预览的文内目录改为悬浮在正文右上角，不再占用正文开头空间'),
      ChangelogItem(type: 'opt', text: '知识库移动进行中改为全屏遮罩与加载提示，避免误触'),
    ],
  ),
  ChangelogEntry(
    version: '1.2.0',
    date: '2026-12-24',
    title: '知识库拖拽体感重做 + 目录置顶 + iOS 分享',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '知识库新增「移动到…」目标目录选择面板，一步完成跨目录移动，不再依赖长按拖拽'),
      ChangelogItem(type: 'feat', text: '移动 / 排序成功后 Toast 新增「撤销」按钮，可在数秒内撤回误操作'),
      ChangelogItem(type: 'feat', text: '知识库收藏置顶支持目录：目录与文件都可置顶，置顶目录点击可展开并定位到目录树'),
      ChangelogItem(type: 'feat', text: 'iOS 设置新增「分享给好友」，直接调起系统分享面板把应用链接发给微信好友（仅 iOS 显示）'),
      ChangelogItem(type: 'opt', text: '拖拽排序重做：触屏长按更跟手、自动滚屏加速、文件可插入到目录前后、落点判定更稳'),
      ChangelogItem(type: 'opt', text: '文件与目录行高加大、操作按钮命中区增大，减少误触与点不中'),
      ChangelogItem(type: 'opt', text: 'Gitee 同步设置改为整行输入框、令牌眼睛图标内嵌在输入框末尾，保存改为输入即自动保存'),
      ChangelogItem(type: 'opt', text: '「测试连接」缩为窄按钮并前置到「立即双向同步」左侧，按钮区更紧凑'),
      ChangelogItem(type: 'opt', text: '复盘完成率竖向水深计去掉「完成率」文字，高度更紧凑'),
    ],
  ),
  ChangelogEntry(
    version: '1.1.0',
    date: '2026-12-24',
    title: '知识库全能力 + 项目看板 + 设置改版',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: '知识库支持 PDF / HTML 只读预览（HTML 预览禁用脚本执行），编辑仅支持 Markdown'),
      ChangelogItem(type: 'feat', text: '知识库新增新建文档 / 新建目录、重命名、创建副本、收藏置顶、复制引用链接'),
      ChangelogItem(type: 'feat', text: '全局搜索支持检索知识库文档（标题 / 路径 / 正文片段），点击直接打开阅读'),
      ChangelogItem(type: 'feat', text: '待办新增「项目看板」：横向多列看板、完成进度、列内直接新建待办；新建待办时可直接创建项目'),
      ChangelogItem(type: 'feat', text: '设置改为分组列表 + 二级详情：主题设置、字体设置、Gitee 同步、存储空间、关于锚点、更新日志'),
      ChangelogItem(type: 'feat', text: '存储空间支持分项清理（文档 / PDF / 图片 / 离线资源），清除缓存保留未推送的本地编辑'),
      ChangelogItem(type: 'opt', text: '顶栏精简为搜索 / 立即同步 / 设置三个入口'),
      ChangelogItem(type: 'opt', text: '知识库拖拽排序新增贯穿整行的插入指示线，并支持目录改名与排序调整'),
      ChangelogItem(type: 'opt', text: '强调色 5 档在所有诗境皮肤下统一生效；浅色 / 深色 / 自动三态可自由切换'),
      ChangelogItem(type: 'fix', text: '修复目录改名后旧目录节点残留在目录索引中的问题'),
      ChangelogItem(type: 'fix', text: '修复目录树中长文件名挤压前后操作按钮、以及竖排省略号显示问题'),
    ],
  ),
  ChangelogEntry(
    version: '1.0.1',
    date: '2026-12-23',
    title: '移动端首个原生包与知识库基础能力',
    items: <ChangelogItem>[
      ChangelogItem(type: 'feat', text: 'Android 原生壳接入更新检查（GitHub Release），启动后自动提示新版本'),
      ChangelogItem(type: 'feat', text: '知识库支持目录树、按需阅读与编辑、冲突副本、图片附件压缩上传'),
      ChangelogItem(type: 'feat', text: '知识库支持长按拖拽排序与跨目录移动'),
      ChangelogItem(type: 'feat', text: 'Gitee 同步配置支持令牌明文显示，并在本地保留配置镜像避免重新配置'),
      ChangelogItem(type: 'opt', text: '复盘、待办、顶部罗盘、深色模式与 Markdown 样式全面对齐 PC 端'),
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
