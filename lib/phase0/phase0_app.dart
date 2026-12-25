import 'dart:typed_data';

import 'package:anchor_mobile/phase0/remote_probe.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:dio/dio.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfx/pdfx.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

class Phase0App extends StatefulWidget {
  const Phase0App({super.key});

  @override
  State<Phase0App> createState() => _Phase0AppState();
}

class _Phase0AppState extends State<Phase0App> {
  String _skinId = 'frost-night';
  Brightness _brightness = Brightness.dark;
  String _accentId = 'green';
  int _tabIndex = 0;

  static const _skins = <String>[
    'frost-night',
    'nautical',
    'lapis',
    'bamboo',
    'briefing',
    'column',
    'academic',
    'flexoki',
    'newsprint',
    'xuan',
    'pure-print',
  ];

  static const _accents = <String>['green', 'brass', 'blue', 'chart', 'graphite'];

  @override
  Widget build(BuildContext context) {
    final tokens = resolveAnchorTokens(
      skinId: _skinId,
      brightness: _brightness,
      accentId: _accentId,
    );

    final theme = ThemeData(
      useMaterial3: true,
      brightness: _brightness,
      scaffoldBackgroundColor: tokens.canvas,
      colorScheme: ColorScheme.fromSeed(
        seedColor: tokens.accent,
        brightness: _brightness,
        surface: tokens.surface,
      ),
      extensions: <ThemeExtension<dynamic>>[tokens],
    );

    return MaterialApp(
      title: 'Anchor Phase 0 Lab',
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: _Phase0Shell(
        tokens: tokens,
        skinId: _skinId,
        brightness: _brightness,
        accentId: _accentId,
        tabIndex: _tabIndex,
        skins: _skins,
        accents: _accents,
        onTabChanged: (i) => setState(() => _tabIndex = i),
        onSkinChanged: (s) => setState(() {
          _skinId = s;
          _brightness = (s == 'frost-night') ? Brightness.dark : Brightness.light;
        }),
        onAccentChanged: (a) => setState(() => _accentId = a),
        onToggleBrightness: () => setState(() {
          _brightness = _brightness == Brightness.dark ? Brightness.light : Brightness.dark;
        }),
      ),
    );
  }
}

class _Phase0Shell extends StatelessWidget {
  const _Phase0Shell({
    required this.tokens,
    required this.skinId,
    required this.brightness,
    required this.accentId,
    required this.tabIndex,
    required this.skins,
    required this.accents,
    required this.onTabChanged,
    required this.onSkinChanged,
    required this.onAccentChanged,
    required this.onToggleBrightness,
  });

  final AnchorTokens tokens;
  final String skinId;
  final Brightness brightness;
  final String accentId;
  final int tabIndex;
  final List<String> skins;
  final List<String> accents;
  final ValueChanged<int> onTabChanged;
  final ValueChanged<String> onSkinChanged;
  final ValueChanged<String> onAccentChanged;
  final VoidCallback onToggleBrightness;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        backgroundColor: tokens.glass,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            Icon(LucideIcons.anchor, color: tokens.accent, size: 20),
            const SizedBox(width: 8),
            Text(
              '锚点 · 阶段 0 验证',
              style: TextStyle(
                color: tokens.text1,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '切换明暗极性',
            icon: Icon(
              brightness == Brightness.dark ? LucideIcons.sun : LucideIcons.moon,
              color: tokens.text2,
              size: 19,
            ),
            onPressed: onToggleBrightness,
          ),
        ],
      ),
      body: IndexedStack(
        index: tabIndex,
        children: [
          _TasksThemeSampleTab(
            tokens: tokens,
            skinId: skinId,
            accentId: accentId,
            skins: skins,
            accents: accents,
            onSkinChanged: onSkinChanged,
            onAccentChanged: onAccentChanged,
          ),
          _MarkdownAndImeTab(tokens: tokens),
          _CapabilitiesLabTab(tokens: tokens),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: tokens.glass,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: tokens.hairline),
            ),
            child: Row(
              children: [
                _NavPill(
                  tokens: tokens,
                  icon: LucideIcons.circleCheck,
                  label: '主题样张',
                  active: tabIndex == 0,
                  onTap: () => onTabChanged(0),
                ),
                _NavPill(
                  tokens: tokens,
                  icon: LucideIcons.bookOpen,
                  label: 'TOC/输入法',
                  active: tabIndex == 1,
                  onTap: () => onTabChanged(1),
                ),
                _NavPill(
                  tokens: tokens,
                  icon: LucideIcons.flaskConical,
                  label: '能力实验',
                  active: tabIndex == 2,
                  onTap: () => onTabChanged(2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavPill extends StatelessWidget {
  const _NavPill({
    required this.tokens,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final AnchorTokens tokens;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? tokens.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: active ? tokens.accent : tokens.text3),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: active ? tokens.accent : tokens.text3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TasksThemeSampleTab extends StatefulWidget {
  const _TasksThemeSampleTab({
    required this.tokens,
    required this.skinId,
    required this.accentId,
    required this.skins,
    required this.accents,
    required this.onSkinChanged,
    required this.onAccentChanged,
  });

  final AnchorTokens tokens;
  final String skinId;
  final String accentId;
  final List<String> skins;
  final List<String> accents;
  final ValueChanged<String> onSkinChanged;
  final ValueChanged<String> onAccentChanged;

  @override
  State<_TasksThemeSampleTab> createState() => _TasksThemeSampleTabState();
}

class _TasksThemeSampleTabState extends State<_TasksThemeSampleTab> {
  final Set<int> _done = {2};

  static const _sampleTasks = [
    (title: '验证 11 套诗境皮肤与 5 档强调色还原度', prio: 'P1', status: '进行中', proj: 'Flutter 阶段 0'),
    (title: '真机测试中文 PDF 渲染与 CMap 字体支持', prio: 'P2', status: '待确认', proj: '知识库'),
    (title: '导出 6 份跨语言 Golden Fixtures 契约', prio: 'P2', status: '已完成', proj: '核心引擎'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text('诗境皮肤 (${widget.skinId})', style: TextStyle(color: t.text2, fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: widget.skins.map((s) {
            final selected = s == widget.skinId;
            return ChoiceChip(
              label: Text(s, style: TextStyle(fontSize: 11.5, color: selected ? t.accentInk : t.text2)),
              selected: selected,
              selectedColor: t.accent,
              backgroundColor: t.bgCard,
              side: BorderSide(color: t.hairline),
              onSelected: (_) => widget.onSkinChanged(s),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        Text('强调色 (${widget.accentId})', style: TextStyle(color: t.text2, fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: widget.accents.map((a) {
            final selected = a == widget.accentId;
            return ChoiceChip(
              label: Text(a, style: TextStyle(fontSize: 11.5, color: selected ? t.accentInk : t.text2)),
              selected: selected,
              selectedColor: t.accent,
              backgroundColor: t.bgCard,
              side: BorderSide(color: t.hairline),
              onSelected: (_) => widget.onAccentChanged(a),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < _sampleTasks.length; i++) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.bgCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.hairline),
            ),
            child: InkWell(
              onTap: () => setState(() {
                if (!_done.add(i)) _done.remove(i);
              }),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _done.contains(i) ? LucideIcons.circleCheck : LucideIcons.circle,
                    color: _done.contains(i) ? t.accent : t.text3,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _sampleTasks[i].title,
                          style: TextStyle(
                            color: _done.contains(i) ? t.text3 : t.text1,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            decoration: _done.contains(i) ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          children: [
                            _TagChip(
                              label: _sampleTasks[i].prio,
                              bg: i == 0 ? t.statusRedSoft : t.statusOrangeSoft,
                              fg: i == 0 ? t.statusRed : t.statusOrange,
                            ),
                            _TagChip(label: _sampleTasks[i].status, bg: t.accentSoft, fg: t.accent),
                            _TagChip(label: _sampleTasks[i].proj, bg: t.bgSubtle, fg: t.text2),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}

class _MarkdownAndImeTab extends StatefulWidget {
  const _MarkdownAndImeTab({required this.tokens});

  final AnchorTokens tokens;

  @override
  State<_MarkdownAndImeTab> createState() => _MarkdownAndImeTabState();
}

class _MarkdownAndImeTabState extends State<_MarkdownAndImeTab> {
  final ItemScrollController _scrollController = ItemScrollController();
  final TextEditingController _imeController = TextEditingController(
    text: '# 中文输入法组合态测试\n\n请在此连续输入拼音、退格、换行与选区复制，观察下方 composing 状态。',
  );
  String _composingInfo = 'composing: empty';

  late final List<({String heading, String body})> _sections = List.generate(
    12,
    (i) => (
      heading: '第 ${i + 1} 节 · 同步与渲染契约验证',
      body: '这是用于验证长 Markdown 文档渲染、TOC 精准跳转到任意离屏章节以及跨段落文本选中复制的测试段落 #$i。'
          'Anchor Mobile 要求与 PC 端保持完全一致的 JSON 落盘格式与 LWW 合并语义。',
    ),
  );

  @override
  void initState() {
    super.initState();
    _imeController.addListener(() {
      final c = _imeController.value.composing;
      setState(() {
        _composingInfo = c.isValid ? 'composing: ${c.start}..${c.end} ("${c.textInside(_imeController.text)}")' : 'composing: empty';
      });
    });
  }

  @override
  void dispose() {
    _imeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('TOC 精准跳转：', style: TextStyle(color: t.text2, fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [0, 3, 7, 11].map((idx) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text('跳到第 ${idx + 1} 节', style: TextStyle(fontSize: 11.5, color: t.accent)),
                              backgroundColor: t.accentSoft,
                              side: BorderSide.none,
                              onPressed: () {
                                _scrollController.scrollTo(
                                  index: idx,
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOutCubic,
                                );
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: t.bgCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _imeController,
                      maxLines: 3,
                      style: TextStyle(color: t.text1, fontSize: 13.5),
                      decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                    ),
                    Text(_composingInfo, style: TextStyle(color: t.text3, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SelectionArea(
            child: ScrollablePositionedList.builder(
              itemScrollController: _scrollController,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
              itemCount: _sections.length,
              itemBuilder: (context, index) {
                final sec = _sections[index];
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.bgCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(sec.heading, style: TextStyle(color: t.text1, fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(sec.body, style: TextStyle(color: t.text2, fontSize: 13.5, height: 1.65)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _CapabilitiesLabTab extends StatefulWidget {
  const _CapabilitiesLabTab({required this.tokens});

  final AnchorTokens tokens;

  @override
  State<_CapabilitiesLabTab> createState() => _CapabilitiesLabTabState();
}

class _CapabilitiesLabTabState extends State<_CapabilitiesLabTab> {
  RemoteProviderKind _provider = RemoteProviderKind.gitee;
  final _repoCtrl = TextEditingController();
  final _branchCtrl = TextEditingController(text: 'main');
  final _tokenCtrl = TextEditingController();
  final _pdfUrlCtrl = TextEditingController(
    text: 'https://raw.githubusercontent.com/mozilla/pdf.js/master/web/compressed.tracemonkey-pldi-09.pdf',
  );
  final _secureStorage = const FlutterSecureStorage();
  final _notifications = FlutterLocalNotificationsPlugin();

  String _probeLog = '尚未测试直连';
  String _notifyLog = '尚未测试本地通知';
  String _secureLog = '尚未测试安全存储';
  bool _probing = false;

  @override
  void dispose() {
    _repoCtrl.dispose();
    _branchCtrl.dispose();
    _tokenCtrl.dispose();
    _pdfUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _runProbe() async {
    setState(() {
      _probing = true;
      _probeLog = '正在直连测试...';
    });
    final res = await Phase0RemoteProbe().probe(
      provider: _provider,
      repoPath: _repoCtrl.text,
      branch: _branchCtrl.text,
      token: _tokenCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probeLog = res.summary;
    });
  }

  Future<void> _testSecureStorage() async {
    try {
      await _secureStorage.write(key: 'phase0_probe_token', value: 'ok-${DateTime.now().millisecondsSinceEpoch}');
      final val = await _secureStorage.read(key: 'phase0_probe_token');
      await _secureStorage.delete(key: 'phase0_probe_token');
      setState(() => _secureLog = 'Keystore/Keychain 读写删除通过 ($val)');
    } catch (e) {
      setState(() => _secureLog = '安全存储失败: $e');
    }
  }

  Future<void> _testNotification() async {
    try {
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _notifications.initialize(settings: initSettings);
      await _notifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _notifications.show(
        id: 1001,
        title: 'Anchor 阶段 0 通知验证',
        body: '本地通知通道已打通（Android / iOS 原生）',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'anchor_phase0',
            'Anchor Reminders',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
      setState(() => _notifyLog = '已发送测试通知 ✓');
    } catch (e) {
      setState(() => _notifyLog = '通知测试失败: $e');
    }
  }

  void _openAssetPdfPreview() {
    final controller = PdfControllerPinch(
      document: PdfDocument.openAsset('assets/sample_phase0.pdf'),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('pdfx 离线样例 PDF 预览')),
          body: PdfViewPinch(controller: controller),
        ),
      ),
    );
  }

  void _openPdfPreview() {
    final url = _pdfUrlCtrl.text.trim();
    if (url.isEmpty) return;
    final controller = PdfControllerPinch(
      document: Dio()
          .get<List<int>>(url, options: Options(responseType: ResponseType.bytes))
          .then((r) => PdfDocument.openData(Uint8List.fromList(r.data ?? const <int>[]))),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('pdfx 原生 PDF 预览验证')),
          body: PdfViewPinch(controller: controller),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _LabCard(
          tokens: t,
          title: '1. dio 直连三家仓库（无 CORS / 免代理）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<RemoteProviderKind>(
                segments: const [
                  ButtonSegment(value: RemoteProviderKind.gitee, label: Text('Gitee')),
                  ButtonSegment(value: RemoteProviderKind.github, label: Text('GitHub')),
                  ButtonSegment(value: RemoteProviderKind.gitlab, label: Text('GitLab')),
                ],
                selected: {_provider},
                onSelectionChanged: (s) => setState(() => _provider = s.first),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _repoCtrl,
                decoration: const InputDecoration(labelText: '仓库路径 (owner/repo)', isDense: true),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _branchCtrl,
                decoration: const InputDecoration(labelText: '分支', isDense: true),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _tokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: '私人令牌 (Private Token)', isDense: true),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _probing ? null : _runProbe,
                child: Text(_probing ? '测试中...' : '测试直连 branch + tree'),
              ),
              const SizedBox(height: 6),
              Text(_probeLog, style: TextStyle(color: t.text2, fontSize: 12)),
            ],
          ),
        ),
        _LabCard(
          tokens: t,
          title: '2. 安全存储 (flutter_secure_storage) & 本地通知',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(onPressed: _testSecureStorage, child: const Text('测试 Keystore 读写')),
                  FilledButton(onPressed: _testNotification, child: const Text('弹出本地测试通知')),
                ],
              ),
              const SizedBox(height: 6),
              Text(_secureLog, style: TextStyle(color: t.text2, fontSize: 12)),
              Text(_notifyLog, style: TextStyle(color: t.text2, fontSize: 12)),
            ],
          ),
        ),
        _LabCard(
          tokens: t,
          title: '3. pdfx 原生 PDF 渲染验证',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilledButton(
                onPressed: _openAssetPdfPreview,
                child: const Text('打开内置离线样例 PDF（推荐）'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pdfUrlCtrl,
                decoration: const InputDecoration(labelText: '或输入国内可访问的 PDF URL', isDense: true),
              ),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: _openPdfPreview, child: const Text('按 URL 拉取预览')),
            ],
          ),
        ),
      ],
    );
  }
}

class _LabCard extends StatelessWidget {
  const _LabCard({required this.tokens, required this.title, required this.child});

  final AnchorTokens tokens;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: tokens.text1, fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
