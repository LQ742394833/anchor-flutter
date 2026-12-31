/// Lightweight bilingual dictionary (`zh` / `en`) for Anchor Mobile.
/// Zero hardcoded strings in UI widgets; switches live with `UiPrefs.lang`.
class AnchorStrings {
  const AnchorStrings(this.lang);

  final String lang;
  bool get isEn => lang == 'en';

  String t(String zh, String en) => isEn ? en : zh;

  // Tabs
  String get tabTasks => t('待办', 'Tasks');
  String get tabSchedule => t('日程', 'Schedule');
  String get tabKnowledge => t('知识库', 'Docs');
  String get tabNotes => t('随手记', 'Notes');
  String get tabReview => t('复盘', 'Review');

  // App bar & common
  String get appName => t('锚点', 'Anchor');
  String get search => t('搜索', 'Search');
  String get sync => t('同步', 'Sync');
  String get settings => t('设置', 'Settings');
  String get save => t('保存', 'Save');
  String get cancel => t('取消', 'Cancel');
  String get delete => t('删除', 'Delete');
  String get confirm => t('确认', 'Confirm');
  String get undo => t('撤销', 'Undo');
  String get edit => t('编辑', 'Edit');
  String get create => t('新建', 'New');
  String get close => t('关闭', 'Close');
  String get all => t('全部', 'All');
  String get none => t('无', 'None');
  String get today => t('今天', 'Today');
  String get tomorrow => t('明天', 'Tomorrow');
  String get yesterday => t('昨天', 'Yesterday');

  // Sync status
  String get syncSyncing => t('同步中…', 'Syncing…');
  String get syncUnconfigured => t('未配置同步', 'Not configured');
  String get syncError => t('同步异常', 'Sync error');
  String syncPending(int n) => isEn ? '$n pending' : '待推送 $n';
  String get syncUnsynced => t('未同步', 'Not synced');
  String get syncSynced => t('已同步', 'Synced');
  String get syncStale => t('>48h 未同步', '>48h stale');

  // Sync drawer
  String get syncTitle => t('Git 远端同步', 'Git Remote Sync');
  String get syncProvider => t('数据源', 'Provider');
  String get syncRepo => t('仓库路径', 'Repository');
  String get syncRepoHint => t('例如：owner/anchor-data', 'e.g. owner/anchor-data');
  String get syncBranch => t('分支', 'Branch');
  String get syncToken => t('私人令牌 (Token)', 'Personal Access Token');
  String get syncTokenHint => t('仅加密保存在本机安全存储中', 'Stored encrypted in device keychain');
  String get syncAutoPull => t('启动/回前台自动拉取', 'Auto-pull on resume');
  String get syncAutoPush => t('修改后自动推送（2.5 秒去抖）', 'Auto-push after edits (2.5s)');
  String get syncTestConn => t('测试连接', 'Test Connection');
  String get syncNow => t('立即同步', 'Sync Now');
  String get syncDangerZone => t('危险操作', 'Danger Zone');
  String get syncClearLocal => t('清空本地缓存与工作区', 'Clear Local Data');
  String get syncClearConfirm => t(
        '将清空本机缓存的任务、随手记、文档与同步状态（不会删除远端仓库）。确认继续？',
        'Clears local tasks, notes, cached docs, and sync state (remote repo untouched). Continue?',
      );

  // Tasks
  String get filterToday => t('今日', 'Today');
  String get filterOverdue => t('逾期', 'Overdue');
  String get filterWeek => t('本周', 'Week');
  String get filterMonth => t('本月', 'Month');
  String get filterAll => t('全部', 'All');
  String get filterDone => t('已完成', 'Done');
  String get newTask => t('新建待办', 'New Task');
  String get editTask => t('编辑待办', 'Edit Task');
  String get taskTitleHint => t('输入待办标题或首行摘要…', 'Task title or summary…');
  String get taskNoteHint => t('支持 Markdown 与 - [ ] 子清单…', 'Markdown & - [ ] checklists…');
  String get priority => t('优先级', 'Priority');
  String get status => t('状态', 'Status');
  String get project => t('项目', 'Project');
  String get newProject => t('+ 新建项目', '+ New Project');
  String get dueDate => t('截止日期', 'Due Date');
  String get clearDate => t('清除日期', 'Clear');
  String get postponeOverdue => t('顺延逾期到今天', 'Move overdue to today');
  String get noTasks => t('暂无匹配待办', 'No matching tasks');
  // 待办详情（只读预览态，v1.9.6）：默认先看 Markdown 渲染后的正文，再决定是否编辑
  String get taskDetail => t('待办详情', 'Task Details');
  String get taskEmptyBody => t('这条待办还没有正文内容，点右上角「编辑」补充。', 'No content yet. Tap Edit at top right to add details.');
  String get deleteTaskConfirmTitle => t('删除这条待办？', 'Delete this task?');
  String get deleteTaskConfirmMsg => t(
        '删除采用软删除：本地立即隐藏并随下次同步通知 PC 端，3 天后彻底清理。',
        'Soft delete: hidden locally now, desktop notified on next sync, purged after 3 days.',
      );
  String get taskNoProject => t('未分类', 'Uncategorized');
  String get taskUnscheduled => t('未排期', 'Unscheduled');
  String attachmentCountLabel(int n) => t('图片附件（$n）', 'Images ($n)');
  String get taskTitlePlaceholder => t('未命名待办', 'Untitled task');

  String statusLabel(String status) => switch (status) {
        'todo' => t('待办', 'To Do'),
        'doing' => t('进行中', 'Doing'),
        'confirm' => t('待确认', 'Confirm'),
        'done' => t('已完成', 'Done'),
        _ => status,
      };

  // Notes
  String get newNote => t('新建随手记', 'New Note');
  String get editNote => t('编辑随手记', 'Edit Note');
  String get noteSearchHint => t('搜索随手记内容或标签…', 'Search notes or tags…');
  String get noteTextHint => t('记录灵感、会议要点、工作片段（支持 Markdown）…', 'Capture ideas or meeting notes (Markdown)…');
  String get noteTagsHint => t('标签（空格或逗号分隔，最多 6 个）', 'Tags (space/comma separated, max 6)');
  String get convertToTask => t('转为待办', 'To Task');
  String get preview => t('预览', 'Preview');
  String get source => t('源码', 'Source');
  String get noNotes => t('还没有随手记，点击右下角开始记录', 'No notes yet. Tap + to capture one.');
  String get noteDetail => t('随手记详情', 'Note Details');
  String get noteEmptyBody => t('这条随手记还没有正文，点右上角「编辑」补充。', 'No content yet. Tap Edit at top right to add text.');
  String get deleteNoteConfirmTitle => t('删除这条随手记？', 'Delete this note?');
  String get deleteNoteConfirmMsg => t(
        '删除采用软删除：本地立即隐藏并随下次同步通知 PC 端，3 天后彻底清理。',
        'Soft delete: hidden locally now, desktop notified on next sync, purged after 3 days.',
      );

  // Schedule
  String get weekView => t('周历', 'Week');
  String get monthView => t('月历', 'Month');
  String get unscheduled => t('未排期任务', 'Unscheduled');
  String get scheduleToDay => t('排入此日', 'Schedule');
  String get addToDay => t('排入新任务', 'Add Task');
  String get noDayTasks => t('当日暂无排期任务', 'No tasks scheduled for this day');

  // Knowledge
  String get kbSearchHint => t('搜索文档标题或正文…', 'Search doc title or content…');
  String get kbPinned => t('收藏置顶', 'Pinned');
  String get kbEmpty => t('暂无文档，请先配置并同步远端仓库', 'No docs yet. Configure and sync your Git repo.');
  String get kbNewDoc => t('新建文档', 'New Doc');
  String get kbDocPathHint => t('相对路径，如：工作/周报.md', 'Relative path, e.g. work/weekly.md');
  String get kbPin => t('置顶', 'Pin');
  String get kbUnpin => t('取消置顶', 'Unpin');
  String get kbLoading => t('正在加载文档…', 'Loading document…');
  String get kbReadOnlyHint => t('当前格式仅支持只读预览', 'Read-only preview for this format');

  // Review
  String get revDay => t('日', 'Day');
  String get revWeek => t('周', 'Week');
  String get revMonth => t('月', 'Month');
  String get revYear => t('年', 'Year');
  String get revCompleted => t('完成', 'Done');
  String get revCreated => t('新建', 'Created');
  String get revDocs => t('文档', 'Docs');
  String get revNotes => t('灵感', 'Notes');
  String get revCompletionRate => t('完成率', 'Completion');
  String get revHeatmap => t('完成热力日历', 'Activity Heatmap');
  String get revExpand => t('展开全部', 'Expand');
  String get revCollapse => t('收起', 'Collapse');
  String get revRiskTitle => t('风险与待跟进', 'Risks & Follow-ups');
  String get revEnergy => t('项目精力分布', 'Project Distribution');
  String get revCopyMd => t('复制 Markdown 汇报', 'Copy Markdown Report');

  // Settings
  String get setAppearance => t('外观与主题', 'Appearance & Theme');
  String get setMode => t('明暗模式', 'Theme Mode');
  String get setModeSystem => t('跟随系统', 'System');
  String get setModeLight => t('浅色', 'Light');
  String get setModeDark => t('深色', 'Dark');
  String get setSkin => t('诗境皮肤（11 套）', 'Poetic Skins (11)');
  String get setAccent => t('强调色', 'Accent Color');
  String get setFontScale => t('字体大小', 'Font Size');
  String get setLanguage => t('界面语言', 'Language');
  String get setNavStyle => t('导航样式', 'Navigation Style');
  String get navStyleWave => t('水波底栏', 'Water Ripple');
  String get navStyleCapsule => t('液态胶囊', 'Liquid Capsule');
  String get navStyleAssistive => t('悬浮球', 'Floating Orb');
  String get navStyleWaveDesc => t(
        '底部常驻导航栏，选中项轻盈浮起并带柔和光晕，单手切换顺手自然',
        'Docked bottom bar with a gently lifted active orb and soft glow',
      );
  String get navStyleCapsuleDesc => t(
        '底部悬浮磨砂胶囊，切换页签时滑块顺滑跟随，轻盈通透',
        'Floating frosted capsule with a smooth gliding indicator',
      );
  String get navStyleAssistiveDesc => t(
        '收起底栏换取更大阅读视野，拖至边缘自动贴边收纳，轻点展开快捷菜单',
        'Hides the bottom bar for more screen space; tucks to the edge and opens a quick menu on tap',
      );
  String navStyleLabel(String style) => switch (style) {
        'capsule' => navStyleCapsule,
        'assistive' => navStyleAssistive,
        _ => navStyleWave,
      };
  String get setAbout => t('关于锚点', 'About Anchor');
  String get setSyncEntry => t('Git 同步设置', 'Git Sync Settings');
}
