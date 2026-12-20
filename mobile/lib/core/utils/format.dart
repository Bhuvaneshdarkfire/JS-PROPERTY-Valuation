import 'package:intl/intl.dart';

final _date = DateFormat('d MMM yyyy');
final _dateTime = DateFormat('d MMM yyyy, h:mm a');
final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

DateTime? parseDate(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
String fmtDate(Object? v) => parseDate(v) == null ? '—' : _date.format(parseDate(v)!);
String fmtDateTime(Object? v) => parseDate(v) == null ? '—' : _dateTime.format(parseDate(v)!);

/// Server decimals arrive as strings; local edits as numbers.
double? toDouble(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse(v.toString()));
String fmtNumber(Object? v, {int maxDecimals = 3}) {
  final d = toDouble(v);
  if (d == null) return '—';
  final out = NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: d == d.roundToDouble() ? 0 : maxDecimals).format(d);
  // Trim trailing zeros only in the fractional part (never "2,400" → "2,4").
  return out.contains('.') ? out.replaceFirst(RegExp(r'\.?0+$'), '') : out;
}

String fmtMoney(Object? v) => toDouble(v) == null ? '—' : _inr.format(toDouble(v));

String unitLabel(Object? u) => switch (u) { 'FT' => 'ft', 'M' => 'm', 'SQFT' => 'sq ft', 'SQM' => 'sq m', _ => u?.toString() ?? '' };

String humanize(String s) => s.isEmpty ? s : s.toLowerCase().split('_').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

String fmtBytes(int b) => b < 1024 ? '$b B' : b < 1048576 ? '${(b / 1024).toStringAsFixed(0)} KB' : '${(b / 1048576).toStringAsFixed(1)} MB';

/// "just now", "12 mins ago", "3 hrs ago", "2 days ago"; older dates as a date.
String timeAgo(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min${d.inMinutes == 1 ? '' : 's'} ago';
  if (d.inHours < 24) return '${d.inHours} hr${d.inHours == 1 ? '' : 's'} ago';
  if (d.inDays < 7) return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  return _date.format(t);
}
