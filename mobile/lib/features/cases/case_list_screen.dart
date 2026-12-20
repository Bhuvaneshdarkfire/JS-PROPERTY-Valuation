import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import 'case_card.dart';
import 'cases_home_header.dart';
import 'cases_map.dart';

enum CaseSort { newest, corrections, due }

/// Assigned cases with search, status chips, and a filter & sort sheet.
class CaseListScreen extends ConsumerStatefulWidget {
  const CaseListScreen({super.key, this.initialStatus});
  final String? initialStatus;
  @override
  ConsumerState<CaseListScreen> createState() => _CaseListScreenState();
}

class _CaseListScreenState extends ConsumerState<CaseListScreen> {
  final _search = TextEditingController();
  String? _status;
  String? _type;
  String? _caseType;
  DateTimeRange? _range;
  CaseSort _sort = CaseSort.newest;
  String? _company; // finance company name, or 'Unassigned Finance Company'
  bool _groupByCompany = false;
  bool _mapView = false;

  static const _filters = {null: 'All', 'ASSIGNED': 'To Do', 'IN_PROGRESS': 'Working', 'CORRECTION_REQUIRED': 'Fix Needed', 'SUBMITTED': 'Sent', 'APPROVED': 'Approved'};

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
  }

  @override
  void didUpdateWidget(CaseListScreen old) {
    super.didUpdateWidget(old);
    if (old.initialStatus != widget.initialStatus) _status = widget.initialStatus;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static bool _inStatus(WorkingCase c, String? status) {
    if (status == null) return true;
    if (status == 'SUBMITTED') return const ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED'].contains(c.status);
    if (status == 'ASSIGNED') return const ['NEW', 'ASSIGNED'].contains(c.status);
    return c.status == status;
  }

  bool _matches(WorkingCase c) {
    if (!_inStatus(c, _status)) return false;
    if (_type != null && c.property['propertyType'] != _type) return false;
    if (_company != null && c.financeCompanyName != _company) return false;
    if (_caseType != null && c.caseType?.name != _caseType) return false;
    if (_range != null) {
      final a = parseDate(c.snapshot['assignedAt']);
      if (a == null || a.isBefore(_range!.start) || a.isAfter(_range!.end.add(const Duration(days: 1)))) return false;
    }
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    final p = c.property;
    return [
      c.referenceNo,
      c.title,
      c.applicantName,
      c.financeCompany?['name'],
      c.caseType?.name,
      c.snapshot['financeReference'],
      p['addressLine1'],
      p['locality'],
      p['city'],
      p['district'],
      p['pincode'],
      p['ownerName'],
    ].any((v) => v != null && v.toString().toLowerCase().contains(q));
  }

  int _compare(WorkingCase a, WorkingCase b) {
    String assigned(WorkingCase c) => (c.snapshot['assignedAt'] ?? '').toString();
    switch (_sort) {
      case CaseSort.corrections:
        final pa = a.status == 'CORRECTION_REQUIRED' ? 0 : 1, pb = b.status == 'CORRECTION_REQUIRED' ? 0 : 1;
        if (pa != pb) return pa - pb;
      case CaseSort.due:
        final da = parseDate(a.snapshot['dueDate']), db = parseDate(b.snapshot['dueDate']);
        if (da != null || db != null) {
          if (da == null) return 1;
          if (db == null) return -1;
          final cmp = da.compareTo(db);
          if (cmp != 0) return cmp;
        }
      case CaseSort.newest:
        break;
    }
    return assigned(b).compareTo(assigned(a));
  }

  int get _activeFilters =>
      (_type != null ? 1 : 0) + (_caseType != null ? 1 : 0) + (_company != null ? 1 : 0) + (_range != null ? 1 : 0) + (_sort != CaseSort.newest ? 1 : 0) + (_groupByCompany ? 1 : 0);

  Future<void> _openFilters(List<WorkingCase> all) async {
    final types = {
      for (final c in all)
        if (c.property['propertyType'] != null) c.property['propertyType'].toString(),
    }.toList()..sort();
    final companies = {for (final c in all) c.financeCompanyName}.toList()..sort();
    final caseTypes = {
      for (final c in all)
        if (c.caseType != null) c.caseType!.name,
    }.toList()..sort();
    var type = _type;
    var caseType = _caseType;
    var sort = _sort;
    var range = _range;
    var company = _company;
    var group = _groupByCompany;
    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Filter & Sort', style: AppText.headlineMd),
                const SizedBox(height: 16),
                if (caseTypes.isNotEmpty) ...[
                  const Text('Case Type', style: AppText.labelLg),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in [null, ...caseTypes])
                        ChoiceChip(
                          key: ValueKey('filter-case-type-${t ?? 'all'}'),
                          label: Text(t ?? 'All'),
                          selected: caseType == t,
                          showCheckmark: false,
                          labelStyle: TextStyle(fontFamily: AppFonts.body, color: caseType == t ? Colors.white : AppColors.graphite, fontWeight: FontWeight.w600),
                          onSelected: (_) => setSheet(() => caseType = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                const Text('Property Type', style: AppText.labelLg),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in [null, ...types])
                      ChoiceChip(
                        label: Text(t ?? 'All'),
                        selected: type == t,
                        showCheckmark: false,
                        labelStyle: TextStyle(fontFamily: AppFonts.body, color: type == t ? Colors.white : AppColors.graphite, fontWeight: FontWeight.w600),
                        onSelected: (_) => setSheet(() => type = t),
                      ),
                  ],
                ),
                if (companies.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('Bank / Finance Company', style: AppText.labelLg),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in [null, ...companies])
                        ChoiceChip(
                          label: Text(t ?? 'All'),
                          selected: company == t,
                          showCheckmark: false,
                          labelStyle: TextStyle(fontFamily: AppFonts.body, color: company == t ? Colors.white : AppColors.graphite, fontWeight: FontWeight.w600),
                          onSelected: (_) => setSheet(() => company = t),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                const Text('Assigned Date', style: AppText.labelLg),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.date_range, size: 18),
                      label: Text(range == null ? 'Any date' : '${fmtDate(range!.start.toIso8601String())} – ${fmtDate(range!.end.toIso8601String())}'),
                      onPressed: () async {
                        final r = await showDateRangePicker(context: ctx, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)), initialDateRange: range);
                        if (r != null) setSheet(() => range = r);
                      },
                    ),
                    if (range != null) IconButton(tooltip: 'Clear date', icon: const Icon(Icons.close), onPressed: () => setSheet(() => range = null)),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Sort By', style: AppText.labelLg),
                RadioGroup<CaseSort>(
                  groupValue: sort,
                  onChanged: (v) => setSheet(() => sort = v ?? sort),
                  child: const Column(
                    children: [
                      RadioListTile(contentPadding: EdgeInsets.zero, value: CaseSort.newest, title: Text('Newest assigned first')),
                      RadioListTile(contentPadding: EdgeInsets.zero, value: CaseSort.corrections, title: Text('Fix needed first')),
                      RadioListTile(contentPadding: EdgeInsets.zero, value: CaseSort.due, title: Text('Due date (soonest first)')),
                    ],
                  ),
                ),
                SwitchListTile(contentPadding: EdgeInsets.zero, value: group, title: const Text('Group by bank'), onChanged: (v) => setSheet(() => group = v)),
                const Divider(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setSheet(() {
                          type = null;
                          caseType = null;
                          range = null;
                          sort = CaseSort.newest;
                          company = null;
                          group = false;
                        }),
                        child: const Text('Reset Filters'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply Filters')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (apply == true) {
      setState(() {
        _type = type;
        _caseType = caseType;
        _sort = sort;
        _range = range;
        _company = company;
        _groupByCompany = group;
      });
    }
  }

  static const _sortLabels = {CaseSort.newest: 'Newest', CaseSort.corrections: 'Fix needed first', CaseSort.due: 'Due soonest'};

  @override
  Widget build(BuildContext context) {
    final cases = ref.watch(caseListProvider);
    final all = cases.value ?? const <WorkingCase>[];
    return Scaffold(
      body: Column(
        children: [
          const CasesHero(compact: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    style: AppText.bodyLg,
                    decoration: InputDecoration(
                      hintText: 'Search name, bank or ID…',
                      prefixIcon: const Icon(Icons.search),
                      isDense: true,
                      suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.clear), onPressed: () => setState(_search.clear)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Material(
                  color: _activeFilters > 0 ? AppColors.vermilion : AppColors.graphite,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _openFilters(all),
                    child: Tooltip(
                      message: 'Filter & Sort',
                      child: SizedBox(
                        width: 54,
                        height: 52,
                        child: Badge(
                          isLabelVisible: _activeFilters > 0,
                          label: Text('$_activeFilters'),
                          backgroundColor: Colors.white,
                          textColor: AppColors.vermilion,
                          alignment: const AlignmentDirectional(0.5, -0.6),
                          child: const Center(child: Icon(Icons.tune_rounded, color: Colors.white)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: ListView(
              key: const ValueKey('status-tabs'),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              children: [
                for (final e in _filters.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text('${e.value} (${all.where((c) => _inStatus(c, e.key)).length})'),
                      selected: _status == e.key,
                      showCheckmark: false,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      labelStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 15, color: _status == e.key ? Colors.white : AppColors.graphite, fontWeight: FontWeight.w700),
                      onSelected: (_) => setState(() => _status = e.key),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(
              children: [
                Flexible(
                  child: PopupMenuButton<CaseSort>(
                    tooltip: 'Sort',
                    initialValue: _sort,
                    onSelected: (v) => setState(() => _sort = v),
                    itemBuilder: (_) => [for (final e in _sortLabels.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.sort_rounded, size: 20, color: AppColors.charcoal),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text('Sort: ${_sortLabels[_sort]}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.labelLg),
                          ),
                          const Icon(Icons.arrow_drop_down, color: AppColors.charcoal),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SegmentedButton<String>(
                  key: const ValueKey('case-view'),
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.padded),
                  segments: const [
                    ButtonSegment(value: 'list', label: Text('List')),
                    ButtonSegment(value: 'bank', label: Text('Bank')),
                    ButtonSegment(value: 'map', label: Text('Map')),
                  ],
                  selected: {_mapView ? 'map' : _groupByCompany ? 'bank' : 'list'},
                  onSelectionChanged: (v) => setState(() {
                    _mapView = v.first == 'map';
                    if (!_mapView) _groupByCompany = v.first == 'bank';
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => syncNow(context, ref),
              child: cases.when(
                loading: () => const SkeletonList(),
                error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(caseListProvider)),
                data: (all) {
                  final list = all.where(_matches).toList()..sort(_compare);
                  final plain = _status == null && _search.text.trim().isEmpty && _activeFilters == 0;
                  final corrections = all.where((c) => c.status == 'CORRECTION_REQUIRED').toList();
                  final cont = plain ? continueCase(all) : null;
                  final top = <Widget>[
                    if (plain && corrections.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: CorrectionAlert(corrections, onShowAll: () => setState(() => _status = 'CORRECTION_REQUIRED'))),
                    if (cont != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: ContinueStrip(cont)),
                  ];
                  if (_mapView) return CasesMap(list);
                  if (list.isEmpty) {
                    return ListView(
                      children: const [
                        SizedBox(height: 60),
                        EmptyState(icon: Icons.search_off, title: 'No cases found', message: 'Change the filters, or pull down to check for new cases.'),
                      ],
                    );
                  }
                  if (_groupByCompany) {
                    final groups = <String, List<WorkingCase>>{};
                    for (final c in list) {
                      (groups[c.financeCompanyName] ??= []).add(c);
                    }
                    final names = groups.keys.toList()
                      ..sort(
                        (a, b) => a == 'Unassigned Finance Company'
                            ? 1
                            : b == 'Unassigned Finance Company'
                            ? -1
                            : a.compareTo(b),
                      );
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      children: [
                        ...top,
                        for (final n in names) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                            child: Row(
                              children: [
                                const IconCircle(Icons.account_balance_outlined, size: 34),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(n, style: AppText.titleMd, maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                                Pill('${groups[n]!.length}'),
                              ],
                            ),
                          ),
                          for (final c in groups[n]!) Padding(padding: const EdgeInsets.only(bottom: 12), child: CaseCard(c)),
                        ],
                      ],
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      ...top,
                      for (final c in list) Padding(padding: const EdgeInsets.only(bottom: 12), child: CaseCard(c)),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
