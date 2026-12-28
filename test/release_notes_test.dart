import 'package:anchor_mobile/domain/changelog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tools/release_notes.dart';

void main() {
  group('Release 正文生成（tools/release_notes.dart）', () {
    test('v1.9.5 正文为逐条变更，不含下载链接且不超过端上截断上限', () {
      final entry = getChangelogByVersion('1.9.5');
      expect(entry, isNotNull);
      final body = renderReleaseNotes(entry!);
      expect(body, isNotEmpty);
      expect(body.length, lessThanOrEqualTo(kMaxReleaseNotesChars));
      expect(body.length, lessThan(500), reason: 'v1.9.3 升级弹框按 500 字截断');
      expect(body.length, lessThan(400), reason: 'v1.9.4 更新卡按 400 字截断');
      for (final bad in ['http', '.apk', 'SHA-256', 'sha256', '国内镜像', '直连']) {
        expect(body.contains(bad), isFalse, reason: '正文不应包含 $bad');
      }
      expect(body, contains('- 【修复】'));
      expect(body, contains('- 【新增】'));
      expect(body, contains('- 【优化】'));
      expect(body, isNot(contains('版本号统一为')), reason: '版本号统一类凑数条目被省略');
    });

    test('超长时按整条裁剪并追加收尾条目', () {
      const entry = ChangelogEntry(
        version: '9.9.9',
        date: '2026-12-28',
        title: 't',
        items: [
          ChangelogItem(type: 'fix', text: '第一条'),
          ChangelogItem(type: 'fix', text: '第二条很长很长很长很长很长很长很长很长很长很长'),
          ChangelogItem(type: 'fix', text: '第三条'),
        ],
      );
      final body = renderReleaseNotes(entry, maxChars: 40);
      expect(body, contains('- 【修复】第一条'));
      expect(body, contains(kTruncatedTail));
      expect(body, isNot(contains('第二条')));
      expect(body.length, lessThanOrEqualTo(40));
    });
  });

  group('远端正文回退解析（v1.9.5 起支持【类别】前缀）', () {
    test('解析 - 【修复】/【新增】/【优化】 前缀为类别标签', () {
      const notes = '- 【修复】修复存储空间 0 B\n'
          '- 【新增】新增启动过渡页\n'
          '- 【优化】顶栏改版\n'
          '- 普通条目';
      final items = updateHighlights('9.9.9', notes);
      expect(items.map((e) => e.type).toList(), ['fix', 'feat', 'opt', '']);
      expect(items.map((e) => e.text).toList(), ['修复存储空间 0 B', '新增启动过渡页', '顶栏改版', '普通条目']);
    });

    test('v1.9.5 生成的正文可被回退解析且条目数与内置一致', () {
      final entry = getChangelogByVersion('1.9.5')!;
      final generated = renderReleaseNotes(entry);
      final parsed = updateHighlights('9.9.9', generated);
      final builtin = entry.items.where((it) => !it.text.startsWith('与 PWA 移动端版本号统一')).toList();
      expect(parsed.length, builtin.length);
      for (var i = 0; i < parsed.length; i++) {
        expect(parsed[i].type, builtin[i].type);
        expect(parsed[i].text, builtin[i].text);
      }
    });
  });
}
