import 'dart:math' as math;

import 'package:anchor_mobile/domain/knowledge_graph.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractMarkdownDocTargets', () {
    test('extracts relative markdown, pdf, and html targets and skips images', () {
      const md = '''
# Overview

See [Sibling](./sibling.md), [Parent](../root.md#section-1), [Spec](<sub/my spec.md> "Spec Title"),
[Manual](./guide.pdf), and [Encoded](sub/hello%20world.md?v=1).

Skip image embeds: ![diagram](./diagram.png) and ![[nested]](ignored.md).
Skip external links: [Web](https://example.com/a.md), [Mail](mailto:a@b.com), [Anchor](#top), [Abs](/abs.md).
''';
      final targets = extractMarkdownDocTargets(md, 'work/index.md');
      expect(
        targets,
        equals(<String>[
          'work/sibling.md',
          'root.md',
          'work/sub/my spec.md',
          'work/guide.pdf',
          'work/sub/hello world.md',
        ]),
      );
    });

    test('ignores links inside fenced code blocks and inline code spans', () {
      const md = '''
Inline code `[Fake](./fake.md)` and ``[AlsoFake](./fake2.md)`` must be ignored.

```markdown
[CodeBlockLink](./inside-fence.md)
```

~~~
[TildeFenceLink](./inside-tilde.md)
~~~

Real link: [Real](./real.md).
''';
      final targets = extractMarkdownDocTargets(md, 'notes/a.md');
      expect(targets, equals(<String>['notes/real.md']));
    });

    test('rejects relative paths escaping above docs root', () {
      const md = '[Escape](../../outside.md) and [Valid](../ok.md)';
      final targets = extractMarkdownDocTargets(md, 'dir/doc.md');
      expect(targets, equals(<String>['ok.md']));
    });
  });

  group('classifyPlanetArchetype', () {
    test('classifies PDF as crystal regardless of degree', () {
      final spec = classifyPlanetArchetype(isPdf: true, inDegree: 10, outDegree: 4);
      expect(spec.archetype, PlanetArchetype.crystal);
      expect(spec.hasRing, isFalse);
      expect(spec.hasMoon, isFalse);
    });

    test('classifies high in-degree hubs as gasGiant with ring', () {
      final hub = classifyPlanetArchetype(isPdf: false, inDegree: 4, outDegree: 1);
      expect(hub.archetype, PlanetArchetype.gasGiant);
      expect(hub.hasRing, isTrue);
      expect(hub.hasMoon, isFalse);

      final superHub = classifyPlanetArchetype(isPdf: false, inDegree: 6, outDegree: 2);
      expect(superHub.archetype, PlanetArchetype.gasGiant);
      expect(superHub.hasRing, isTrue);
      expect(superHub.hasMoon, isTrue);
    });

    test('classifies connected non-hubs as terrestrial with moon', () {
      final spec = classifyPlanetArchetype(isPdf: false, inDegree: 1, outDegree: 1);
      expect(spec.archetype, PlanetArchetype.terrestrial);
      expect(spec.hasRing, isFalse);
      expect(spec.hasMoon, isTrue);
    });

    test('classifies isolated/leaf docs as rocky', () {
      final orphan = classifyPlanetArchetype(isPdf: false, inDegree: 0, outDegree: 0);
      expect(orphan.archetype, PlanetArchetype.rocky);
      expect(orphan.hasRing, isFalse);
      expect(orphan.hasMoon, isFalse);
      expect(orphan.radius, closeTo(6.8, 0.01));
    });
  });

  group('buildKnowledgeGraph', () {
    test('builds nodes, directed edges, degrees, and falls back to linkIndex', () {
      const tree = <DocEntry>[
        DocEntry(relPath: 'work', name: 'work', isDir: true),
        DocEntry(relPath: 'work/hub.md', name: 'hub.md', isDir: false),
        DocEntry(relPath: 'work/a.md', name: 'a.md', isDir: false),
        DocEntry(relPath: 'work/b.md', name: 'b.md', isDir: false),
        DocEntry(relPath: 'ref.pdf', name: 'ref.pdf', isDir: false),
      ];

      final graph = buildKnowledgeGraph(
        docsTree: tree,
        docContentsByPath: const <String, String>{
          'work/a.md': '[Hub](./hub.md) [Self](./a.md) [Missing](./missing.md) [Ref](../ref.pdf)',
          'work/hub.md': '[A](./a.md)',
        },
        linkIndex: const <String, List<String>>{
          'work/b.md': <String>['work/hub.md'],
        },
      );

      expect(graph.nodes.length, 4);
      expect(graph.edges.length, 4);

      final byPath = <String, KnowledgeGraphNode>{
        for (final n in graph.nodes) n.path: n,
      };
      expect(byPath['work/hub.md']!.inDegree, 2);
      expect(byPath['work/hub.md']!.outDegree, 1);
      expect(byPath['work/a.md']!.outDegree, 2);
      expect(byPath['work/a.md']!.inDegree, 1);
      expect(byPath['work/b.md']!.outDegree, 1);
      expect(byPath['ref.pdf']!.isPdf, isTrue);
      expect(byPath['ref.pdf']!.inDegree, 1);
    });
  });

  group('hashPathToSeed & layoutKnowledgePlanets', () {
    test('produces deterministic seeds and identical layout across runs', () {
      expect(hashPathToSeed('work/hub.md'), equals(hashPathToSeed('work/hub.md')));
      expect(hashPathToSeed('work/hub.md'), inInclusiveRange(1, 100000));

      final nodes = <KnowledgeGraphNode>[
        const KnowledgeGraphNode(path: 'a.md', folder: '', title: 'a', isPdf: false, inDegree: 2, outDegree: 1),
        const KnowledgeGraphNode(path: 'b.md', folder: '', title: 'b', isPdf: false, inDegree: 1, outDegree: 1),
        const KnowledgeGraphNode(path: 'c.pdf', folder: 'refs', title: 'c', isPdf: true, inDegree: 0, outDegree: 1),
      ];
      final edges = <KnowledgeGraphEdge>[
        const KnowledgeGraphEdge(source: 'a.md', target: 'b.md'),
        const KnowledgeGraphEdge(source: 'b.md', target: 'a.md'),
        const KnowledgeGraphEdge(source: 'c.pdf', target: 'a.md'),
      ];

      final run1 = layoutKnowledgePlanets(nodes, edges);
      final run2 = layoutKnowledgePlanets(nodes, edges);

      expect(run1.length, 3);
      for (var i = 0; i < run1.length; i++) {
        expect(run1[i].path, run2[i].path);
        expect(run1[i].x, closeTo(run2[i].x, 1e-9));
        expect(run1[i].y, closeTo(run2[i].y, 1e-9));
        expect(run1[i].seed, run2[i].seed);
      }
    });

    test('converges cleanly and spreads 320 planets without NaN or collapse', () {
      const count = 320;
      final nodes = List<KnowledgeGraphNode>.generate(
        count,
        (i) => KnowledgeGraphNode(
          path: 'dir${i % 8}/doc_$i.md',
          folder: 'dir${i % 8}',
          title: 'doc_$i',
          isPdf: i % 25 == 0,
          inDegree: i < 10 ? 5 : (i % 4 == 0 ? 2 : 0),
          outDegree: i % 3 == 0 ? 2 : 0,
        ),
      );
      final edges = <KnowledgeGraphEdge>[
        for (var i = 1; i < count; i++)
          if (i % 2 == 0)
            KnowledgeGraphEdge(
              source: nodes[i].path,
              target: nodes[i % 10].path,
            ),
      ];

      final layout = layoutKnowledgePlanets(nodes, edges, steps: 120);
      expect(layout.length, count);

      var minX = double.infinity;
      var maxX = double.negativeInfinity;
      var minY = double.infinity;
      var maxY = double.negativeInfinity;

      for (final n in layout) {
        expect(n.x.isFinite, isTrue);
        expect(n.y.isFinite, isTrue);
        if (n.x < minX) minX = n.x;
        if (n.x > maxX) maxX = n.x;
        if (n.y < minY) minY = n.y;
        if (n.y > maxY) maxY = n.y;
      }

      // 320 planets should spread out comfortably across a wide canvas
      expect(maxX - minX, greaterThan(1000));
      expect(maxY - minY, greaterThan(800));

      // Verify fit-all camera stays within mobile zoom bounds
      final cam = computeFitAllCamera(layout, 390, 844);
      expect(cam.scale, inInclusiveRange(kMinPlanetZoom, kMaxPlanetZoom));
      expect(cam.x.isFinite && cam.y.isFinite, isTrue);

      // 传入顶栏/底部控件遮挡后：包围盒中心应落在扣除遮挡后的可见区域中心
      // 与 computeFitAllCamera 同口径取带 radius + 环/外包留白的包围盒
      var bboxMinY = double.infinity;
      var bboxMaxY = double.negativeInfinity;
      for (final n in layout) {
        final pad = n.radius + (n.hasRing ? 28.0 : 16.0);
        if (n.baseY - pad < bboxMinY) bboxMinY = n.baseY - pad;
        if (n.baseY + pad > bboxMaxY) bboxMaxY = n.baseY + pad;
      }
      final bboxCenterY = (bboxMinY + bboxMaxY) / 2;
      final insetCam = computeFitAllCamera(
        layout,
        390,
        844,
        insetTop: 120,
        insetBottom: 60,
      );
      expect(insetCam.scale, inInclusiveRange(kMinPlanetZoom, kMaxPlanetZoom));
      // 可见纵向范围 [120, 784]，中心 = 452（画布中心 422 下移 30）
      final insetScreenY = (bboxCenterY - insetCam.y) * insetCam.scale + 844 / 2;
      expect(insetScreenY, closeTo(452, 0.01));
      final plainScreenY = (bboxCenterY - cam.y) * cam.scale + 844 / 2;
      expect(plainScreenY, closeTo(422, 0.01));

      // Verify minimum neighbor spacing is non-degenerate
      var collapsedPairs = 0;
      for (var i = 0; i < 60; i++) {
        for (var j = i + 1; j < 60; j++) {
          final dx = layout[i].x - layout[j].x;
          final dy = layout[i].y - layout[j].y;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist < 10.0) collapsedPairs++;
        }
      }
      expect(collapsedPairs, 0);
    });
  });
}
