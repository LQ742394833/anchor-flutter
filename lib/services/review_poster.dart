import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anchor_mobile/domain/date.dart';
import 'package:anchor_mobile/domain/review.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:anchor_mobile/theme/anchor_tokens.g.dart';
import 'package:anchor_mobile/ui/widgets/common_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// 复盘热力图单个日期格（用于纯离线海报渲染）
class ReviewPosterHeatCell {
  const ReviewPosterHeatCell({
    required this.ymd,
    required this.count,
    required this.level,
  });

  final String ymd;
  final int count;
  final int level;
}

/// 复盘长图导出结果
class ReviewPosterExportResult {
  const ReviewPosterExportResult({
    required this.fileName,
    required this.filePath,
    required this.bytesLength,
  });

  final String fileName;
  final String filePath;
  final int bytesLength;
}

const double _posterW = 750.0;
const double _posterDpr = 2.0;
const double _padX = 40.0;
const double _cardW = _posterW - _padX * 2;

class _PosterPalette {
  const _PosterPalette({
    required this.isDark,
    required this.canvas,
    required this.accent,
    required this.sky,
    required this.green,
    required this.orange,
    required this.red,
    required this.text1,
    required this.text2,
    required this.text3,
    required this.glassFill,
    required this.glassBorder,
    required this.glassInnerTop,
    required this.subtleFill,
  });

  factory _PosterPalette.fromTokens(AnchorTokens t, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return _PosterPalette(
      isDark: isDark,
      canvas: t.canvas,
      accent: t.accent,
      sky: t.statusSky,
      green: t.statusGreen,
      orange: t.statusOrange,
      red: t.statusRed,
      text1: t.text1,
      text2: t.text2,
      text3: t.text3,
      glassFill: isDark
          ? const Color(0xC718232E) // rgba(24, 35, 46, 0.78)
          : const Color(0xCCFFFFFF), // rgba(255, 255, 255, 0.80)
      glassBorder: isDark
          ? Colors.white.withValues(alpha: 0.10)
          : const Color(0xFF10242C).withValues(alpha: 0.09),
      glassInnerTop: isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.white.withValues(alpha: 0.90),
      subtleFill: isDark
          ? Colors.white.withValues(alpha: 0.08)
          : const Color(0xFF10242C).withValues(alpha: 0.07),
    );
  }

  final bool isDark;
  final Color canvas;
  final Color accent;
  final Color sky;
  final Color green;
  final Color orange;
  final Color red;
  final Color text1;
  final Color text2;
  final Color text3;
  final Color glassFill;
  final Color glassBorder;
  final Color glassInnerTop;
  final Color subtleFill;
}

Color _heatCellColor(int level, _PosterPalette pal) {
  if (level <= 0) {
    return pal.isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFF10242C).withValues(alpha: 0.06);
  }
  if (level == 1) return pal.accent.withValues(alpha: pal.isDark ? 0.24 : 0.22);
  if (level == 2) return pal.accent.withValues(alpha: pal.isDark ? 0.54 : 0.52);
  return pal.accent;
}

void _drawGlassCard(
  Canvas canvas,
  double x,
  double y,
  double w,
  double h,
  double r,
  _PosterPalette pal,
) {
  final rect = Rect.fromLTWH(x, y, w, h);
  final rrect = RRect.fromRectAndRadius(rect, Radius.circular(r));

  // 柔和阴影
  final shadowPaint = Paint()
    ..color = pal.isDark
        ? Colors.black.withValues(alpha: 0.32)
        : const Color(0xFF10242C).withValues(alpha: 0.08)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
  canvas.drawRRect(rrect.shift(const Offset(0, 6)), shadowPaint);

  // 磨砂玻璃主底色
  canvas.drawRRect(rrect, Paint()..color = pal.glassFill);

  // 顶部微高光
  canvas.save();
  canvas.clipRRect(rrect);
  final topRect = Rect.fromLTWH(x, y, w, 36);
  final topPaint = Paint()
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [pal.glassInnerTop, Colors.white.withValues(alpha: 0)],
    ).createShader(topRect);
  canvas.drawRect(topRect, topPaint);
  canvas.restore();

  // 细描边
  canvas.drawRRect(
    rrect,
    Paint()
      ..color = pal.glassBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0,
  );
}

void _drawAnchorEmblem(Canvas canvas, double cx, double cy, double r, Color color) {
  final p = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  // 顶环
  canvas.drawCircle(Offset(cx, cy - r * 0.52), r * 0.2, p);
  // 竖杆
  canvas.drawLine(Offset(cx, cy - r * 0.32), Offset(cx, cy + r * 0.56), p);
  // 横杠
  canvas.drawLine(
    Offset(cx - r * 0.38, cy - r * 0.08),
    Offset(cx + r * 0.38, cy - r * 0.08),
    p,
  );
  // 底部弧爪
  final arcRect = Rect.fromCircle(center: Offset(cx, cy + r * 0.05), radius: r * 0.54);
  canvas.drawArc(arcRect, math.pi * 0.16, math.pi * 0.68, false, p);
}

TextPainter _layoutText(
  String text, {
  required Color color,
  required double fontSize,
  FontWeight fontWeight = FontWeight.w500,
  double? maxWidth,
  int maxLines = 1,
  TextAlign textAlign = TextAlign.left,
  bool tabular = false,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: 1.2,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: textAlign,
    maxLines: maxLines,
    ellipsis: maxWidth != null ? '…' : null,
  );
  tp.layout(maxWidth: maxWidth ?? double.infinity);
  return tp;
}

void _paintTextMidLeft(
  Canvas canvas,
  String text,
  double x,
  double centerY, {
  required Color color,
  required double fontSize,
  FontWeight fontWeight = FontWeight.w500,
  double? maxWidth,
  bool tabular = false,
}) {
  final tp = _layoutText(
    text,
    color: color,
    fontSize: fontSize,
    fontWeight: fontWeight,
    maxWidth: maxWidth,
    tabular: tabular,
  );
  tp.paint(canvas, Offset(x, centerY - tp.height / 2));
}

void _paintTextMidRight(
  Canvas canvas,
  String text,
  double rightX,
  double centerY, {
  required Color color,
  required double fontSize,
  FontWeight fontWeight = FontWeight.w500,
  double? maxWidth,
  bool tabular = false,
}) {
  final tp = _layoutText(
    text,
    color: color,
    fontSize: fontSize,
    fontWeight: fontWeight,
    maxWidth: maxWidth,
    tabular: tabular,
  );
  tp.paint(canvas, Offset(rightX - tp.width, centerY - tp.height / 2));
}

void _paintTextCentered(
  Canvas canvas,
  String text,
  double centerX,
  double centerY, {
  required Color color,
  required double fontSize,
  FontWeight fontWeight = FontWeight.w500,
  double? maxWidth,
  bool tabular = false,
}) {
  final tp = _layoutText(
    text,
    color: color,
    fontSize: fontSize,
    fontWeight: fontWeight,
    maxWidth: maxWidth,
    textAlign: TextAlign.center,
    tabular: tabular,
  );
  tp.paint(canvas, Offset(centerX - tp.width / 2, centerY - tp.height / 2));
}

String _stripMdExt(String path) {
  for (final ext in const ['.md', '.markdown', '.html', '.htm']) {
    if (path.toLowerCase().endsWith(ext)) {
      return path.substring(0, path.length - ext.length);
    }
  }
  return path;
}

/// 纯离线 `dart:ui` 绘制 Anchor 磨砂复盘长图 PNG 字节（2x DPR，逻辑宽 750，自适应高度）。
Future<Uint8List> renderReviewPosterPng({
  required ReviewSnapshot review,
  required List<Project> projects,
  required List<ReviewPosterHeatCell> heatCells,
  required AnchorTokens tokens,
  required Brightness brightness,
  String lang = 'zh',
  DateTime? now,
}) async {
  final isEn = lang == 'en';
  final pal = _PosterPalette.fromTokens(tokens, brightness);
  final projMap = <String, Project>{for (final p in projects) p.id: p};

  // 取最多 28 天热力格，按周一..周日对齐
  final matrixCells = heatCells.length > 28
      ? heatCells.sublist(heatCells.length - 28)
      : heatCells;
  final firstDt =
      matrixCells.isNotEmpty ? parseLocalDate(matrixCells.first.ymd) : null;
  final leadingBlanks = firstDt != null ? (firstDt.weekday - DateTime.monday) : 0;
  final totalSlots = leadingBlanks + matrixCells.length;
  final heatRows = math.max(1, (totalSlots / 7).ceil());

  final effortItems = review.personal.effortByProject.take(8).toList();
  const maxDoneRows = 30;
  const maxCreatedRows = 25;
  const maxDocRows = 20;
  final doneItems = review.personal.doneTasks.take(maxDoneRows).toList();
  final doneOverflow = math.max(0, review.personal.doneTasks.length - doneItems.length);
  final createdItems = review.personal.createdTasks.take(maxCreatedRows).toList();
  final createdOverflow =
      math.max(0, review.personal.createdTasks.length - createdItems.length);
  final docItems = review.personal.docs.take(maxDocRows).toList();
  final docOverflow = math.max(0, review.personal.docs.length - docItems.length);

  // 预先精确计算总高度
  final double headerH = review.personal.bestDay != null ? 156.0 : 134.0;
  const double kpiCardH = 148.0;
  const double heatCellSize = 36.0;
  const double heatGap = 10.0;
  final double heatCardH = matrixCells.isNotEmpty
      ? 78.0 + 26.0 + heatRows * heatCellSize + (heatRows - 1) * heatGap + 24.0
      : 0.0;
  final double effortCardH =
      effortItems.isNotEmpty ? 64.0 + effortItems.length * 42.0 + 12.0 : 0.0;
  final double doneCardH = doneItems.isNotEmpty
      ? 66.0 + doneItems.length * 52.0 + (doneOverflow > 0 ? 32.0 : 0.0) + 12.0
      : 0.0;
  final double createdCardH = createdItems.isNotEmpty
      ? 66.0 + createdItems.length * 46.0 + (createdOverflow > 0 ? 32.0 : 0.0) + 12.0
      : 0.0;
  final double docsCardH = docItems.isNotEmpty
      ? 66.0 + docItems.length * 44.0 + (docOverflow > 0 ? 32.0 : 0.0) + 12.0
      : 94.0;
  const double footerH = 74.0;
  const double sectionGap = 20.0;

  var totalH = 38.0 + headerH + sectionGap + kpiCardH;
  if (heatCardH > 0) totalH += sectionGap + heatCardH;
  if (effortCardH > 0) totalH += sectionGap + effortCardH;
  if (doneCardH > 0) totalH += sectionGap + doneCardH;
  if (createdCardH > 0) totalH += sectionGap + createdCardH;
  if (docsCardH > 0) totalH += sectionGap + docsCardH;
  totalH += sectionGap + footerH;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(
    recorder,
    Rect.fromLTWH(0, 0, _posterW * _posterDpr, totalH * _posterDpr),
  );
  canvas.scale(_posterDpr, _posterDpr);

  // 1. 背景底色 + 柔和强调色氛围晕光
  canvas.drawRect(
    Rect.fromLTWH(0, 0, _posterW, totalH),
    Paint()..color = pal.canvas,
  );

  final glow1Rect = Rect.fromCircle(center: const Offset(_posterW * 0.86, 90), radius: 360);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, _posterW, totalH),
    Paint()
      ..shader = RadialGradient(
        colors: [
          pal.accent.withValues(alpha: pal.isDark ? 0.22 : 0.16),
          pal.accent.withValues(alpha: 0),
        ],
      ).createShader(glow1Rect),
  );

  final glow2Rect =
      Rect.fromCircle(center: Offset(_posterW * 0.14, totalH * 0.72), radius: 340);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, _posterW, totalH),
    Paint()
      ..shader = RadialGradient(
        colors: [
          pal.accent.withValues(alpha: pal.isDark ? 0.14 : 0.11),
          pal.accent.withValues(alpha: 0),
        ],
      ).createShader(glow2Rect),
  );

  var y = 38.0;

  // 2. Anchor 品牌头与周期标题
  {
    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(_padX, y, 42, 42),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      badgeRect,
      Paint()..color = pal.accent.withValues(alpha: pal.isDark ? 0.22 : 0.15),
    );
    canvas.drawRRect(
      badgeRect,
      Paint()
        ..color = pal.accent.withValues(alpha: 0.38)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    _drawAnchorEmblem(canvas, _padX + 21, y + 21, 14, pal.accent);

    _paintTextMidLeft(
      canvas,
      isEn ? 'ANCHOR · REVIEW' : 'ANCHOR · 锚点复盘',
      _padX + 54,
      y + 14,
      color: pal.text1,
      fontSize: 18,
      fontWeight: FontWeight.w700,
    );
    _paintTextMidLeft(
      canvas,
      '${review.period.startDate} ~ ${review.period.endDate}',
      _padX + 54,
      y + 34,
      color: pal.text3,
      fontSize: 13,
      fontWeight: FontWeight.w500,
      tabular: true,
    );

    _paintTextMidLeft(
      canvas,
      review.period.label,
      _padX,
      y + 84,
      color: pal.text1,
      fontSize: 34,
      fontWeight: FontWeight.w700,
      maxWidth: _cardW,
    );

    if (review.personal.bestDay != null) {
      final bd = review.personal.bestDay!;
      final bestStr = isEn
          ? 'Most productive day: ${bd.date} · ${bd.count} completed'
          : '最高产的一天：${bd.date} · 完成 ${bd.count} 项';
      _paintTextMidLeft(
        canvas,
        bestStr,
        _padX,
        y + 126,
        color: pal.text2,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        maxWidth: _cardW,
      );
    }

    y += headerH + sectionGap;
  }

  // 3. 五项核心 KPI + 圆环完成率
  {
    _drawGlassCard(canvas, _padX, y, _cardW, kpiCardH, 22, pal);

    const ringColW = 152.0;
    const metricsW = _cardW - ringColW;
    const colW = metricsW / 4;
    final metrics = [
      (label: isEn ? 'Done' : '完成', value: review.personal.doneCount, color: pal.accent),
      (label: isEn ? 'New' : '新建', value: review.personal.createdCount, color: pal.sky),
      (label: isEn ? 'Docs' : '文档', value: review.personal.docsCount, color: pal.green),
      (label: isEn ? 'Notes' : '灵感', value: review.personal.notesCount, color: pal.orange),
    ];
    final maxVal = metrics.fold<int>(1, (m, item) => item.value > m ? item.value : m);

    final sepPaint = Paint()
      ..color = pal.glassBorder
      ..strokeWidth = 1.0;

    for (var idx = 0; idx < metrics.length; idx++) {
      final m = metrics[idx];
      final cx = _padX + colW * idx + colW / 2;
      if (idx > 0) {
        final sx = _padX + colW * idx;
        canvas.drawLine(Offset(sx, y + 24), Offset(sx, y + kpiCardH - 24), sepPaint);
      }

      _paintTextCentered(
        canvas,
        '${m.value}',
        cx,
        y + 52,
        color: pal.text1,
        fontSize: 34,
        fontWeight: FontWeight.w700,
        tabular: true,
      );
      _paintTextCentered(
        canvas,
        m.label,
        cx,
        y + 92,
        color: pal.text3,
        fontSize: 15,
        fontWeight: FontWeight.w500,
      );

      final barW = colW - 36;
      final barX = cx - barW / 2;
      final barY = y + 116;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(barX, barY, barW, 5), const Radius.circular(3)),
        Paint()..color = pal.subtleFill,
      );
      final fillPct = m.value > 0 ? math.max(0.14, m.value / maxVal) : 0.0;
      if (fillPct > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(barX, barY, barW * fillPct, 5),
            const Radius.circular(3),
          ),
          Paint()..color = m.color,
        );
      }
    }

    // 分割线 + 第 5 栏圆环完成率
    const ringSepX = _padX + metricsW;
    canvas.drawLine(
      Offset(ringSepX, y + 20),
      Offset(ringSepX, y + kpiCardH - 20),
      sepPaint,
    );

    const rcx = ringSepX + ringColW / 2;
    final rcy = y + 64;
    const ringR = 36.0;
    final rate = review.personal.completionRate.clamp(0, 100);

    canvas.drawCircle(
      Offset(rcx, rcy),
      ringR,
      Paint()
        ..color = pal.subtleFill
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..isAntiAlias = true,
    );
    if (rate > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset(rcx, rcy), radius: ringR),
        -math.pi / 2,
        (math.pi * 2 * rate) / 100.0,
        false,
        Paint()
          ..color = pal.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.0
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
      );
    }

    _paintTextCentered(
      canvas,
      '$rate%',
      rcx,
      rcy + 1,
      color: rate > 0 ? pal.accent : pal.text3,
      fontSize: rate >= 100 ? 18 : 20,
      fontWeight: FontWeight.w700,
      tabular: true,
    );
    _paintTextCentered(
      canvas,
      isEn ? 'Completion' : '完成率',
      rcx,
      y + 122,
      color: pal.text3,
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );

    y += kpiCardH + sectionGap;
  }

  // 4. 完成热力矩阵（周一~周日对齐，最多 28 天）
  if (heatCardH > 0) {
    _drawGlassCard(canvas, _padX, y, _cardW, heatCardH, 22, pal);

    _paintTextMidLeft(
      canvas,
      isEn ? 'Activity · Last ${matrixCells.length} days' : '完成热力 · 近 ${matrixCells.length} 天',
      _padX + 24,
      y + 36,
      color: pal.text1,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    );

    // 右侧图例
    const legendRight = _padX + _cardW - 24;
    _paintTextMidRight(
      canvas,
      isEn ? 'More' : '多',
      legendRight,
      y + 36,
      color: pal.text3,
      fontSize: 13,
    );
    final moreW = isEn ? 36.0 : 20.0;
    for (var lv = 3; lv >= 0; lv--) {
      final lx = legendRight - moreW - (3 - lv) * 18 - 12;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(lx, y + 30, 12, 12), const Radius.circular(3)),
        Paint()..color = _heatCellColor(lv, pal),
      );
    }
    _paintTextMidRight(
      canvas,
      isEn ? 'Less' : '少',
      legendRight - moreW - 4 * 18 - 4,
      y + 36,
      color: pal.text3,
      fontSize: 13,
    );

    const gridW = 7 * heatCellSize + 6 * heatGap;
    const gridStartX = _padX + (_cardW - gridW) / 2;
    final weekdays = isEn
        ? const ['M', 'T', 'W', 'T', 'F', 'S', 'S']
        : const ['一', '二', '三', '四', '五', '六', '日'];
    for (var col = 0; col < 7; col++) {
      final wx = gridStartX + col * (heatCellSize + heatGap) + heatCellSize / 2;
      _paintTextCentered(
        canvas,
        weekdays[col],
        wx,
        y + 74,
        color: pal.text3,
        fontSize: 12,
      );
    }

    final cellsTop = y + 92;
    for (var i = 0; i < matrixCells.length; i++) {
      final cell = matrixCells[i];
      final slot = leadingBlanks + i;
      final row = slot ~/ 7;
      final col = slot % 7;
      final cx = gridStartX + col * (heatCellSize + heatGap);
      final cy = cellsTop + row * (heatCellSize + heatGap);
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(cx, cy, heatCellSize, heatCellSize),
        const Radius.circular(8),
      );
      canvas.drawRRect(rrect, Paint()..color = _heatCellColor(cell.level, pal));
      if (cell.level == 1) {
        canvas.drawRRect(
          rrect,
          Paint()
            ..color = pal.accent.withValues(alpha: 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      }
    }

    y += heatCardH + sectionGap;
  }

  // 5. 项目精力分布条
  if (effortCardH > 0) {
    _drawGlassCard(canvas, _padX, y, _cardW, effortCardH, 22, pal);

    _paintTextMidLeft(
      canvas,
      isEn ? 'Project Distribution' : '项目精力分布',
      _padX + 24,
      y + 34,
      color: pal.text1,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    );

    var rowY = y + 68;
    const innerW = _cardW - 48;
    for (final item in effortItems) {
      final proj = item.projectId.isEmpty || item.projectId == '__none'
          ? null
          : projMap[item.projectId];
      final dotColor = proj != null ? projectColorToFlutter(proj.color) : pal.text3;

      canvas.drawCircle(Offset(_padX + 29, rowY), 4.5, Paint()..color = dotColor);
      _paintTextMidLeft(
        canvas,
        item.name.isEmpty ? (isEn ? 'Uncategorized' : '未归类') : item.name,
        _padX + 42,
        rowY,
        color: pal.text2,
        fontSize: 15,
        maxWidth: innerW - 110,
      );
      _paintTextMidRight(
        canvas,
        '${item.count} (${item.share}%)',
        _padX + _cardW - 24,
        rowY,
        color: pal.text3,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        tabular: true,
      );

      final barY = rowY + 14;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(_padX + 24, barY, innerW, 6), const Radius.circular(3)),
        Paint()..color = pal.subtleFill,
      );
      final barFillW = math.max(8.0, (innerW * item.share.clamp(0, 100)) / 100.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(_padX + 24, barY, barFillW, 6),
          const Radius.circular(3),
        ),
        Paint()..color = dotColor,
      );
      rowY += 42;
    }

    y += effortCardH + sectionGap;
  }

  // 6. 已完成待办明细（最多 30 条）
  if (doneCardH > 0) {
    _drawGlassCard(canvas, _padX, y, _cardW, doneCardH, 22, pal);

    _paintTextMidLeft(
      canvas,
      isEn ? 'Completed Tasks' : '已完成待办明细',
      _padX + 24,
      y + 34,
      color: pal.text1,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    );
    _paintTextMidRight(
      canvas,
      isEn ? '${review.personal.doneTasks.length} total' : '共 ${review.personal.doneTasks.length} 项',
      _padX + _cardW - 24,
      y + 34,
      color: pal.green,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      tabular: true,
    );

    final divPaint = Paint()
      ..color = pal.glassBorder
      ..strokeWidth = 1.0;

    var rowY = y + 72;
    for (var idx = 0; idx < doneItems.length; idx++) {
      final task = doneItems[idx];
      if (idx > 0) {
        canvas.drawLine(
          Offset(_padX + 44, rowY - 24),
          Offset(_padX + _cardW - 24, rowY - 24),
          divPaint,
        );
      }

      final pColor = switch (task.prio) {
        1 => pal.red,
        2 => pal.orange,
        3 => pal.accent,
        _ => pal.text3,
      };
      canvas.drawCircle(Offset(_padX + 30, rowY), 4.5, Paint()..color = pColor);

      final proj = task.projectId.isNotEmpty ? projMap[task.projectId] : null;
      final rightReserve = proj != null ? 148.0 : 54.0;
      final titleMaxW = _cardW - 48 - 22 - rightReserve;

      _paintTextMidLeft(
        canvas,
        task.title,
        _padX + 44,
        rowY,
        color: pal.text1,
        fontSize: 16,
        maxWidth: math.max(80.0, titleMaxW),
      );

      // 右侧 P1..P4 徽标 + 可选项目标签
      var rx = _padX + _cardW - 24;
      final prioLabel = 'P${task.prio}';
      final prioTp = _layoutText(
        prioLabel,
        color: pColor,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        tabular: true,
      );
      final prioW = prioTp.width + 14;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rx - prioW, rowY - 11, prioW, 22),
          const Radius.circular(7),
        ),
        Paint()..color = pal.subtleFill,
      );
      prioTp.paint(canvas, Offset(rx - prioW / 2 - prioTp.width / 2, rowY - prioTp.height / 2));
      rx -= prioW + 8;

      if (proj != null) {
        final dotColor = projectColorToFlutter(proj.color);
        final projTp = _layoutText(
          proj.name,
          color: dotColor,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          maxWidth: 88,
        );
        final pW = projTp.width + 16;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(rx - pW, rowY - 11, pW, 22),
            const Radius.circular(11),
          ),
          Paint()..color = dotColor.withValues(alpha: pal.isDark ? 0.20 : 0.14),
        );
        projTp.paint(canvas, Offset(rx - pW / 2 - projTp.width / 2, rowY - projTp.height / 2));
      }

      rowY += 52;
    }

    if (doneOverflow > 0) {
      _paintTextCentered(
        canvas,
        isEn ? '+$doneOverflow more completed tasks' : '还有 $doneOverflow 项已完成待办未全部展开',
        _posterW / 2,
        rowY - 8,
        color: pal.text3,
        fontSize: 13,
      );
    }

    y += doneCardH + sectionGap;
  }

  // 7. 新建待办明细（最多 25 条）
  if (createdCardH > 0) {
    _drawGlassCard(canvas, _padX, y, _cardW, createdCardH, 22, pal);

    _paintTextMidLeft(
      canvas,
      isEn ? 'New Tasks' : '新建待办明细',
      _padX + 24,
      y + 34,
      color: pal.text1,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    );
    _paintTextMidRight(
      canvas,
      isEn
          ? '${review.personal.createdTasks.length} total'
          : '共 ${review.personal.createdTasks.length} 项',
      _padX + _cardW - 24,
      y + 34,
      color: pal.sky,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      tabular: true,
    );

    final divPaint = Paint()
      ..color = pal.glassBorder
      ..strokeWidth = 1.0;

    var rowY = y + 70;
    for (var idx = 0; idx < createdItems.length; idx++) {
      final task = createdItems[idx];
      if (idx > 0) {
        canvas.drawLine(
          Offset(_padX + 24, rowY - 22),
          Offset(_padX + _cardW - 24, rowY - 22),
          divPaint,
        );
      }

      final stKey = task.status.isNotEmpty ? task.status : (task.done ? 'done' : 'todo');
      final (stText, stColor) = switch (stKey) {
        'done' => (isEn ? 'Done' : '已完成', pal.green),
        'doing' => (isEn ? 'Doing' : '进行中', pal.sky),
        'confirm' => (isEn ? 'Confirm' : '待确认', pal.orange),
        _ => (isEn ? 'To Do' : '待办', pal.text3),
      };

      final stTp = _layoutText(
        stText,
        color: stColor,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      );
      final stW = stTp.width + 16;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(_padX + 24, rowY - 11, stW, 22),
          const Radius.circular(11),
        ),
        Paint()..color = stColor.withValues(alpha: pal.isDark ? 0.18 : 0.12),
      );
      stTp.paint(canvas, Offset(_padX + 24 + stW / 2 - stTp.width / 2, rowY - stTp.height / 2));

      final proj = task.projectId.isNotEmpty ? projMap[task.projectId] : null;
      final rightReserve = proj != null ? 116.0 : 0.0;
      final titleX = _padX + 24 + stW + 10;
      final titleMaxW = _padX + _cardW - 24 - rightReserve - titleX;

      _paintTextMidLeft(
        canvas,
        task.title,
        titleX,
        rowY,
        color: stKey == 'done' ? pal.text3 : pal.text1,
        fontSize: 15,
        maxWidth: math.max(80.0, titleMaxW),
      );

      if (proj != null) {
        final dotColor = projectColorToFlutter(proj.color);
        final projTp = _layoutText(
          proj.name,
          color: dotColor,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          maxWidth: 96,
        );
        final pW = projTp.width + 16;
        final px = _padX + _cardW - 24 - pW;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(px, rowY - 11, pW, 22),
            const Radius.circular(11),
          ),
          Paint()..color = dotColor.withValues(alpha: pal.isDark ? 0.20 : 0.14),
        );
        projTp.paint(canvas, Offset(px + pW / 2 - projTp.width / 2, rowY - projTp.height / 2));
      }

      rowY += 46;
    }

    if (createdOverflow > 0) {
      _paintTextCentered(
        canvas,
        isEn ? '+$createdOverflow more new tasks' : '还有 $createdOverflow 项新建待办未全部展开',
        _posterW / 2,
        rowY - 6,
        color: pal.text3,
        fontSize: 13,
      );
    }

    y += createdCardH + sectionGap;
  }

  // 8. 知识库文档记录（最多 20 篇）
  {
    _drawGlassCard(canvas, _padX, y, _cardW, docsCardH, 22, pal);

    _paintTextMidLeft(
      canvas,
      isEn ? 'Docs Updated' : '知识库文档记录',
      _padX + 24,
      y + 34,
      color: pal.text1,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    );
    _paintTextMidRight(
      canvas,
      isEn ? '${review.personal.docs.length} docs' : '共 ${review.personal.docs.length} 篇',
      _padX + _cardW - 24,
      y + 34,
      color: pal.text3,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      tabular: true,
    );

    if (docItems.isEmpty) {
      _paintTextMidLeft(
        canvas,
        isEn ? 'No docs created or updated in this period' : '该时间范围内暂无新增或更新的知识库文档',
        _padX + 24,
        y + 66,
        color: pal.text3,
        fontSize: 14,
        fontWeight: FontWeight.w400,
      );
    } else {
      final divPaint = Paint()
        ..color = pal.glassBorder
        ..strokeWidth = 1.0;
      var rowY = y + 68;
      for (var idx = 0; idx < docItems.length; idx++) {
        if (idx > 0) {
          canvas.drawLine(
            Offset(_padX + 24, rowY - 21),
            Offset(_padX + _cardW - 24, rowY - 21),
            divPaint,
          );
        }
        _paintTextMidLeft(
          canvas,
          _stripMdExt(docItems[idx].relPath),
          _padX + 24,
          rowY,
          color: pal.text1,
          fontSize: 15,
          maxWidth: _cardW - 48,
        );
        rowY += 44;
      }
      if (docOverflow > 0) {
        _paintTextCentered(
          canvas,
          isEn ? '+$docOverflow more docs' : '还有 $docOverflow 篇文档未全部展开',
          _posterW / 2,
          rowY - 6,
          color: pal.text3,
          fontSize: 13,
        );
      }
    }

    y += docsCardH + sectionGap;
  }

  // 9. 底部时间戳水印
  {
    final ts = now ?? DateTime.now();
    String pad2(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${ts.year}/${pad2(ts.month)}/${pad2(ts.day)} ${pad2(ts.hour)}:${pad2(ts.minute)}';
    _paintTextCentered(
      canvas,
      isEn ? 'Anchor · Review Poster  ·  $stamp' : 'Anchor · 锚点复盘长图  ·  $stamp',
      _posterW / 2,
      y + 26,
      color: pal.text3,
      fontSize: 13,
      tabular: true,
    );
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (_posterW * _posterDpr).round(),
    (totalH * _posterDpr).round(),
  );
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw StateError('Failed to encode review poster PNG');
    }
    return byteData.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

/// 生成并保存复盘磨砂长图 PNG 到本机文档/缓存目录。
Future<ReviewPosterExportResult> exportReviewPoster({
  required ReviewSnapshot review,
  required List<Project> projects,
  required List<ReviewPosterHeatCell> heatCells,
  required AnchorTokens tokens,
  required Brightness brightness,
  String lang = 'zh',
}) async {
  final bytes = await renderReviewPosterPng(
    review: review,
    projects: projects,
    heatCells: heatCells,
    tokens: tokens,
    brightness: brightness,
    lang: lang,
  );
  final safeKey = review.period.periodKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '-');
  final fileName = 'anchor-review-$safeKey.png';

  Directory dir;
  try {
    dir = await getApplicationDocumentsDirectory();
  } catch (_) {
    dir = await getTemporaryDirectory();
  }
  final outDir = Directory('${dir.path}${Platform.pathSeparator}posters');
  if (!await outDir.exists()) {
    await outDir.create(recursive: true);
  }
  final outFile = File('${outDir.path}${Platform.pathSeparator}$fileName');
  await outFile.writeAsBytes(bytes, flush: true);

  return ReviewPosterExportResult(
    fileName: fileName,
    filePath: outFile.path,
    bytesLength: bytes.length,
  );
}
