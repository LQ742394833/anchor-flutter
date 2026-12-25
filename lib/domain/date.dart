/// Pure local-calendar date utilities aligned with `anchor-pwa/src/domain/date.ts`.
String formatDate(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

String todayStr([DateTime? now]) => formatDate(now ?? DateTime.now());

final RegExp _ymdRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

DateTime? parseLocalDate(String ymd) {
  final m = _ymdRe.firstMatch(ymd.trim());
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final dt = DateTime(y, mo, d);
  if (dt.year != y || dt.month != mo || dt.day != d) return null;
  return dt;
}

int dayDiff(String fromYmd, String toYmd) {
  final a = parseLocalDate(fromYmd);
  final b = parseLocalDate(toYmd);
  if (a == null || b == null) return 0;
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcB.difference(utcA).inDays;
}

String shiftDate(String ymd, int days) {
  final d = parseLocalDate(ymd);
  if (d == null) return ymd;
  return formatDate(DateTime(d.year, d.month, d.day + days));
}

String shiftMonth(String ymd, int deltaMonths) {
  final d = parseLocalDate(ymd);
  if (d == null) return ymd;
  final target = DateTime(d.year, d.month + deltaMonths, 1);
  final lastDay = DateTime(target.year, target.month + 1, 0).day;
  final clampedDay = d.day > lastDay ? lastDay : d.day;
  return formatDate(DateTime(target.year, target.month, clampedDay));
}

String shiftYear(String ymd, int deltaYears) => shiftMonth(ymd, deltaYears * 12);

/// Returns Monday of the ISO week containing [ymd].
String weekStart(String ymd) {
  final d = parseLocalDate(ymd);
  if (d == null) return ymd;
  final delta = d.weekday - DateTime.monday;
  return formatDate(DateTime(d.year, d.month, d.day - delta));
}

/// Returns ISO 8601 week key `YYYY-Www` (e.g. `2026-W52`).
String isoWeekKey(String ymd) {
  final d = parseLocalDate(ymd);
  if (d == null) return '';
  final utc = DateTime.utc(d.year, d.month, d.day);
  final thursday = utc.add(Duration(days: DateTime.thursday - utc.weekday));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  final weekNo = ((thursday.difference(jan1).inDays) ~/ 7) + 1;
  return '${thursday.year}-W${weekNo.toString().padLeft(2, '0')}';
}

String weekdayLabel(String ymd, {String lang = 'zh'}) {
  final d = parseLocalDate(ymd);
  if (d == null) return '';
  const zh = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final idx = d.weekday - 1;
  return lang == 'en' ? en[idx] : zh[idx];
}
