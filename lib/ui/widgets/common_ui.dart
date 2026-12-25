import 'dart:ui';

import 'package:anchor_mobile/store/workbench_state.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:material_ui/material_ui.dart';

Color projectColorToFlutter(String colorKey) => switch (colorKey) {
      'blue' => const Color(0xFF3B82F6),
      'indigo' => const Color(0xFF6366F1),
      'purple' => const Color(0xFFA855F7),
      'pink' => const Color(0xFFEC4899),
      'orange' => const Color(0xFFF97316),
      'green' => const Color(0xFF22C55E),
      'teal' => const Color(0xFF14B8A6),
      'slate' => const Color(0xFF64748B),
      _ => const Color(0xFF3B82F6),
    };

Color prioColor(int prio, AnchorTokens t) => switch (prio) {
      1 => t.statusRed,
      2 => t.statusOrange,
      3 => t.statusSky,
      _ => t.statusGray,
    };

Future<T?> showAnchorSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
}) {
  final t = context.tokens;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: t.backdropMask,
    builder: (ctx) {
      final tokens = ctx.tokens;
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            decoration: BoxDecoration(
              color: tokens.thick.withValues(alpha: isDark ? 0.88 : 0.94),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              border: Border(
                top: BorderSide(
                  color: isDark ? Colors.white.withValues(alpha: 0.16) : tokens.hairline,
                  width: 0.9,
                ),
                left: BorderSide(color: tokens.hairlineSoft),
                right: BorderSide(color: tokens.hairlineSoft),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.text4.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 6),
                Flexible(child: builder(ctx)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Future<bool> showAnchorConfirm({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
  bool destructive = false,
}) async {
  final t = context.tokens;
  final result = await showDialog<bool>(
    context: context,
    barrierColor: t.backdropMask,
    builder: (ctx) => AlertDialog(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: t.hairline),
      ),
      title: Text(title, style: TextStyle(color: t.text1, fontSize: 17, fontWeight: FontWeight.w600)),
      content: Text(message, style: TextStyle(color: t.text2, fontSize: 14, height: 1.5)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel, style: TextStyle(color: t.text3)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: destructive ? t.statusRed : t.accent,
            foregroundColor: destructive ? Colors.white : t.accentInk,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

class AnchorToastOverlay extends StatelessWidget {
  const AnchorToastOverlay({
    super.key,
    required this.toast,
    required this.onDismiss,
  });

  final ToastMessage? toast;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    if (toast == null) return const SizedBox.shrink();
    final t = context.tokens;
    final bg = toast!.isError ? t.statusRed : t.toastBg;
    final fg = toast!.isError ? Colors.white : t.toastFg;

    return Positioned(
      left: 16,
      right: 16,
      bottom: 92,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  toast!.text,
                  style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w500),
                ),
              ),
              if (toast!.actionLabel != null && toast!.onAction != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: fg,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    toast!.onAction!.call();
                    onDismiss();
                  },
                  child: Text(
                    toast!.actionLabel!,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AnchorEmptyState extends StatelessWidget {
  const AnchorEmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: t.text4),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: t.text3, fontSize: 14, height: 1.5),
            ),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
