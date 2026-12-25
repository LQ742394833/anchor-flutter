import 'package:anchor_mobile/services/app_updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppUpdater pure helpers', () {
    test('isNewerSemver compares major/minor/patch accurately', () {
      expect(isNewerSemver('v1.0.1', '1.0.0'), isTrue);
      expect(isNewerSemver('1.2.0', '1.1.9'), isTrue);
      expect(isNewerSemver('2.0.0', '1.9.9'), isTrue);
      expect(isNewerSemver('1.0.0', '1.0.0'), isFalse);
      expect(isNewerSemver('0.9.9', '1.0.0'), isFalse);
    });

    test('parseReleasePayload prefers arm64 APK asset', () {
      final res = parseReleasePayload(
        <String, dynamic>{
          'tag_name': 'v1.1.0',
          'body': 'Added online updater',
          'html_url': 'https://github.com/u/r/releases/tag/v1.1.0',
          'assets': [
            {
              'name': 'anchor-flutter-v1.1.0-armeabi-v7a.apk',
              'browser_download_url': 'https://example.com/v7a.apk',
            },
            {
              'name': 'anchor-flutter-v1.1.0-arm64-v8a.apk',
              'browser_download_url': 'https://example.com/arm64.apk',
            },
          ],
        },
        currentVersion: '1.0.0',
        source: 'github',
        fallbackHtmlUrl: 'https://github.com/u/r/releases/latest',
      );
      expect(res.available, isTrue);
      expect(res.latestVersion, '1.1.0');
      expect(res.downloadUrl, 'https://example.com/arm64.apk');
      expect(res.source, 'github');
    });

    test('buildApkDownloadCandidates prepends China mirrors for GitHub URLs', () {
      const gh = 'https://github.com/u/r/releases/download/v1.0.6/app.apk';
      final list = buildApkDownloadCandidates(gh);
      expect(list.length, 4);
      expect(list.first, 'https://gh-proxy.com/$gh');
      expect(list.last, gh);
      // ghfast.top 已失效，不得再作为候选（否则会卡到接收超时）
      expect(list.any((u) => u.contains('ghfast.top')), isFalse);
      expect(buildApkDownloadCandidates('https://gitee.com/u/r/a.apk'), ['https://gitee.com/u/r/a.apk']);
    });

    test('probeApkCandidates keeps only reachable candidates', () async {
      final list = await probeApkCandidates(
        <String>['https://dead.example/a.apk', 'https://ok.example/a.apk'],
        (url) async => url.contains('ok.'),
        timeout: const Duration(milliseconds: 200),
      );
      expect(list, ['https://ok.example/a.apk']);
    });

    test('probeApkCandidates returns empty when all candidates fail', () async {
      final list = await probeApkCandidates(
        <String>['https://a.example/a.apk', 'https://b.example/a.apk'],
        (url) async => throw StateError('boom'),
        timeout: const Duration(milliseconds: 200),
      );
      expect(list, isEmpty);
    });
  });
}
