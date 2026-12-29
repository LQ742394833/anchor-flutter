import 'package:anchor_mobile/domain/review.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:flutter_test/flutter_test.dart';

/// v1.9.9 回归：复盘「文档」统计与「知识库文档记录」明细必须排除复盘归档自动生成的文档
/// （`复盘/` 或 `Reviews/` 前缀），口径对齐 PWA `isGeneratedReviewDoc`。
void main() {
  const today = '2026-12-29';
  // 2026-W53：2026-12-28 ~ 2027-01-03，用 12-28 15:00 作为周期内时间戳
  final inRangeTs = DateTime(2026, 12, 28, 15).millisecondsSinceEpoch;
  final outRangeTs = DateTime(2026, 12, 1, 10).millisecondsSinceEpoch;

  WorkspaceData emptyWorkspace() => const WorkspaceData(
        meta: Meta(lastOpenDate: today),
        tasks: <Task>[],
        projects: <Project>[],
        notes: <Note>[],
      );

  DocEntry doc(String relPath, {required int updatedAt}) => DocEntry(
        relPath: relPath,
        name: relPath.split('/').last,
        isDir: false,
        updatedAt: updatedAt,
      );

  group('复盘文档统计排除归档生成文档（v1.9.9）', () {
    test('周复盘周期内：归档生成的 复盘/ 与 Reviews/ 文档不计入 docsCount 与明细', () {
      final period = resolveReviewPeriod(granularity: 'week', today: today);
      expect(period.startDate, '2026-12-28');
      expect(period.endDate, '2027-01-03');

      final entries = <DocEntry>[
        doc('工作/多维度复盘设计.md', updatedAt: inRangeTs),
        doc('工作/旧方案.md', updatedAt: outRangeTs),
        doc('复盘/周复盘/2026-W53.md', updatedAt: inRangeTs),
        doc('复盘/日复盘/2026-12-28.md', updatedAt: inRangeTs),
        doc('Reviews/Weekly/2026-W53.md', updatedAt: inRangeTs),
      ];

      final snap = computeReview(emptyWorkspace(), period, today, docEntries: entries);

      // 只有 1 篇普通知识库文档计入；3 篇归档生成文档全部排除
      expect(snap.personal.docsCount, 1);
      expect(snap.personal.docs.map((d) => d.relPath).toList(), <String>['工作/多维度复盘设计.md']);
    });

    test('过滤同时作用于明细卡数据源（p.docs 即「知识库文档记录」渲染源）', () {
      final period = resolveReviewPeriod(granularity: 'day', today: '2026-12-28');
      final entries = <DocEntry>[
        doc('工作/设计稿.md', updatedAt: inRangeTs),
        doc('复盘/日复盘/2026-12-28.md', updatedAt: inRangeTs),
        doc('Reviews/Daily/2026-12-28.md', updatedAt: inRangeTs),
      ];

      final snap = computeReview(emptyWorkspace(), period, '2026-12-28', docEntries: entries);

      expect(snap.personal.docsCount, snap.personal.docs.length);
      expect(snap.personal.docsCount, 1);
      expect(snap.personal.docs.single.relPath, '工作/设计稿.md');
    });

    test('非复盘前缀的相似路径不被误杀（复盘笔记/、ReviewsBackup/）', () {
      final period = resolveReviewPeriod(granularity: 'week', today: today);
      final entries = <DocEntry>[
        doc('工作/周度复盘模板.md', updatedAt: inRangeTs),
        doc('复盘笔记/2026-12-28.md', updatedAt: inRangeTs),
        doc('ReviewsBackup/2026-W53.md', updatedAt: inRangeTs),
      ];

      final snap = computeReview(emptyWorkspace(), period, today, docEntries: entries);

      expect(snap.personal.docsCount, 3);
    });
  });

  group('复盘三卡明细排序对齐 PC', () {
    test('文档按 updatedAt 降序，同时间戳按 relPath 升序', () {
      final period = resolveReviewPeriod(granularity: 'week', today: today);
      final entries = <DocEntry>[
        doc('工作/a.md', updatedAt: inRangeTs),
        doc('工作/c.md', updatedAt: inRangeTs + 3600000),
        doc('工作/b.md', updatedAt: inRangeTs),
      ];

      final snap = computeReview(emptyWorkspace(), period, today, docEntries: entries);

      expect(
        snap.personal.docs.map((d) => d.relPath).toList(),
        <String>['工作/c.md', '工作/a.md', '工作/b.md'],
      );
    });

    test('已完成待办按 doneAt 降序，新建待办按 createdAt 降序', () {
      final period = resolveReviewPeriod(granularity: 'week', today: today);
      final ws = WorkspaceData(
        meta: const Meta(lastOpenDate: today),
        tasks: <Task>[
          Task(
            id: 'done-old',
            title: '早完成',
            createdAt: inRangeTs - 10800000,
            updatedAt: inRangeTs,
            done: true,
            doneAt: inRangeTs - 3600000,
          ),
          Task(
            id: 'done-new',
            title: '晚完成',
            createdAt: inRangeTs - 7200000,
            updatedAt: inRangeTs,
            done: true,
            doneAt: inRangeTs,
          ),
          Task(id: 'created-old', title: '早创建', createdAt: inRangeTs - 3600000, updatedAt: inRangeTs),
          Task(id: 'created-new', title: '晚创建', createdAt: inRangeTs, updatedAt: inRangeTs),
        ],
        projects: const <Project>[],
        notes: const <Note>[],
      );

      final snap = computeReview(ws, period, today);

      expect(snap.personal.doneTasks.map((t) => t.id).toList(), <String>['done-new', 'done-old']);
      expect(
        snap.personal.createdTasks.map((t) => t.id).toList(),
        <String>['created-new', 'created-old', 'done-new', 'done-old'],
      );
    });
  });
}
