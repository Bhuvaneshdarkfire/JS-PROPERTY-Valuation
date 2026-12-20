import '../../core/db/working_case.dart';

/// Work counts computed from the cases saved on this phone (no server totals,
/// nothing estimated). Shared by the Dashboard and Profile screens.
class CaseStats {
  CaseStats(this.cases, DateTime now) : _month = DateTime(now.year, now.month);
  final List<WorkingCase> cases;
  final DateTime _month;

  static const sentStatuses = ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED'];

  int count(bool Function(WorkingCase c) test) => cases.where(test).length;
  int get total => cases.length;
  int get toDo => count((c) => c.status == 'ASSIGNED' || c.status == 'NEW');
  int get working => count((c) => c.status == 'IN_PROGRESS');
  int get fixNeeded => count((c) => c.status == 'CORRECTION_REQUIRED');
  int get sent => count((c) => sentStatuses.contains(c.status));
  int get approved => count((c) => c.status == 'APPROVED');

  bool _thisMonth(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    return d != null && !d.isBefore(_month);
  }

  /// Sent to the office this month (still with the office, or already approved).
  int get sentThisMonth => count((c) => (sentStatuses.contains(c.status) || c.status == 'APPROVED') && _thisMonth(c.snapshot['submittedAt']));
  int get approvedThisMonth => count((c) => c.status == 'APPROVED' && _thisMonth(c.snapshot['approvedAt']));
  int get assignedThisMonth => count((c) => _thisMonth(c.snapshot['assignedAt']));

  /// Cases grouped by case type (Normal, Stage, …), largest first.
  List<TypeCount> byType() {
    final m = <String, TypeCount>{};
    for (final c in cases) {
      final t = c.caseType;
      final k = t?.id ?? '';
      final e = m[k] ??= TypeCount(t?.name ?? 'No case type', t?.colorValue ?? 0xFF8A8D91);
      e.total++;
      if (sentStatuses.contains(c.status) || c.status == 'APPROVED') e.done++;
      if (_thisMonth(c.snapshot['submittedAt']) && (sentStatuses.contains(c.status) || c.status == 'APPROVED')) e.doneThisMonth++;
    }
    return m.values.toList()..sort((a, b) => b.total.compareTo(a.total));
  }

  /// Cases grouped by bank / finance company, largest first.
  List<MapEntry<String, int>> byBank() {
    final m = <String, int>{};
    for (final c in cases) {
      m[c.financeCompanyName] = (m[c.financeCompanyName] ?? 0) + 1;
    }
    return m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

class TypeCount {
  TypeCount(this.name, this.color);
  final String name;
  final int color;
  int total = 0, done = 0, doneThisMonth = 0;
}
