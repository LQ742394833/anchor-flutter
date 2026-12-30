import 'dart:ui';

import 'package:anchor_mobile/l10n/strings.dart';
import 'package:anchor_mobile/storage/prefs_store.dart';
import 'package:anchor_mobile/store/workbench_state.dart';
import 'package:anchor_mobile/ui/widgets/liquid_glass.dart';
import 'package:anchor_mobile/ui/widgets/water_ripple_nav_bar.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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

/// 全屏页面转场路由（对齐 PWA 全屏页面栈 `FullScreenPage`）。
///
/// 职责：
/// - 新页自右侧滑入（自带左侧投影），旧页同时向左做 22% 视差位移；关闭时反向播放；
/// - 时长与曲线对齐 PWA：进入 340ms、退出 300ms，`Cubic(0.32, 0.76, 0, 1)`；
/// - 系统返回键 / 手势返回走同一条反向动画；
/// - 系统开启「减弱动效」时退化为瞬时切换。
///
/// 适用场景：所有内容型二级页面（待办/随手记详情、同步设置、回收站、全局搜索、
/// 移动到、设置、文档阅读、知识星球等），替代原先的底部抽屉与内容型弹窗。
class AnchorPageRoute<T> extends PageRoute<T> {
  AnchorPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  /// 与 PWA `.ap-page-panel` 一致的缓动曲线
  static const Curve _curve = Cubic(0.32, 0.76, 0, 1);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 减动效：直接返回内容，避免测试与无障碍模式下的长动画
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return child;
    }
    // 用 chain(CurveTween) 而不是 CurvedAnimation：后者会注册监听，buildTransitions
    // 每次重建都会叠加 listener
    final slideIn = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
        .chain(CurveTween(curve: _curve))
        .animate(animation);
    final parallax = Tween<Offset>(begin: Offset.zero, end: const Offset(-0.22, 0))
        .chain(CurveTween(curve: _curve))
        .animate(secondaryAnimation);
    return SlideTransition(
      // 旧页视差：被上层新页压住时向左让位
      position: parallax,
      child: SlideTransition(
        position: slideIn,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            boxShadow: [
              BoxShadow(color: Color(0x33000000), blurRadius: 28, offset: Offset(-10, 0)),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// 以全屏页面方式打开一个二级页面（统一使用 [AnchorPageRoute] 转场）。
///
/// 与 [showAnchorSheet] 的分工：内容型页面一律走本方法；底部轻量面板
/// （快捷操作 / 新建选择 / 快捷改期）仍用 [showAnchorSheet]。
Future<T?> showAnchorPage<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return Navigator.of(context).push<T>(AnchorPageRoute<T>(builder: builder));
}

/// 单行/多行文本输入全屏页（对齐 PWA「输入名称」全屏页）。
///
/// 职责：替代原先的 `AlertDialog` 内容型弹窗——顶部关闭按钮 + 标题 + 右侧确认按钮，
/// 下方是自动聚焦的输入框；点确认返回输入内容，点关闭/返回键返回 `null`。
///
/// 适用场景：新建文档 / 新建目录 / 重命名文档等「输入名称」流程。
Future<String?> showAnchorInputPage({
  required BuildContext context,
  required AnchorStrings strings,
  required String title,
  String initialText = '',
  String? hintText,
  String confirmLabel = '',
}) {
  return showAnchorPage<String>(
    context: context,
    builder: (_) => AnchorInputPage(
      strings: strings,
      title: title,
      initialText: initialText,
      hintText: hintText,
      confirmLabel: confirmLabel,
    ),
  );
}

/// [showAnchorInputPage] 的页面本体；独立成类便于测试直接挂载。
class AnchorInputPage extends StatefulWidget {
  const AnchorInputPage({
    super.key,
    required this.strings,
    required this.title,
    this.initialText = '',
    this.hintText,
    this.confirmLabel = '',
  });

  final AnchorStrings strings;
  final String title;
  final String initialText;
  final String? hintText;
  final String confirmLabel;

  @override
  State<AnchorInputPage> createState() => _AnchorInputPageState();
}

class _AnchorInputPageState extends State<AnchorInputPage> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _ctrl.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = widget.strings;
    final label = widget.confirmLabel.isEmpty ? s.confirm : widget.confirmLabel;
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
            title: widget.title,
            trailing: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: t.accent,
                foregroundColor: t.accentInk,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _submit,
              child: Text(label),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(hintText: widget.hintText),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 全屏页面统一顶栏：左侧返回/关闭，中间标题，右侧动作按钮。
///
/// 居中口径（v1.9.7，对齐 PWA `SheetHeader` 三列网格）：
/// - 左右按钮组宽度不对称时标题仍严格位于屏幕中线（两侧平分剩余空间）；
/// - 标题过长时只压缩标题列并在两侧按钮之间单行省略，按钮永不被挤压或遮挡；
/// - 固定高度 [height]，页面内容区独立滚动，不随正文滚走。
///
/// 协作对象：待办/随手记详情、同步设置、回收站、移动到、知识库输入页（[AnchorInputPage]）。
class AnchorPageHeader extends StatelessWidget {
  const AnchorPageHeader({
    super.key,
    this.leading,
    required this.title,
    this.trailing,
    this.titleStyle,
    this.height = 52,
  });

  final Widget? leading;
  final String title;
  final Widget? trailing;

  /// 标题样式覆盖：默认 17 / w700 / `t.text1`
  final TextStyle? titleStyle;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final style = titleStyle ??
        TextStyle(color: t.text1, fontSize: 17, fontWeight: FontWeight.w700);
    // 标题自然宽度（不换行、不截断），供布局代理判断「居中」还是「压缩省略」
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
    )..layout();
    final double naturalTitleWidth = painter.width;
    painter.dispose();
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: CustomMultiChildLayout(
          delegate: _AnchorPageHeaderLayout(
            gap: 8,
            naturalTitleWidth: naturalTitleWidth,
          ),
          children: [
            LayoutId(
              id: _HeaderSlot.leading,
              child: leading ?? const SizedBox.shrink(),
            ),
            LayoutId(
              id: _HeaderSlot.title,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: style,
              ),
            ),
            LayoutId(
              id: _HeaderSlot.trailing,
              child: trailing ?? const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

enum _HeaderSlot { leading, title, trailing }

/// 三列布局：左右列平分剩余空间 → 标题列居中；空间不足时横向压缩标题列（单行省略）。
class _AnchorPageHeaderLayout extends MultiChildLayoutDelegate {
  _AnchorPageHeaderLayout({required this.gap, required this.naturalTitleWidth});

  final double gap;

  /// 标题未受约束时的自然宽度（由 [AnchorPageHeader] 用 TextPainter 量出）
  final double naturalTitleWidth;

  @override
  void performLayout(Size size) {
    final double maxW = size.width;
    final Size leadingSize = layoutChild(
      _HeaderSlot.leading,
      BoxConstraints(maxWidth: maxW, minHeight: 0, maxHeight: size.height),
    );
    final Size trailingSize = layoutChild(
      _HeaderSlot.trailing,
      BoxConstraints(maxWidth: maxW, minHeight: 0, maxHeight: size.height),
    );
    final double lw = leadingSize.width;
    final double rw = trailingSize.width;
    final double avail = maxW - gap * 2;
    final double sideMin = lw > rw ? lw : rw;
    final double titleNatural = naturalTitleWidth;

    final bool canCenter = avail >= titleNatural + sideMin * 2;
    double titleX;
    double titleW;
    if (canCenter) {
      // 两侧等宽 → 标题位于整个顶栏的水平中线
      final double side = (avail - titleNatural) / 2;
      titleW = titleNatural;
      titleX = side + gap;
    } else {
      // 标题过长：两侧按自身宽度占位，标题列占满中间剩余空间
      titleW = avail - lw - rw;
      if (titleW < 0) titleW = 0;
      titleX = lw + gap;
    }

    final Size titleSize = layoutChild(
      _HeaderSlot.title,
      BoxConstraints(minWidth: titleW, maxWidth: titleW, maxHeight: size.height),
    );
    final double titleY = (size.height - titleSize.height) / 2;

    positionChild(
      _HeaderSlot.leading,
      Offset(0, (size.height - leadingSize.height) / 2),
    );
    positionChild(_HeaderSlot.title, Offset(titleX, titleY));
    positionChild(
      _HeaderSlot.trailing,
      Offset(maxW - trailingSize.width, (size.height - trailingSize.height) / 2),
    );
  }

  @override
  bool shouldRelayout(_AnchorPageHeaderLayout oldDelegate) =>
      oldDelegate.gap != gap ||
      oldDelegate.naturalTitleWidth != naturalTitleWidth;
}

/// 全屏二级页面外壳：统一画布底色 + 安全区。
///
/// 为什么需要：原先的内容型组件（待办/随手记/同步/回收站/搜索/移动到）是为底部抽屉
/// 写的，只返回内容区、不带 Scaffold；改成 [AnchorPageRoute] 全屏页后必须由外壳
/// 提供底色与安全区，否则页面会透出上一层的画面或内容顶到状态栏。
class AnchorPageScaffold extends StatelessWidget {
  const AnchorPageScaffold({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(child: child),
    );
  }
}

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
              // 四边必须先取同一颜色：Border 只有颜色一致时才允许配 borderRadius，
              // 原先「top 高亮 + 左右浅线」在 debug/测试里会直接抛断言
              border: Border.all(
                color: isDark ? Colors.white.withValues(alpha: 0.16) : tokens.hairline,
                width: 0.9,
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
    this.navStyle = UiPrefs.navStyleWave,
  });

  final ToastMessage? toast;
  final VoidCallback onDismiss;
  final String navStyle;

  @override
  Widget build(BuildContext context) {
    if (toast == null) return const SizedBox.shrink();
    final t = context.tokens;
    final bg = toast!.isError ? t.statusRed : t.toastBg;
    final fg = toast!.isError ? Colors.white : t.toastFg;

    return Positioned(
      left: 16,
      right: 16,
      bottom: navBarToastBottomOffset(context, navStyle),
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
