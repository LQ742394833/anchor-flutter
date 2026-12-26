import 'dart:io';

import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/services/app_updater.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 更新进度阶段（决定弹框按钮区与进度条形态）
enum _UpdatePhase { idle, downloading, done, error }

/// 启动检测到新版本时的居中升级弹框（v1.9.3 替代 v1.9.2 的「直接跳转关于页」）。
///
/// 职责：
/// - 展示新版本号 / 当前版本 / 更新说明；
/// - 用户点「立即更新」后原地切换为下载进度条（百分比）；
/// - 下载完成提示已调起系统安装器，失败给出错误与重试；
/// - 「稍后」仅关闭弹框，不写 ignoredUpdateVersion，下次启动仍会提示。
///
/// 协作对象：`anchor_app.dart` 的 `_scheduleSilentUpdateCheck`（showDialog 弹出本框）、
/// `services/app_updater.dart`（checkForUpdate / downloadAndInstallApk）。
class UpdateProgressDialog extends ConsumerStatefulWidget {
  const UpdateProgressDialog({super.key, required this.update});

  /// 已检查到的新版本结果（由调用方传入，避免弹框内重复请求）
  final UpdateCheckResult update;

  @override
  ConsumerState<UpdateProgressDialog> createState() => _UpdateProgressDialogState();
}

class _UpdateProgressDialogState extends ConsumerState<UpdateProgressDialog> {
  _UpdatePhase _phase = _UpdatePhase.idle;
  double _progress = 0;
  String? _error;

  /// 开始下载 APK 并调起系统安装器；进度通过 onProgress 驱动进度条
  Future<void> _startDownload() async {
    if (_phase == _UpdatePhase.downloading) return;
    setState(() {
      _phase = _UpdatePhase.downloading;
      _progress = 0;
      _error = null;
    });
    try {
      await AppUpdater().downloadAndInstallApk(
        widget.update.downloadUrl,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() => _phase = _UpdatePhase.done);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lang = ref.watch(workbenchProvider.select((s) => s.uiPrefs.lang));
    final s = AnchorStrings(lang);
    final upd = widget.update;
    final notes = upd.releaseNotes.trim();

    return AlertDialog(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: t.hairline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: t.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(LucideIcons.download, size: 17, color: t.accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  s.t('发现新版本 v${upd.latestVersion}', 'New version v${upd.latestVersion}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.text1, fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  s.t('当前版本 v$kAppVersion', 'Current version v$kAppVersion'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.text3, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (notes.isNotEmpty && _phase == _UpdatePhase.idle) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: t.bgSubtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      notes.length > 500 ? '${notes.substring(0, 500)}…' : notes,
                      style: TextStyle(color: t.text2, fontSize: 12.5, height: 1.6),
                    ),
                  ),
                ),
              ),
            ],
            if (_phase == _UpdatePhase.downloading) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 8,
                  backgroundColor: t.bgSubtle,
                  valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    s.t('正在下载更新…', 'Downloading update…'),
                    style: TextStyle(color: t.text3, fontSize: 12),
                  ),
                  const Spacer(),
                  Text(
                    '${(_progress * 100).toStringAsFixed(0)}%',
                    style: TextStyle(color: t.text2, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ],
            if (_phase == _UpdatePhase.done) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(LucideIcons.circleCheck, size: 16, color: t.statusGreen),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.t('下载完成，已调起系统安装器', 'Downloaded, installer launched'),
                      style: TextStyle(color: t.text2, fontSize: 13, height: 1.5),
                    ),
                  ),
                ],
              ),
            ],
            if (_phase == _UpdatePhase.error) ...[
              const SizedBox(height: 6),
              Text(
                s.t('下载或安装失败：$_error', 'Download/install failed: $_error'),
                style: TextStyle(color: t.statusRed, fontSize: 12.5, height: 1.5),
              ),
            ],
          ],
        ),
      ),
      actions: switch (_phase) {
        _UpdatePhase.idle => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.t('稍后', 'Later'), style: TextStyle(color: t.text3)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: t.accent,
                foregroundColor: t.accentInk,
              ),
              onPressed: Platform.isAndroid && upd.downloadUrl.isNotEmpty ? _startDownload : null,
              child: Text(s.t('立即更新', 'Update Now')),
            ),
          ],
        _UpdatePhase.downloading => [
            TextButton(
              onPressed: null,
              child: Text(s.t('下载中', 'Downloading'), style: TextStyle(color: t.text4)),
            ),
          ],
        _UpdatePhase.done => [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: t.accent,
                foregroundColor: t.accentInk,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.t('完成', 'Done')),
            ),
          ],
        _UpdatePhase.error => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.t('稍后', 'Later'), style: TextStyle(color: t.text3)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: t.accent,
                foregroundColor: t.accentInk,
              ),
              onPressed: _startDownload,
              child: Text(s.t('重试', 'Retry')),
            ),
          ],
      },
    );
  }
}
