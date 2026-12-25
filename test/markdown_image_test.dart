import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/markdown_image.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/widgets/anchor_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('markdown_image 扫描与容错（PC v1.8.3 对齐）', () {
    test('括号路径、尖括号路径、嵌套 alt 均可被扫描并提取目标', () {
      const md = '''
![括号图](attachments/b (1).png)

![尖括号](<attachments/d e.png>)

![嵌套 [x] 说明](attachments/c.png)
''';
      final targets = extractMarkdownImageTargets(md);
      expect(targets, contains('attachments/b (1).png'));
      expect(targets, contains('attachments/d e.png'));
      expect(targets, contains('attachments/c.png'));
      expect(targets.length, 3);
    });

    test('scanMarkdownImageAt 正确解析破坏性 alt 与扩展属性', () {
      final hit = scanMarkdownImageAt('![a [x] b](attachments/c (2).png){width=50% align=center}', 0);
      expect(hit, isNotNull);
      expect(hit!.alt, 'a [x] b');
      final spec = parseMarkdownImageSpec(hit.rawTarget, hit.rawAttrs);
      expect(spec.src, 'attachments/c (2).png');
      expect(spec.width, '50%');
      expect(spec.align, HtmlAlign.center);
    });

    test('忽略围栏代码块与行内代码中的图片语法', () {
      const md = '''
```md
![code](attachments/inside.png)
```

行内 `![x](attachments/inline.png)` 不应被提取

![real](attachments/real.png)
''';
      final targets = extractMarkdownImageTargets(md);
      expect(targets, ['attachments/real.png']);
    });

    test('HTML <img> / <picture> 目标提取且阻断 javascript: 协议', () {
      const md = '''
<img src="attachments/a.png" alt="a">
<picture><source srcset="x"><img src="attachments/p (1).png"></picture>
<img src="javascript:alert(1)">
''';
      final targets = extractMarkdownImageTargets(md);
      expect(targets, contains('attachments/a.png'));
      expect(targets, contains('attachments/p (1).png'));
      expect(targets.any((t) => t.toLowerCase().startsWith('javascript:')), isFalse);
    });

    test('normalizeMarkdownImagesForParser 压平括号与嵌套方括号，且不污染普通图片', () {
      const src = '![a [x]](attachments/b (1).png) 和 ![c](attachments/d.png)';
      final norm = normalizeMarkdownImagesForParser(src);
      expect(norm.contains('attachments/b%20%281%29.png'), isTrue);
      expect(norm.contains('![a [x]]'), isFalse);
      expect(norm.contains('![c](attachments/d.png)'), isTrue);
    });
  });

  group('安全 HTML 块解析', () {
    test('matchHtmlBlockHeading 解析单行与跨行标题及对齐', () {
      final lines = [
        '<h2 align="center">章节 <code>一</code></h2>',
        '<h3>',
        '多行',
        '标题',
        '</h3>',
      ];
      final a = matchHtmlBlockHeading(lines, 0);
      expect(a, isNotNull);
      expect(a!.level, 2);
      expect(a.align, HtmlAlign.center);
      expect(a.plainText, '章节 一');
      expect(a.endIdx, 0);

      final b = matchHtmlBlockHeading(lines, 1);
      expect(b, isNotNull);
      expect(b!.level, 3);
      expect(b.plainText, '多行 标题');
      expect(b.endIdx, 4);
    });

    test('matchHtmlParagraphBlock 与 matchHtmlContainerBlock 解析多行块', () {
      final lines = [
        '<p align="center">',
        '第一行',
        '第二行',
        '</p>',
        '<div align="right">',
        '内容',
        '</div>',
      ];
      final p = matchHtmlParagraphBlock(lines, 0);
      expect(p, isNotNull);
      expect(p!.align, HtmlAlign.center);
      expect(p.endIdx, 3);
      expect(p.innerRaw, '第一行\n第二行');

      final c = matchHtmlContainerBlock(lines, 4);
      expect(c, isNotNull);
      expect(c!.align, HtmlAlign.right);
      expect(c.endIdx, 6);
      expect(c.bodyLines, ['内容']);
    });

    test('parseSafeHtmlImgTag 仅提取白名单属性并解析 width/align', () {
      final img = parseSafeHtmlImgTag('src="attachments/a.png" alt="图" width="240" align="center" onclick="evil()"');
      expect(img, isNotNull);
      expect(img!.src, 'attachments/a.png');
      expect(img.spec.width, '240px');
      expect(img.spec.align, HtmlAlign.center);
    });
  });

  group('buildAnchorMarkdownBlocks 渲染与 TOC', () {
    testWidgets('HTML 标题与 Markdown 标题按文档顺序进入 TOC', (tester) async {
      final tokens = resolveAnchorTokens(skinId: 'nautical', brightness: Brightness.light);
      final parsed = buildAnchorMarkdownBlocks(
        source: '''
# 一级标题

<h2 align="center">HTML 标题</h2>
<p align="center"><img src="attachments/a.png" width="50%"></p>

### 三级标题
''',
        tokens: tokens,
        context: await _pumpContext(tester),
      );
      expect(parsed.toc.map((e) => e.text).toList(), ['一级标题', 'HTML 标题', '三级标题']);
      expect(parsed.toc.every((e) => e.blockIndex >= 0 && e.blockIndex < parsed.blocks.length), isTrue);
      expect(parsed.blocks.length, greaterThanOrEqualTo(3));
    });

    testWidgets('图片路径含括号/尖括号/嵌套 alt 不再残留为纯文本', (tester) async {
      final tokens = resolveAnchorTokens(skinId: 'nautical', brightness: Brightness.light);
      final parsed = buildAnchorMarkdownBlocks(
        source: '''
![括号图](attachments/b (1).png)

![尖括号](<attachments/d e.png>)

![嵌套 [x] 说明](attachments/c.png)
''',
        tokens: tokens,
        context: await _pumpContext(tester),
      );
      // 三张图分别成为独立块级图片块
      expect(parsed.blocks.length, 3);
    });

    testWidgets('HTML 注释块静默丢弃，围栏代码块完整保留', (tester) async {
      final tokens = resolveAnchorTokens(skinId: 'pure-print', brightness: Brightness.light);
      final parsed = buildAnchorMarkdownBlocks(
        source: '''
<!-- 这是注释
多行注释 -->

```dart
void main() {
  print('hi');
}
```

正文段落
''',
        tokens: tokens,
        context: await _pumpContext(tester),
      );
      expect(parsed.blocks.length, 2);
    });

    testWidgets('容器块 <center> 内图片可渲染且不崩溃', (tester) async {
      final tokens = resolveAnchorTokens(skinId: 'nautical', brightness: Brightness.light);
      final parsed = buildAnchorMarkdownBlocks(
        source: '''
<center>
<img src="attachments/a.png" width="120">
</center>

正文
''',
        tokens: tokens,
        context: await _pumpContext(tester),
      );
      expect(parsed.blocks.length, greaterThanOrEqualTo(2));
    });
  });

  group('附件路径解析仍可用', () {
    test('resolveDocAssetRelPath 指向 attachments/', () {
      expect(resolveDocAssetRelPath('notes/a.md', '../attachments/x.png'), 'attachments/x.png');
      expect(resolveDocAssetRelPath('a.md', 'attachments/y.png'), 'attachments/y.png');
    });
  });
}

/// 构造一个带 AnchorTokens 主题扩展的真实 BuildContext
Future<BuildContext> _pumpContext(WidgetTester tester) async {
  final tokens = resolveAnchorTokens(skinId: 'nautical', brightness: Brightness.light);
  late BuildContext ctx;
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(extensions: <ThemeExtension<dynamic>>[tokens]),
    home: Builder(
      builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      },
    ),
  ));
  return ctx;
}
