import 'dart:math' as math;

import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 横向滑动停靠宽度、展开阈值与最大橡皮筋位移（dp）。
const double kSwipeTaskActionWidth = 88.0;
const double kSwipeTaskThreshold = 46.0;
const double kSwipeTaskMaxOffset = 116.0;

/// 可复用横向滑动任务行操作抽屉（二次确认防误触，对齐 PWA `SwipeableTaskRow`）。
///
/// 交互约定：
/// - 0.78× 柔和阻尼跟手 + 超过停靠宽度后的橡皮筋缓冲，松手 320ms `Curves.easeOutCubic` 丝滑停靠/回位；
/// - 右滑超过阈值松手：平滑停靠露出左侧绿色「完成 / 重开」确认按钮（不直接触发），点击按钮二次确认执行 [onToggleDone]；
/// - 左滑超过阈值松手：平滑停靠露出右侧琥珀色「改期」确认按钮（不直接触发），点击按钮二次确认执行 [onReschedule]；
/// - 展开停靠态下轻点卡片主体或反向轻划即可丝滑合上，绝不误开详情；
/// - 完整适配 `MediaQuery.disableAnimationsOf(context)` 与 `pure-print` 墨水屏退化。
class SwipeableTaskRow extends StatefulWidget {
  const SwipeableTaskRow({
    super.key,
    required this.done,
    required this.onToggleDone,
    this.onReschedule,
    this.completeLabel,
    this.reopenLabel,
    this.rescheduleLabel,
    this.borderRadius = 12.0,
    required this.child,
  });

  final bool done;
  final VoidCallback onToggleDone;
  final VoidCallback? onReschedule;
  final String? completeLabel;
  final String? reopenLabel;
  final String? rescheduleLabel;
  final double borderRadius;
  final Widget child;

  @override
  State<SwipeableTaskRow> createState() => _SwipeableTaskRowState();
}

class _SwipeableTaskRowState extends State<SwipeableTaskRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settleCtrl;
  late final ValueNotifier<double> _offsetNotifier;

  double _rawDragDx = 0.0;
  double _animFrom = 0.0;
  double _animTo = 0.0;
  bool _crossedThreshold = false;

  @override
  void initState() {
    super.initState();
    _offsetNotifier = ValueNotifier<double>(0.0);
    _settleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..addListener(_onSettleTick);
  }

  @override
  void dispose() {
    _settleCtrl.removeListener(_onSettleTick);
    _settleCtrl.dispose();
    _offsetNotifier.dispose();
    super.dispose();
  }

  void _onSettleTick() {
    final t = Curves.easeOutCubic.transform(_settleCtrl.value);
    _offsetNotifier.value = _animFrom + (_animTo - _animFrom) * t;
  }

  double _applySilkyDrag(double raw) {
    final clampedRaw = widget.onReschedule == null && raw < 0 ? 0.0 : raw;
    final sign = clampedRaw < 0 ? -1.0 : 1.0;
    final damped = clampedRaw.abs() * 0.78;
    if (damped <= kSwipeTaskActionWidth) return sign * damped;
    return sign *
        math.min(
          kSwipeTaskMaxOffset,
          kSwipeTaskActionWidth + (damped - kSwipeTaskActionWidth) * 0.22,
        );
  }

  void _handleDragStart(DragStartDetails details) {
    if (_settleCtrl.isAnimating) {
      _settleCtrl.stop();
    }
    _rawDragDx = _offsetNotifier.value / 0.78;
    _crossedThreshold = _offsetNotifier.value.abs() >= kSwipeTaskThreshold;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    _rawDragDx += details.delta.dx;
    if (widget.onReschedule == null && _rawDragDx < 0) {
      _rawDragDx = 0;
    }
    final nextDx = _applySilkyDrag(_rawDragDx);
    _offsetNotifier.value = nextDx;

    final nowCrossed = nextDx.abs() >= kSwipeTaskThreshold;
    if (nowCrossed && !_crossedThreshold) {
      _crossedThreshold = true;
      HapticTap.tap();
    } else if (!nowCrossed && _crossedThreshold) {
      _crossedThreshold = false;
    }
  }

  void _finishDrag({required bool cancelled}) {
    final finalDx = _offsetNotifier.value;
    _rawDragDx = 0.0;
    _crossedThreshold = false;

    if (cancelled) {
      _animateTo(0.0);
      return;
    }

    // 松手后平滑停靠露出操作按钮，不直接触发动作（需点击按钮二次确认）
    if (finalDx >= kSwipeTaskThreshold) {
      _animateTo(kSwipeTaskActionWidth);
    } else if (finalDx <= -kSwipeTaskThreshold && widget.onReschedule != null) {
      _animateTo(-kSwipeTaskActionWidth);
    } else {
      _animateTo(0.0);
    }
  }

  void _animateTo(double target) {
    final from = _offsetNotifier.value;
    if ((target - from).abs() < 0.05) {
      _offsetNotifier.value = target;
      return;
    }
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _settleCtrl.stop();
      _offsetNotifier.value = target;
      return;
    }
    _animFrom = from;
    _animTo = target;
    _settleCtrl.forward(from: 0.0);
  }

  void _closeDrawer() => _animateTo(0.0);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isFlat = context.cardTokens.flat;
    final radius = BorderRadius.circular(widget.borderRadius);

    final rightActionLabel = widget.done
        ? (widget.reopenLabel ?? '重开')
        : (widget.completeLabel ?? '完成');
    final leftActionLabel = widget.rescheduleLabel ?? '改期';

    final leftBgColor = isFlat ? t.bgSubtle : t.statusGreen;
    final leftFgColor = isFlat ? t.text1 : Colors.white;
    final rightBgColor = isFlat ? t.bgSubtle : t.statusOrange;
    final rightFgColor = isFlat ? t.text1 : Colors.white;
    final flatBorder = isFlat ? Border.all(color: t.hairline, width: 1.0) : null;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _handleDragStart,
      onHorizontalDragUpdate: _handleDragUpdate,
      onHorizontalDragEnd: (_) => _finishDrag(cancelled: false),
      onHorizontalDragCancel: () => _finishDrag(cancelled: true),
      child: ClipRRect(
        borderRadius: radius,
        child: ValueListenableBuilder<double>(
          valueListenable: _offsetNotifier,
          builder: (context, dx, child) {
            final showRightBg = dx > 1.0;
            final showLeftBg = dx < -1.0 && widget.onReschedule != null;
            final isOpen = dx.abs() >= kSwipeTaskThreshold;
            final progress = (dx.abs() / kSwipeTaskActionWidth).clamp(0.0, 1.0);
            final badgeScale = 0.84 + progress * 0.16;
            final bgOpacity = (0.25 + progress * 0.75).clamp(0.0, 1.0);

            return Stack(
              children: [
                if (showRightBg)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: kSwipeTaskActionWidth,
                    child: Opacity(
                      opacity: bgOpacity,
                      child: GestureDetector(
                        key: const ValueKey<String>('swipe_right_underlay'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticTap.tap();
                          _closeDrawer();
                          widget.onToggleDone();
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: leftBgColor,
                            borderRadius: radius,
                            border: flatBorder,
                          ),
                          alignment: Alignment.center,
                          child: Transform.scale(
                            scale: badgeScale,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  widget.done
                                      ? LucideIcons.rotateCcw
                                      : LucideIcons.check,
                                  size: 16,
                                  color: leftFgColor,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  rightActionLabel,
                                  style: TextStyle(
                                    color: leftFgColor,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (showLeftBg)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: kSwipeTaskActionWidth,
                    child: Opacity(
                      opacity: bgOpacity,
                      child: GestureDetector(
                        key: const ValueKey<String>('swipe_left_underlay'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticTap.tap();
                          _closeDrawer();
                          widget.onReschedule?.call();
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: rightBgColor,
                            borderRadius: radius,
                            border: flatBorder,
                          ),
                          alignment: Alignment.center,
                          child: Transform.scale(
                            scale: badgeScale,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.calendarClock,
                                  size: 15,
                                  color: rightFgColor,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  leftActionLabel,
                                  style: TextStyle(
                                    color: rightFgColor,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(dx, 0),
                  child: isOpen
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _closeDrawer,
                          child: AbsorbPointer(child: child),
                        )
                      : child,
                ),
              ],
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
