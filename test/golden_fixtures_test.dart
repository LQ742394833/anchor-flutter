import 'dart:convert';
import 'dart:io';

import 'package:anchor_mobile/domain/doc_drag.dart';
import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/lunar.dart';
import 'package:anchor_mobile/domain/merge.dart';
import 'package:anchor_mobile/domain/review.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _readFixture(String name) {
  return jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  group('Golden Fixture 1: merge.golden.json', () {
    final fx = _readFixture('merge.golden.json');

    test('mergeWorkspaces matches TS output semantically and preserves key omission contract', () {
      final mc = fx['mergeWorkspacesCase'] as Map<String, dynamic>;
      final local = WorkspaceData.fromJson(mc['local'] as Map<String, dynamic>);
      final remote = WorkspaceData.fromJson(mc['remote'] as Map<String, dynamic>);
      final merged = mergeWorkspaces(local, remote, nowTs: (mc['nowTs'] as num).toInt());

      expect(
        stableStringify(merged.toJson()),
        stableStringify(mc['expected']),
      );

      // Verify optional null keys are omitted (not emitted as `null`)
      final taskJson = merged.tasks.first.toJson();
      expect(taskJson.containsKey('startDate'), isFalse);
      expect(taskJson.containsKey('deletedAt'), isFalse);
      expect(taskJson.containsKey('doneAt'), isTrue);
      expect(taskJson.containsKey('carriedDate'), isTrue);
    });

    test('normalizeTask matches all TS fixture cases', () {
      for (final rawCase in (fx['normalizeTaskCases'] as List).cast<Map<String, dynamic>>()) {
        final input = Task.fromJson(rawCase['input'] as Map<String, dynamic>);
        final activeProjIds = (rawCase['activeProjIds'] as List).cast<String>().toSet();
        final actual = normalizeTask(input, activeProjIds: activeProjIds);
        expect(
          stableStringify(actual.toJson()),
          stableStringify(rawCase['expected']),
          reason: 'Case: ${rawCase['name']}',
        );
      }
    });
  });

  group('Golden Fixture 2: repo_path.golden.json', () {
    final fx = _readFixture('repo_path.golden.json');

    test('normalizeRepoPath & parseRepoPath match all TS fixture cases', () {
      for (final c in (fx['cases'] as List).cast<Map<String, dynamic>>()) {
        final provider = normalizeProvider(c['provider'] as String);
        final input = c['input'] as String;
        expect(normalizeRepoPath(input, provider: provider), c['normalized']);

        if (c['ok'] == true) {
          final parsed = parseRepoPath(input, provider: provider);
          final exp = c['parsed'] as Map<String, dynamic>;
          expect(parsed.owner, exp['owner']);
          expect(parsed.repo, exp['repo']);
        } else {
          expect(
            () => parseRepoPath(input, provider: provider),
            throwsA(isA<SyncError>().having((e) => e.code, 'code', c['errorCode'])),
          );
        }
      }
    });
  });

  group('Golden Fixture 3: lunar.golden.json', () {
    final fx = _readFixture('lunar.golden.json');

    test('getLunarDate matches all TS fixture dates (incl. leap month)', () {
      for (final c in (fx['cases'] as List).cast<Map<String, dynamic>>()) {
        final actual = getLunarDate(c['ymd'] as String);
        expect(actual?.toJson(), c['expected'], reason: 'Date: ${c['ymd']}');
      }
    });
  });

  group('Golden Fixture 4: doc_drag.golden.json', () {
    final fx = _readFixture('doc_drag.golden.json');

    test('resolveDropZone & dropZoneKey match all TS fixture cases', () {
      for (final c in (fx['cases'] as List).cast<Map<String, dynamic>>()) {
        final p = c['params'] as Map<String, dynamic>;
        final zone = resolveDropZone(
          srcRelPath: p['srcRelPath'] as String,
          srcIsDir: p['srcIsDir'] as bool,
          targetRelPath: p['targetRelPath'] as String,
          targetIsDir: p['targetIsDir'] as bool,
          ratio: (p['ratio'] as num).toDouble(),
        );
        expect(zone?.toJson(), c['expected']);
        expect(dropZoneKey(zone), c['key']);
      }
    });
  });

  group('Golden Fixture 5: doc_sync.golden.json', () {
    final fx = _readFixture('doc_sync.golden.json');

    test('manageable paths, conflict copies, and asset path resolution match TS', () {
      for (final c in (fx['manageablePaths'] as List).cast<Map<String, dynamic>>()) {
        expect(isManageableDocPath(c['relPath'] as String), c['manageable']);
      }

      final stampDate = DateTime(2026, 12, 25, 9, 30, 5);
      for (final c in (fx['conflictCopies'] as List).cast<Map<String, dynamic>>()) {
        expect(formatConflictStamp(stampDate), c['stamp']);
        final actual = buildConflictCopyRelPath(
          c['docRelPath'] as String,
          now: stampDate,
          existingRelPaths: (c['existing'] as List).cast<String>(),
        );
        expect(actual, c['expected']);
      }

      for (final c in (fx['attachmentLinks'] as List).cast<Map<String, dynamic>>()) {
        expect(
          buildAttachmentLinkFromDoc(c['docRelPath'] as String, c['attachmentRelPath'] as String),
          c['expected'],
        );
      }

      for (final c in (fx['resolveAssetPaths'] as List).cast<Map<String, dynamic>>()) {
        expect(
          resolveDocAssetRelPath(c['docRelPath'] as String, c['rawSrc'] as String),
          c['expected'],
        );
      }
    });
  });

  group('Golden Fixture 6: review.golden.json', () {
    final fx = _readFixture('review.golden.json');

    test('resolveReviewPeriod matches all 5 granularities', () {
      for (final c in (fx['periods'] as List).cast<Map<String, dynamic>>()) {
        final inp = c['input'] as Map<String, dynamic>;
        final actual = resolveReviewPeriod(
          granularity: inp['granularity'] as String,
          today: inp['today'] as String,
          offset: (inp['offset'] as num?)?.toInt() ?? 0,
          customStart: inp['customStart'] as String?,
          customEnd: inp['customEnd'] as String?,
        );
        expect(actual.toJson(), c['expected']);
      }
    });

    test('computeReview personal KPIs and doc targets match TS', () {
      final rc = fx['computeReviewCase'] as Map<String, dynamic>;
      final ws = WorkspaceData.fromJson(rc['workspace'] as Map<String, dynamic>);
      final pMap = rc['period'] as Map<String, dynamic>;
      final period = ReviewPeriod(
        granularity: pMap['granularity'] as String,
        startDate: pMap['startDate'] as String,
        endDate: pMap['endDate'] as String,
        periodKey: pMap['periodKey'] as String,
        label: pMap['label'] as String,
        daySpan: (pMap['daySpan'] as num).toInt(),
      );
      final snap = computeReview(ws, period, fx['today'] as String);
      final exp = rc['expectedPersonal'] as Map<String, dynamic>;

      expect(snap.personal.doneCount, exp['doneCount']);
      expect(snap.personal.createdCount, exp['createdCount']);
      expect(snap.personal.completionRate, exp['completionRate']);
      expect(snap.personal.notesCount, exp['notesCount']);
      expect(snap.personal.docsCount, exp['docsCount']);
      expect(snap.personal.p1Share, exp['p1Share']);
      expect(snap.personal.bestDay?.date, (exp['bestDay'] as Map)['date']);
      expect(snap.personal.bestDay?.count, (exp['bestDay'] as Map)['count']);
      expect(snap.personal.flowCounts, exp['flowCounts']);

      final zhTarget = resolveReviewDocTarget(period, lang: 'zh');
      final expZh = rc['expectedDocTargetZh'] as Map<String, dynamic>;
      expect(zhTarget.folderRelPath, expZh['folderRelPath']);
      expect(zhTarget.baseTitle, expZh['baseTitle']);

      final enTarget = resolveReviewDocTarget(period, lang: 'en');
      final expEn = rc['expectedDocTargetEn'] as Map<String, dynamic>;
      expect(enTarget.folderRelPath, expEn['folderRelPath']);
      expect(enTarget.baseTitle, expEn['baseTitle']);
    });
  });
}
