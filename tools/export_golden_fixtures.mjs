#!/usr/bin/env node
/**
 * Exports language-agnostic Golden Fixtures from `../anchor-pwa` TypeScript domain/sync modules
 * into `test/fixtures/*.golden.json` so Dart implementations can assert 1:1 behavioral parity.
 */
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FLUTTER_ROOT = path.resolve(__dirname, '..');
const PWA_ROOT = path.resolve(FLUTTER_ROOT, '../anchor-pwa');
const OUT_DIR = path.join(FLUTTER_ROOT, 'test/fixtures');

async function main() {
  const viteEntry = pathToFileURL(path.join(PWA_ROOT, 'node_modules/vite/dist/node/index.js')).href;
  const { createServer } = await import(viteEntry);

  const server = await createServer({
    root: PWA_ROOT,
    logLevel: 'error',
    optimizeDeps: { noDiscovery: true },
    server: { middlewareMode: true, hmr: false },
    appType: 'custom',
  });

  try {
    const mergeMod = await server.ssrLoadModule('/src/domain/merge.ts');
    const repoPathMod = await server.ssrLoadModule('/src/sync/repoPath.ts');
    const lunarMod = await server.ssrLoadModule('/src/domain/lunar.ts');
    const docDragMod = await server.ssrLoadModule('/src/domain/docDrag.ts');
    const docSyncMod = await server.ssrLoadModule('/src/domain/docSync.ts');
    const reviewMod = await server.ssrLoadModule('/src/domain/review.ts');

    fs.mkdirSync(OUT_DIR, { recursive: true });
    const writeFixture = (name, payload) => {
      const target = path.join(OUT_DIR, name);
      fs.writeFileSync(target, JSON.stringify(payload, null, 2) + '\n', 'utf8');
      console.log(`  wrote test/fixtures/${name}`);
    };

    // 1. merge.golden.json
    const nowTs = 1766620800000; // 2025-12-25T00:00:00Z
    const fourDaysMs = 4 * 24 * 60 * 60 * 1000;
    const oneDayMs = 1 * 24 * 60 * 60 * 1000;
    const localWs = {
      meta: {
        schemaVersion: 1,
        lastOpenDate: '2026-12-25',
        hasSample: false,
        lastExportAt: 1000,
        docOrder: { '': ['a.md', 'b.md'] },
        docOrderUpdatedAt: 2000,
      },
      tasks: [
        { id: 't-local-newer', title: 'Local Newer', note: '', prio: 1, status: 'doing', due: '2026-12-25', done: false, doneAt: null, projectId: 'p1', rolls: 0, carriedDate: null, attachments: [], createdAt: 100, updatedAt: 5000 },
        { id: 't-tie', title: 'Local Tie Wins', note: '', prio: 2, status: 'todo', due: '2026-12-25', done: false, doneAt: null, projectId: '', rolls: 0, carriedDate: null, attachments: [], createdAt: 100, updatedAt: 3000 },
        { id: 't-tombstone-fresh', title: 'Deleted 1d ago', note: '', prio: 2, status: 'todo', due: '', done: false, doneAt: null, projectId: '', rolls: 0, carriedDate: null, attachments: [], createdAt: 100, updatedAt: nowTs - oneDayMs, deletedAt: nowTs - oneDayMs },
        { id: 't-tombstone-expired', title: 'Deleted 4d ago', note: '', prio: 2, status: 'todo', due: '', done: false, doneAt: null, projectId: '', rolls: 0, carriedDate: null, attachments: [], createdAt: 100, updatedAt: nowTs - fourDaysMs, deletedAt: nowTs - fourDaysMs },
      ],
      projects: [
        { id: 'p1', name: 'Core', color: 'blue', createdAt: 100, updatedAt: 200 },
      ],
      notes: [
        { id: 'n1', text: 'Note 1', tags: ['a', 'b', 'c', 'd', 'e', 'f', 'g'], attachments: [], createdAt: 100, updatedAt: 200 },
      ],
      stickies: [],
    };
    const remoteWs = {
      meta: {
        schemaVersion: 1,
        lastOpenDate: '2026-12-24',
        hasSample: true,
        lastExportAt: 2000,
        docOrder: { '': ['b.md', 'a.md'], sub: ['x.md'] },
        docOrderUpdatedAt: 1500,
      },
      tasks: [
        { id: 't-local-newer', title: 'Remote Older', note: '', prio: 3, status: 'todo', due: '2026-12-25', done: false, doneAt: null, projectId: 'p1', rolls: 0, carriedDate: null, attachments: [], createdAt: 100, updatedAt: 4000 },
        { id: 't-tie', title: 'Remote Tie Loses', note: '', prio: 2, status: 'todo', due: '2026-12-25', done: false, doneAt: null, projectId: '', rolls: 0, carriedDate: null, attachments: [], createdAt: 100, updatedAt: 3000 },
        { id: 't-remote-newer', title: 'Remote Wins', note: 'from pc', prio: 1, status: 'done', due: '2026-12-24', done: true, doneAt: 6000, projectId: 'p-missing', rolls: 1, carriedDate: null, attachments: [], createdAt: 100, updatedAt: 6000 },
      ],
      projects: [
        { id: 'p1', name: 'Core Updated', color: 'green', createdAt: 100, updatedAt: 300 },
      ],
      notes: [],
      stickies: [],
    };
    const normalizeTaskCases = [
      {
        name: 'swapped_startDate_and_due',
        input: { id: 'nt1', title: 'Swap', note: '', prio: 99, status: 'invalid', due: '2026-12-20', startDate: '2026-12-25', startTime: '09:30', endTime: '08:00', done: true, doneAt: null, projectId: 'missing', rolls: NaN, carriedDate: null, attachments: [], createdAt: 100, updatedAt: 200 },
        activeProjIds: ['p1'],
      },
      {
        name: 'same_startDate_and_due_clears_startDate',
        input: { id: 'nt2', title: 'Same', note: '', prio: 2, status: 'doing', due: '2026-12-25', startDate: '2026-12-25', startTime: '09:00', endTime: '10:30', done: false, doneAt: 999, projectId: 'p1', rolls: 2, carriedDate: '2026-12-24', attachments: [], createdAt: 100, updatedAt: 200 },
        activeProjIds: ['p1'],
      },
    ];
    writeFixture('merge.golden.json', {
      schemaVersion: 1,
      mergeWorkspacesCase: {
        nowTs,
        local: localWs,
        remote: remoteWs,
        expected: mergeMod.mergeWorkspaces(localWs, remoteWs, nowTs),
      },
      normalizeTaskCases: normalizeTaskCases.map((c) => ({
        name: c.name,
        input: c.input,
        activeProjIds: c.activeProjIds,
        expected: mergeMod.normalizeTask(c.input, new Set(c.activeProjIds)),
      })),
    });

    // 2. repo_path.golden.json
    const repoCases = [
      { input: 'owner/repo', provider: 'gitee' },
      { input: 'https://gitee.com/owner/repo.git', provider: 'gitee' },
      { input: 'git@gitee.com:owner/repo.git', provider: 'gitee' },
      { input: 'https://github.com/owner/repo', provider: 'gitee' }, // cross-provider should error
      { input: 'https://github.com/alice/anchor-data/', provider: 'github' },
      { input: 'group/sub/anchor-data', provider: 'gitlab' },
      { input: 'https://gitlab.com/group/sub/sub2/repo.git', provider: 'gitlab' },
      { input: 'invalid-single', provider: 'github' },
      { input: 'a/b/c', provider: 'github' },
    ];
    writeFixture('repo_path.golden.json', {
      cases: repoCases.map((c) => {
        const normalized = repoPathMod.normalizeRepoPath(c.input, c.provider);
        try {
          const parsed = repoPathMod.parseRepoPath(c.input, c.provider);
          return { ...c, normalized, ok: true, parsed };
        } catch (err) {
          return { ...c, normalized, ok: false, errorCode: err?.code ?? 'error' };
        }
      }),
    });

    // 3. lunar.golden.json
    const lunarDates = [
      '2026-01-01',
      '2026-02-17', // 春节
      '2026-05-01',
      '2026-06-19',
      '2026-10-01',
      '2026-12-25',
      '2025-07-25', // 闰六月初一
      'invalid',
    ];
    writeFixture('lunar.golden.json', {
      cases: lunarDates.map((ymd) => ({
        ymd,
        expected: lunarMod.getLunarDate(ymd),
      })),
    });

    // 4. doc_drag.golden.json
    const dragCases = [
      { srcRelPath: 'a.md', srcIsDir: false, targetRelPath: 'dir', targetIsDir: true, ratio: 0.1 },
      { srcRelPath: 'a.md', srcIsDir: false, targetRelPath: 'dir', targetIsDir: true, ratio: 0.5 },
      { srcRelPath: 'a.md', srcIsDir: false, targetRelPath: 'dir', targetIsDir: true, ratio: 0.9 },
      { srcRelPath: 'a.md', srcIsDir: false, targetRelPath: 'b.md', targetIsDir: false, ratio: 0.3 },
      { srcRelPath: 'a.md', srcIsDir: false, targetRelPath: 'b.md', targetIsDir: false, ratio: 0.7 },
      { srcRelPath: 'dir', srcIsDir: true, targetRelPath: 'dir/sub', targetIsDir: true, ratio: 0.5 },
      { srcRelPath: 'a.md', srcIsDir: false, targetRelPath: 'a.md', targetIsDir: false, ratio: 0.5 },
    ];
    writeFixture('doc_drag.golden.json', {
      cases: dragCases.map((params) => {
        const zone = docDragMod.resolveDropZone(params);
        return { params, expected: zone, key: docDragMod.dropZoneKey(zone) };
      }),
    });

    // 5. doc_sync.golden.json
    const conflictStampDate = new Date(2026, 11, 25, 9, 30, 5); // local 2026-12-25 09:30:05
    writeFixture('doc_sync.golden.json', {
      manageablePaths: ['a.md', 'dir/b.MARKDOWN', 'c.pdf', 'd.html', 'e.htm', 'meta.json', 'dir/.keep', 'img.png'].map(
        (p) => ({ relPath: p, manageable: docSyncMod.isManageableDocPath(p) }),
      ),
      conflictCopies: [
        {
          docRelPath: '方案/离线同步.md',
          stamp: docSyncMod.formatConflictStamp(conflictStampDate),
          existing: [],
          expected: docSyncMod.buildConflictCopyRelPath('方案/离线同步.md', conflictStampDate, []),
        },
        {
          docRelPath: '方案/离线同步.md',
          stamp: docSyncMod.formatConflictStamp(conflictStampDate),
          existing: ['方案/离线同步.conflict-20261225-093005.md'],
          expected: docSyncMod.buildConflictCopyRelPath('方案/离线同步.md', conflictStampDate, [
            '方案/离线同步.conflict-20261225-093005.md',
          ]),
        },
      ],
      attachmentLinks: [
        { docRelPath: 'note.md', attachmentRelPath: 'attachments/a.png', expected: docSyncMod.buildAttachmentLinkFromDoc('note.md', 'attachments/a.png') },
        { docRelPath: 'a/b/note.md', attachmentRelPath: 'attachments/a.png', expected: docSyncMod.buildAttachmentLinkFromDoc('a/b/note.md', 'attachments/a.png') },
      ],
      resolveAssetPaths: [
        { docRelPath: 'a/b/note.md', rawSrc: '../../../attachments/x.png', expected: docSyncMod.resolveDocAssetRelPath('a/b/note.md', '../../../attachments/x.png') },
        { docRelPath: 'a/note.md', rawSrc: './pic.png', expected: docSyncMod.resolveDocAssetRelPath('a/note.md', './pic.png') },
        { docRelPath: 'a/note.md', rawSrc: 'https://example.com/a.png', expected: docSyncMod.resolveDocAssetRelPath('a/note.md', 'https://example.com/a.png') },
      ],
    });

    // 6. review.golden.json
    const today = '2026-12-25';
    const periods = [
      { granularity: 'day', today, offset: 0 },
      { granularity: 'week', today, offset: 0 },
      { granularity: 'month', today, offset: 0 },
      { granularity: 'year', today, offset: 0 },
      { granularity: 'custom', today, customStart: '2026-12-20', customEnd: '2026-12-25' },
    ];
    const resolvedPeriods = periods.map((p) => ({
      input: p,
      expected: reviewMod.resolveReviewPeriod(p),
    }));
    const weekPeriod = resolvedPeriods[1].expected;
    const reviewWs = mergeMod.normalizeWorkspace({
      meta: { schemaVersion: 1, lastOpenDate: today, hasSample: false, lastExportAt: null },
      tasks: [
        { id: 'rt1', title: 'Done in week', note: '', prio: 1, status: 'done', due: '2026-12-23', done: true, doneAt: new Date(2026, 11, 23, 15, 0, 0).getTime(), projectId: 'rp1', rolls: 0, carriedDate: null, attachments: [], createdAt: new Date(2026, 11, 22, 10, 0, 0).getTime(), updatedAt: new Date(2026, 11, 23, 15, 0, 0).getTime() },
        { id: 'rt2', title: 'Confirm blocker', note: '', prio: 2, status: 'confirm', due: '2026-12-24', done: false, doneAt: null, projectId: 'rp1', rolls: 0, carriedDate: null, attachments: [], createdAt: new Date(2026, 11, 21, 10, 0, 0).getTime(), updatedAt: new Date(2026, 11, 24, 10, 0, 0).getTime() },
      ],
      projects: [{ id: 'rp1', name: 'Anchor', color: 'green', createdAt: 100, updatedAt: 100 }],
      notes: [{ id: 'rn1', text: 'Weekly note', tags: ['sync'], attachments: [], createdAt: new Date(2026, 11, 24, 12, 0, 0).getTime(), updatedAt: new Date(2026, 11, 24, 12, 0, 0).getTime() }],
      stickies: [],
    });
    const reviewSnapshot = reviewMod.computeReview(reviewWs, weekPeriod, today, []);
    writeFixture('review.golden.json', {
      today,
      periods: resolvedPeriods,
      computeReviewCase: {
        workspace: reviewWs,
        period: weekPeriod,
        expectedPersonal: reviewSnapshot.personal,
        expectedDocTargetZh: reviewMod.resolveReviewDocTarget(weekPeriod, 'zh'),
        expectedDocTargetEn: reviewMod.resolveReviewDocTarget(weekPeriod, 'en'),
      },
    });

    console.log('All 6 golden fixtures exported successfully.');
  } finally {
    await server.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
