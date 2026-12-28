import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/sync/remote_client.dart';
import 'package:anchor_mobile/sync/repo_path.dart';
import 'package:anchor_mobile/sync/sync_engine.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class SyncSheet extends ConsumerStatefulWidget {
  const SyncSheet({super.key});

  @override
  ConsumerState<SyncSheet> createState() => _SyncSheetState();
}

class _SyncSheetState extends ConsumerState<SyncSheet> {
  late SyncProvider _provider;
  late TextEditingController _repoCtrl;
  late TextEditingController _branchCtrl;
  late TextEditingController _tokenCtrl;
  late bool _autoPull;
  late bool _autoPush;
  bool _obscureToken = true;
  bool _testing = false;
  String? _testMessage;
  bool _testIsError = false;

  @override
  void initState() {
    super.initState();
    final cfg = ref.read(workbenchProvider).syncConfig;
    _provider = cfg.provider;
    _repoCtrl = TextEditingController(text: cfg.repo);
    _branchCtrl = TextEditingController(text: cfg.branch);
    _tokenCtrl = TextEditingController(text: cfg.token);
    _autoPull = cfg.autoPull;
    _autoPush = cfg.autoPush;
  }

  @override
  void dispose() {
    _repoCtrl.dispose();
    _branchCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  SyncConfig _buildConfig() => SyncConfig(
        provider: _provider,
        repo: _repoCtrl.text.trim(),
        branch: _branchCtrl.text.trim().isEmpty ? 'main' : _branchCtrl.text.trim(),
        token: _tokenCtrl.text.trim(),
        autoPull: _autoPull,
        autoPush: _autoPush,
      );

  Future<void> _persistConfig() async {
    await ref.read(workbenchProvider.notifier).saveSyncConfig(_buildConfig());
  }

  Future<void> _onTest() async {
    final cfg = _buildConfig();
    await _persistConfig();
    setState(() {
      _testing = true;
      _testMessage = null;
      _testIsError = false;
    });
    try {
      final msg = await ref.read(workbenchProvider.notifier).testConnection(cfg);
      if (mounted) {
        setState(() {
          _testing = false;
          _testMessage = msg;
          _testIsError = false;
        });
      }
    } catch (e) {
      final msg = e is SyncError ? e.message : redactTokenInUrl(e.toString());
      if (mounted) {
        setState(() {
          _testing = false;
          _testMessage = msg;
          _testIsError = true;
        });
      }
    }
  }

  Future<void> _onSyncNow() async {
    await _persistConfig();
    await ref.read(workbenchProvider.notifier).syncNow();
  }

  Future<void> _onClearLocal(AnchorStrings s) async {
    final ok = await showAnchorConfirm(
      context: context,
      title: s.syncClearLocal,
      message: s.syncClearConfirm,
      confirmLabel: s.confirm,
      cancelLabel: s.cancel,
      destructive: true,
    );
    if (ok && mounted) {
      await ref.read(workbenchProvider.notifier).clearLocalData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workbenchProvider);
    final s = AnchorStrings(state.uiPrefs.lang);
    final t = context.tokens;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final lastSync = state.syncState.lastSyncAt;
    final lastSyncText = lastSync != null && lastSync > 0
        ? DateTime.fromMillisecondsSinceEpoch(lastSync).toLocal().toString().substring(0, 19)
        : s.syncUnsynced;

    // 全屏页（v1.9.6）：由 AnchorPageScaffold 提供画布底色与安全区。
    // v1.9.7：顶栏改用 AnchorPageHeader 并固定在滚动区外；上次同步时间放到正文首行，
    // 避免右侧长文本把居中标题挤偏、也避免随正文滚走后看不到
    return AnchorPageScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnchorPageHeader(
            leading: AnchorSquareIconButton(
              icon: LucideIcons.x,
              tooltip: s.close,
              onTap: () => Navigator.of(context).pop(),
            ),
            title: s.syncTitle,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${s.t('上次同步', 'Last sync')} · $lastSyncText',
                    style: TextStyle(color: t.text3, fontSize: 12),
                  ),
                  const SizedBox(height: 12),

          // Provider selector
          Text(s.syncProvider, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: SyncProvider.values.map((p) {
              final selected = _provider == p;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      setState(() => _provider = p);
                      _persistConfig();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: selected ? t.accentSoft : t.bgSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: selected ? t.accent : t.hairline),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        syncProviderLabel(p),
                        style: TextStyle(
                          color: selected ? t.accent : t.text2,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // Repo & Branch
          Text(s.syncRepo, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _repoCtrl,
            decoration: InputDecoration(hintText: s.syncRepoHint),
            onChanged: (_) => _persistConfig(),
          ),
          const SizedBox(height: 12),

          Text(s.syncBranch, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _branchCtrl,
            decoration: const InputDecoration(hintText: 'main'),
            onChanged: (_) => _persistConfig(),
          ),
          const SizedBox(height: 12),

          // Token
          Text(s.syncToken, style: TextStyle(color: t.text2, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _tokenCtrl,
            obscureText: _obscureToken,
            decoration: InputDecoration(
              hintText: s.syncTokenHint,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureToken ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 18,
                  color: t.text3,
                ),
                onPressed: () => setState(() => _obscureToken = !_obscureToken),
              ),
            ),
            onChanged: (_) => _persistConfig(),
          ),
          const SizedBox(height: 12),

          // Auto toggles
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(s.syncAutoPull, style: TextStyle(color: t.text1, fontSize: 14)),
            value: _autoPull,
            activeTrackColor: t.accent,
            onChanged: (v) {
              setState(() => _autoPull = v);
              _persistConfig();
            },
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(s.syncAutoPush, style: TextStyle(color: t.text1, fontSize: 14)),
            value: _autoPush,
            activeTrackColor: t.accent,
            onChanged: (v) {
              setState(() => _autoPush = v);
              _persistConfig();
            },
          ),

          if (_testMessage != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _testIsError ? t.statusRedSoft : t.statusGreenSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _testMessage!,
                style: TextStyle(
                  color: _testIsError ? t.statusRed : t.statusGreen,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],

          if (state.lastSyncError != null && state.lastSyncError!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: t.statusRedSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                state.lastSyncError!,
                style: TextStyle(color: t.statusRed, fontSize: 12.5),
              ),
            ),
          ],

          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.text1,
                    side: BorderSide(color: t.hairline),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _testing ? null : _onTest,
                  icon: _testing
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: t.accent),
                        )
                      : const Icon(LucideIcons.plug, size: 16),
                  label: Text(s.syncTestConn),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.accent,
                    foregroundColor: t.accentInk,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: state.syncing ? null : _onSyncNow,
                  icon: state.syncing
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: t.accentInk),
                        )
                      : const Icon(LucideIcons.refreshCw, size: 16),
                  label: Text(s.syncNow),
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),
          Divider(color: t.hairline),
          const SizedBox(height: 8),
          Text(s.syncDangerZone, style: TextStyle(color: t.statusRed, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: t.statusRed,
              side: BorderSide(color: t.statusRed.withValues(alpha: 0.4)),
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => _onClearLocal(s),
            icon: const Icon(LucideIcons.trash2, size: 16),
            label: Text(s.syncClearLocal),
          ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
