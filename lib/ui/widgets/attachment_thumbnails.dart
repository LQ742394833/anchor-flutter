import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/store/workbench_notifier.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 图片附件只读缩略图组（待办 / 随手记预览态共用）。
///
/// 职责：
/// - 只渲染 `kind == 'image'` 的附件缩略图，不提供添加 / 移除入口；
/// - 字节走 [WorkbenchNotifier.loadAttachmentBytes]（`attachments/` blob 缓存优先，缺失时按同步配置拉取）；
/// - 加载中显示占位图标，失败或路径缺失时降级为文件名卡片，不抛异常也不留空白。
///
/// 协作对象：`ui/sheets/task_editor_sheet.dart`、`ui/sheets/note_editor_sheet.dart`。
class AttachmentThumbnails extends ConsumerWidget {
  const AttachmentThumbnails({super.key, required this.attachments, this.size = 96});

  final List<Attachment> attachments;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(workbenchProvider.notifier);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: attachments.map((att) {
        final rel = (att.relPath ?? '').trim();
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: size,
            height: size,
            color: context.tokens.bgSubtle,
            child: rel.isEmpty
                ? _Fallback(name: att.name)
                : FutureBuilder<Uint8List?>(
                    future: notifier.loadAttachmentBytes(rel),
                    builder: (_, snap) {
                      final t = context.tokens;
                      if (snap.connectionState == ConnectionState.waiting) {
                        return Center(child: Icon(LucideIcons.image, size: 20, color: t.text4));
                      }
                      final bytes = snap.data;
                      if (snap.hasError || bytes == null || bytes.isEmpty) {
                        return _Fallback(name: att.name);
                      }
                      return Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _Fallback(name: att.name),
                      );
                    },
                  ),
          ),
        );
      }).toList(),
    );
  }
}

/// 缩略图降级卡片：居中显示附件文件名
class _Fallback extends StatelessWidget {
  const _Fallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: t.text3, fontSize: 10),
        ),
      ),
    );
  }
}
