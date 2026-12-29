import 'dart:convert';
import 'dart:typed_data';

import 'package:anchor_mobile/sync/gitee_client.dart';
import 'package:anchor_mobile/sync/github_client.dart';
import 'package:anchor_mobile/sync/gitlab_client.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 拦截 Dio 请求的假适配器：按 (path, query) 返回预设 JSON，不触网。
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.responder);

  final dynamic Function(String path, Map<String, dynamic> query) responder;
  final List<String> paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    paths.add(path);
    final data = responder(path, options.uri.queryParameters);
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const t1 = '2026-12-29T10:00:00+08:00';
  const t2 = '2026-12-29T11:30:00+08:00';
  final ts2 = DateTime.parse(t2).millisecondsSinceEpoch;

  group('提交历史解析公共工具', () {
    test('parseCommitTimestamp 解析 ISO-8601，非法值返回 0', () {
      expect(parseCommitTimestamp(t2), ts2);
      expect(parseCommitTimestamp(null), 0);
      expect(parseCommitTimestamp('not-a-date'), 0);
    });

    test('selectCommitWindow 在 fromSha 处截止并转为时间升序', () {
      final list = <({String sha, int timestamp})>[
        (sha: 'c3', timestamp: 3),
        (sha: 'c2', timestamp: 2),
        (sha: 'c1', timestamp: 1),
      ];
      final window = selectCommitWindow(list, 'c1');
      expect(window.map((c) => c.sha).toList(), <String>['c2', 'c3']);
      expect(selectCommitWindow(list, 'c3'), isEmpty);
    });

    test('selectCommitWindow 最多回溯 kMaxCommitDetails 个提交', () {
      final list = List<({String sha, int timestamp})>.generate(
        kMaxCommitDetails + 20,
        (i) => (sha: 'c${kMaxCommitDetails + 20 - i}', timestamp: kMaxCommitDetails + 20 - i),
      );
      final window = selectCommitWindow(list, null);
      expect(window.length, kMaxCommitDetails);
      expect(window.first.sha, 'c21');
      expect(window.last.sha, 'c${kMaxCommitDetails + 20}');
    });
  });

  test('GiteeClient.getCommits 解析列表与单提交 files', () async {
    final adapter = _StubAdapter((path, query) {
      if (path.endsWith('/commits')) {
        return <dynamic>[
          <String, dynamic>{'sha': 'c2', 'commit': <String, dynamic>{'author': <String, dynamic>{'date': t2}}},
          <String, dynamic>{'sha': 'c1', 'commit': <String, dynamic>{'author': <String, dynamic>{'date': t1}}},
        ];
      }
      if (path.endsWith('/commits/c2')) {
        return <String, dynamic>{
          'commit': <String, dynamic>{'author': <String, dynamic>{'date': t2}},
          'files': <dynamic>[
            <String, dynamic>{'filename': 'docs/工作/日报.md', 'status': 'modified'},
          ],
        };
      }
      return <String, dynamic>{};
    });
    final client = GiteeClient(owner: 'u', repo: 'r', token: 'tok', dio: Dio()..httpClientAdapter = adapter);

    final commits = await client.getCommits('c1', 'c2');

    expect(commits.length, 1);
    expect(commits.single.sha, 'c2');
    expect(commits.single.timestamp, ts2);
    expect(commits.single.files, <String>['docs/工作/日报.md']);
  });

  test('GitHubClient.getCommits 解析列表与单提交 files', () async {
    final adapter = _StubAdapter((path, query) {
      if (path.endsWith('/commits')) {
        return <dynamic>[
          <String, dynamic>{'sha': 'c2', 'commit': <String, dynamic>{'author': <String, dynamic>{'date': t2}}},
          <String, dynamic>{'sha': 'c1', 'commit': <String, dynamic>{'author': <String, dynamic>{'date': t1}}},
        ];
      }
      if (path.endsWith('/commits/c2')) {
        return <String, dynamic>{
          'commit': <String, dynamic>{'author': <String, dynamic>{'date': t2}},
          'files': <dynamic>[
            <String, dynamic>{'filename': 'docs/a.md', 'status': 'added'},
          ],
        };
      }
      return <String, dynamic>{};
    });
    final client = GitHubClient(owner: 'u', repo: 'r', token: 'tok', dio: Dio()..httpClientAdapter = adapter);

    final commits = await client.getCommits('c1', 'c2');

    expect(commits.length, 1);
    expect(commits.single.timestamp, ts2);
    expect(commits.single.files, <String>['docs/a.md']);
  });

  test('GitLabClient.getCommits 解析列表与 /diff（删除取 old_path）', () async {
    final adapter = _StubAdapter((path, query) {
      if (path.endsWith('/repository/commits')) {
        return <dynamic>[
          <String, dynamic>{'id': 'c2', 'created_at': t2},
          <String, dynamic>{'id': 'c1', 'created_at': t1},
        ];
      }
      if (path.endsWith('/commits/c2/diff')) {
        return <dynamic>[
          <String, dynamic>{'new_path': 'docs/b.md', 'old_path': 'docs/b.md'},
          <String, dynamic>{'new_path': null, 'old_path': 'docs/old.md'},
        ];
      }
      return <dynamic>[];
    });
    final client = GitLabClient(owner: 'u', repo: 'r', token: 'tok', dio: Dio()..httpClientAdapter = adapter);

    final commits = await client.getCommits('c1', 'c2');

    expect(commits.length, 1);
    expect(commits.single.timestamp, ts2);
    expect(commits.single.files, <String>['docs/b.md', 'docs/old.md']);
  });
}
