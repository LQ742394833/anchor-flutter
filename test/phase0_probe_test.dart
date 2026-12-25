import 'package:anchor_mobile/phase0/phase0_app.dart';
import 'package:anchor_mobile/phase0/remote_probe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decodeRemoteBase64ToUtf8 strips newlines and decodes UTF-8 Chinese', () {
    // "锚点同步测试" in base64 with embedded line breaks
    const raw = '6ZSa54K5\n5ZCM5q2l\r\n5rWL6K+V\n';
    expect(decodeRemoteBase64ToUtf8(raw), '锚点同步测试');
  });

  test('redactSensitiveUrl masks access_token query values', () {
    const url = 'https://gitee.com/api/v5/repos/a/b/branches/main?access_token=secret123&recursive=1';
    expect(
      redactSensitiveUrl(url),
      'https://gitee.com/api/v5/repos/a/b/branches/main?access_token=***&recursive=1',
    );
  });

  testWidgets('Phase0App renders theme sample and switches tabs', (tester) async {
    await tester.pumpWidget(const Phase0App());
    expect(find.text('锚点 · 阶段 0 验证'), findsOneWidget);
    expect(find.text('主题样张'), findsOneWidget);

    await tester.tap(find.text('TOC/输入法'));
    await tester.pumpAndSettle();
    expect(find.text('TOC 精准跳转：'), findsOneWidget);

    await tester.tap(find.text('能力实验'));
    await tester.pumpAndSettle();
    expect(find.text('1. dio 直连三家仓库（无 CORS / 免代理）'), findsOneWidget);
  });
}
