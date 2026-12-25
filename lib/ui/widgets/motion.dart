import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 移动端交互动效与触感统一工具。
///
/// 职责：
/// - [PressableScale]：给按钮 / 可点击行提供「按下轻微缩放」反馈，解决 Flutter 下
///   InkWell 被不透明 Container 遮挡导致点击无视觉反馈的问题；
/// - [HapticTap]：统一的轻触震动封装，对齐 PWA 的 `navigator.vibrate(8)`；
/// - [CollapsibleChildren]：目录展开 / 收起的高度 + 淡入过渡（复刻 PWA `.ap-dir-collapse`）；
/// - [TabSwitchTransition]：页签切换的淡入 + 微缩放过渡（不重建页面，保留滚动状态）。
///
/// 协作对象：`anchor_app.dart`（页签与底部导航）、`knowledge_tab.dart`（目录树与树行）、
/// `settings_sheet.dart`（设置行与按钮）。

/// 触感反馈统一入口。
///
/// 默认开启；用户在设置里关闭「触感反馈」后由 [setHapticsEnabled] 置为 false，
/// 所有调用点无需各自判断开关。
class HapticTap {
  HapticTap._();

  static bool _enabled = true;

  /// 由界面偏好同步开关状态（在 `AnchorApp.build` 中调用）。
  static void setEnabled(bool enabled) {
    _enabled = enabled;
  }

  /// 轻触反馈：对应 Android 的 `KEYBOARD_TAP` 级别，足够轻但可感知。
  ///
  /// 平台差异说明：
  /// - Android：依赖系统「触感反馈」总开关；部分国产 ROM 即使应用请求也可能无感，
  ///   因此不能把关键交互做成只靠震动反馈；
  /// - iOS：走 `UIImpactFeedbackGenerator` 轻反馈，不受系统总开关影响。
  static Future<void> tap() async {
    if (!_enabled) return;
    await HapticFeedback.selectionClick();
  }

  /// 稍微明确一档的反馈，用于拖拽开始、删除确认等动作。
  static Future<void> medium() async {
    if (!_enabled) return;
    await HapticFeedback.lightImpact();
  }
}

/// 按下轻微缩放的交互包装器。
///
/// 用法：把可点击的按钮或整行包在 [PressableScale] 里，缩放在按压时生效，
/// 松开 / 手势取消后回弹；`onTap` 为空时不做任何动画（禁用态）。
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.duration = const Duration(milliseconds: 110),
    this.haptics = true,
    this.enabled = true,
  });

  final Widget child;

  /// 点击回调；为 null 表示禁用，不触发按压动画与震动。
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 按下时的缩放比例，默认 0.96（约 4% 收缩，肉眼可见但不夸张）。
  final double pressedScale;
  final Duration duration;

  /// 是否触发一次轻触震动。
  final bool haptics;
  final bool enabled;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  void _setPressed(bool value) {
    if (!_interactive || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: _interactive
          ? () {
              if (widget.haptics) HapticTap.tap();
              widget.onTap!.call();
            }
          : null,
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              if (widget.haptics) HapticTap.medium();
              widget.onLongPress!.call();
            },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: widget.duration,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 为「自身已有点击处理」的按钮补上按压缩放反馈。
///
/// 与 [PressableScale] 的区别：本组件只用 [Listener] 监听指针按下/抬起来驱动缩放，
/// **不拦截点击事件**，因此可以直接包在 `FilledButton` / `FloatingActionButton` 外面，
/// 不会与其自身的 onPressed 重复触发。
class ScaleOnPress extends StatefulWidget {
  const ScaleOnPress({
    super.key,
    required this.child,
    this.pressedScale = 0.94,
    this.haptics = true,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;

  /// 按下时是否触发一次轻触震动。
  final bool haptics;
  final bool enabled;

  @override
  State<ScaleOnPress> createState() => _ScaleOnPressState();
}

class _ScaleOnPressState extends State<ScaleOnPress> {
  bool _pressed = false;

  void _set(bool v) {
    if (!widget.enabled || _pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        _set(true);
        if (widget.haptics) HapticTap.tap();
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 可折叠子树：展开时高度从 0 过渡到内容高度并淡入，收起时反向过渡。
///
/// 复刻 PWA `.ap-dir-collapse`（grid-template-rows 0fr→1fr + 子行淡入）的观感：
/// - 展开 240ms（easeOutCubic），子内容延迟 40ms 淡入；
/// - 收起 200ms（easeInCubic），淡出略快于高度收缩，避免内容被压扁；
/// - 收起后通过 [IgnorePointer] 让子行不可点击，避免误触不可见元素。
class CollapsibleChildren extends StatefulWidget {
  const CollapsibleChildren({
    super.key,
    required this.expanded,
    required this.child,
    this.expandDuration = const Duration(milliseconds: 240),
    this.collapseDuration = const Duration(milliseconds: 200),
  });

  final bool expanded;
  final Widget child;
  final Duration expandDuration;
  final Duration collapseDuration;

  @override
  State<CollapsibleChildren> createState() => _CollapsibleChildrenState();
}

class _CollapsibleChildrenState extends State<CollapsibleChildren>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.expandDuration,
    reverseDuration: widget.collapseDuration,
    value: widget.expanded ? 1.0 : 0.0,
  );

  @override
  void didUpdateWidget(CollapsibleChildren oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded != oldWidget.expanded) {
      if (widget.expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        // 高度用 easeOutCubic，淡入淡出用更快的缓动，观感更「跟手」
        final sizeT = Curves.easeOutCubic.transform(t);
        final opacityT = Curves.easeOut.transform(
          ((t - 0.10) / 0.90).clamp(0.0, 1.0).toDouble(),
        );
        return IgnorePointer(
          ignoring: t == 0,
          child: ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: sizeT,
              child: Opacity(opacity: opacityT.toDouble(), child: child),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 页签切换过渡：内容淡入 + 轻微放大（0.985 → 1.0）。
///
/// 不销毁子页面，配合 `IndexedStack` 使用可保留各页签滚动位置与输入状态；
/// 仅在 [tabKey] 变化时重播一次过渡动画。
class TabSwitchTransition extends StatefulWidget {
  const TabSwitchTransition({
    super.key,
    required this.tabKey,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
  });

  /// 当前页签标识，变化即触发过渡。
  final Object tabKey;
  final Widget child;
  final Duration duration;

  @override
  State<TabSwitchTransition> createState() => _TabSwitchTransitionState();
}

class _TabSwitchTransitionState extends State<TabSwitchTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1.0,
  );

  @override
  void didUpdateWidget(TabSwitchTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tabKey != oldWidget.tabKey) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        return Opacity(
          opacity: 0.55 + 0.45 * t,
          child: Transform.scale(
            scale: 0.985 + 0.015 * t,
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
