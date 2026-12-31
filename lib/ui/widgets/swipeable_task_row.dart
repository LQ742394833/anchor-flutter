import 'dart:math' as math;

import 'package:anchor_mobile/ui/theme/anchor_card_tokens.dart';
import 'package:anchor_mobile/ui/theme/anchor_theme.dart';
import 'package:anchor_mobile/ui/widgets/motion.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 横向滑动触发阈值（dp）与最大橡皮筋位移。
const double kSwipeTaskThreshold = 64.0;
const double kSwipeTaskMaxOffset = 104.0;

/// 可复用横向滑动任务行容器（对齐 PWA `SwipeableTaskRow`）。
///
/// 交互约定：
/// - 使用 `GestureDetector` 的 `onHorizontalDragStart/Update/End/Cancel`，天然在手势竞技场中与
///   垂直 `ListView` 滚动和平共处、互不冲突；
/// - 右滑 `> 64dp`：露出左侧绿色「完成 / 重开」操作底衬，过阈值触发一次 [HapticTap.tap]，松手执行 [onToggleDone]；
/// - 左滑 `< -64dp`：露出右侧琥珀色「改期」操作底衬，过阈值触发一次 [HapticTap.tap]，松手执行 [onReschedule]；
/// - 松手使用 220ms `Curves.easeOutCubic` 平滑回弹，全程通过 `ValueNotifier` 局部重绘，零父级重建；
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
  late final AnimationController _returnCtrl;
  late final ValueNotifier<double> _offsetNotifier;

  double _rawDragDx = 0.0;
  double _returnFrom = 0.0;
  bool _crossedThreshold = false;

  @override
  void initState() {
    super.initState();
    _offsetNotifier = ValueNotifier<double>(0.0);
    _returnCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onReturnTick);
  }

  @override
  void dispose() {
    _returnCtrl.removeListener(_onReturnTick);
    _returnCtrl.dispose();
    _offsetNotifier.dispose();
    super.dispose();
  }

  void _onReturnTick() {
    final t = Curves.easeOutCubic.transform(_returnCtrl.value);
    _offsetNotifier.value = _returnFrom * (1.0 - t);
  }

  double _applyRubberBand(double raw) {
    final clampedRaw = widget.onReschedule == null && raw < 0 ? 0.0 : raw;
    final sign = clampedRaw < 0 ? -1.0 : 1.0;
    final absVal = clampedRaw.abs();
    if (absVal <= 76.0) return clampedRaw;
    return sign * math.min(kSwipeTaskMaxOffset, 76.0 + (absVal - 76.0) * 0.28);
  }

  void _handleDragStart(DragStartDetails details) {
    if (_returnCtrl.isAnimating) {
      _returnCtrl.stop();
    }
    _rawDragDx = _offsetNotifier.value;
    _crossedThreshold = _offsetNotifier.value.abs() >= kSwipeTaskThreshold;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    _rawDragDx += details.delta.dx;
    if (widget.onReschedule == null && _rawDragDx < 0) {
      _rawDragDx = 0;
    }
    final nextDx = _applyRubberBand(_rawDragDx);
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

    _animateReturn(finalDx);

    if (cancelled) return;
    if (finalDx > kSwipeTaskThreshold) {
      widget.onToggleDone();
    } else if (finalDx < -kSwipeTaskThreshold && widget.onReschedule != null) {
      widget.onReschedule!.call();
    }
  }

  void _animateReturn(double from) {
    if (from.abs() < 0.05) {
      _offsetNotifier.value = 0.0;
      return;
    }
    final disableAnimations = mounted && MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _returnCtrl.stop();
      _offsetNotifier.value = 0.0;
      return;
    }
    _returnFrom = from;
    _returnCtrl.forward(from: 0.0);
  }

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
            final progress = (dx.abs() / kSwipeTaskThreshold).clamp(0.0, 1.0);
            final ready = dx.abs() >= kSwipeTaskThreshold;
            final badgeScale = ready ? 1.08 : (0.86 + progress * 0.14);
            final bgOpacity = (0.25 + progress * 0.75).clamp(0.0, 1.0);

            return Stack(
              children: [
                if (showRightBg)
                  Positioned.fill(
                    child: Opacity(
                      opacity: bgOpacity,
                      child: Container(
                        key: const ValueKey<String>('swipe_right_underlay'),
                        padding: const EdgeInsets.only(left: 16),
                        decoration: BoxDecoration(
                          color: leftBgColor,
                          borderRadius: radius,
                          border: flatBorder,
                        ),
                        alignment: Alignment.centerLeft,
                        child: Transform.scale(
                          scale: badgeScale,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.done ? LucideIcons.rotateCcw : LucideIcons.check,
                                size: 16,
                                color: leftFgColor,
                              ),
                              const SizedBox(width: 5),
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
                if (showLeftBg)
                  Positioned.fill(
                    child: Opacity(
                      opacity: bgOpacity,
                      child: Container(
                        key: const ValueKey<String>('swipe_left_underlay'),
                        padding: const EdgeInsets.only(right: 16),
                        decoration: BoxDecoration(
                          color: rightBgColor,
                          borderRadius: radius,
                          border: flatBorder,
                        ),
                        alignment: Alignment.centerRight,
                        child: Transform.scale(
                          scale: badgeScale,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                leftActionLabel,
                                style: TextStyle(
                                  color: rightFgColor,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                LucideIcons.calendarClock,
                                size: 15,
                                color: rightFgColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(dx, 0),
                  child: child,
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
