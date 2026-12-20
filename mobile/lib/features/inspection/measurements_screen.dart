import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/form_fields.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_repository.dart';

const _sqftPerSqm = 10.763910417;

/// Area from manually entered length × width (same rule as the server).
double? derivedArea(double? l, double? w, String lengthUnit, String areaUnit) {
  if (l == null || w == null) return null;
  var a = l * w;
  final native = lengthUnit == 'FT' ? 'SQFT' : 'SQM';
  if (native != areaUnit) a = native == 'SQM' ? a * _sqftPerSqm : a / _sqftPerSqm;
  return (a * 1000).roundToDouble() / 1000;
}

class MeasurementsScreen extends ConsumerWidget {
  const MeasurementsScreen(this.caseId, {super.key});
  final String caseId;

  static const categories = ['PLOT', 'BUILDING', 'FLOOR', 'ROOM', 'OTHER'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(caseProvider(caseId));
    return Scaffold(
      appBar: AppBar(title: const Text('Measurements')),
      floatingActionButton: async.value?.editable == true
          ? FloatingActionButton.extended(onPressed: () => _edit(context, ref, async.value!), icon: const Icon(Icons.add), label: const Text('Add measurement'), extendedTextStyle: const TextStyle(fontFamily: AppFonts.body, fontSize: 16, fontWeight: FontWeight.w700))
          : null,
      body: async.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorView(e),
        data: (c) {
          if (c == null) return const EmptyState(icon: Icons.search_off, title: 'Case not found');
          if (c.measurements.isEmpty) {
            return const EmptyState(icon: Icons.straighten, title: 'No measurements yet', message: 'Record plot, building, floor and room dimensions as measured on site.');
          }
          final grouped = <String, List<Map<String, dynamic>>>{};
          for (final m in c.measurements) {
            (grouped[m['category'] as String] ??= []).add(m);
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 110), children: [
            if (!c.editable) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Read-only while ${StatusChip.label(c.status).toLowerCase()}', style: const TextStyle(color: AppColors.textMuted))),
            const AlertBanner(icon: Icons.straighten, text: 'Enter exact sizes measured on site — area is worked out from length × width.'),
            const SizedBox(height: 8),
            for (final cat in categories.where(grouped.containsKey)) ...[
              _CategoryHeader(cat, grouped[cat]!),
              for (final m in grouped[cat]!)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    onTap: () => _edit(context, ref, c, m),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: Text(m['label'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.titleMd)),
                        const SizedBox(width: 8),
                        Text(_area(m), style: AppText.titleMd.copyWith(fontFamily: AppFonts.display, fontWeight: FontWeight.w800, color: AppColors.vermilion)),
                      ]),
                      const SizedBox(height: 8),
                      if (m['length'] != null || m['width'] != null)
                        Row(children: [
                          Expanded(child: _DimBox('Length (${unitLabel(m['lengthUnit'] ?? 'FT')})', m['length'])),
                          const Padding(padding: EdgeInsets.fromLTRB(10, 16, 10, 0), child: Text('×', style: TextStyle(fontFamily: AppFonts.display, fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.charcoal))),
                          Expanded(child: _DimBox('Width (${unitLabel(m['lengthUnit'] ?? 'FT')})', m['width'])),
                        ]),
                      if (_extra(m).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_extra(m), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.bodyMd)),
                      if (m['_state'] != 'synced') Padding(padding: const EdgeInsets.only(top: 6), child: Align(alignment: Alignment.centerLeft, child: SyncStateBadge(m['_state']))),
                    ]),
                  ),
                ),
            ],
          ]);
        },
      ),
    );
  }

  /// Height, floor and remarks (length and width are shown in their own boxes).
  static String _extra(Map<String, dynamic> m) => [
        if (m['height'] != null) 'H ${fmtNumber(m['height'])} ${unitLabel(m['lengthUnit'] ?? 'FT')}',
        if (m['floor'] != null) m['floor'],
        if (m['remarks'] != null) m['remarks'],
      ].join(' · ');

  static String _area(Map<String, dynamic> m) {
    final a = toDouble(m['area']) ?? derivedArea(toDouble(m['length']), toDouble(m['width']), m['lengthUnit'] ?? 'FT', m['areaUnit'] ?? 'SQFT');
    return a == null ? '—' : '${fmtNumber(a)} ${unitLabel(m['areaUnit'] ?? 'SQFT')}';
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, WorkingCase c, [Map<String, dynamic>? item]) async {
    await showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _MeasurementSheet(c: c, item: item));
  }
}

class _MeasurementSheet extends ConsumerStatefulWidget {
  const _MeasurementSheet({required this.c, this.item});
  final WorkingCase c;
  final Map<String, dynamic>? item;
  @override
  ConsumerState<_MeasurementSheet> createState() => _MeasurementSheetState();
}

class _MeasurementSheetState extends ConsumerState<_MeasurementSheet> {
  final _form = GlobalKey<FormState>();
  late String _category = widget.item?['category'] ?? 'PLOT';
  late String _lengthUnit = widget.item?['lengthUnit'] ?? 'FT';
  late String _areaUnit = widget.item?['areaUnit'] ?? 'SQFT';
  late bool _manualArea = widget.item != null && widget.item!['area'] != null && (widget.item!['length'] == null || widget.item!['width'] == null);
  late final _label = TextEditingController(text: widget.item?['label']);
  late final _l = TextEditingController(text: textFrom(widget.item?['length']));
  late final _w = TextEditingController(text: textFrom(widget.item?['width']));
  late final _h = TextEditingController(text: textFrom(widget.item?['height']));
  late final _area = TextEditingController(text: textFrom(widget.item?['area']));
  late final _floor = TextEditingController(text: widget.item?['floor']);
  late final _remarks = TextEditingController(text: widget.item?['remarks']);

  bool get _editable => widget.c.editable;

  @override
  void initState() {
    super.initState();
    // Live area preview while typing.
    _l.addListener(() => setState(() {}));
    _w.addListener(() => setState(() {}));
  }

  Map<String, dynamic> _dto() => {
        'category': _category,
        'label': _label.text.trim(),
        'length': numOf(_l),
        'width': numOf(_w),
        'height': numOf(_h),
        'lengthUnit': _lengthUnit,
        'areaUnit': _areaUnit,
        // Area is sent only when entered manually; otherwise the server derives L × W.
        'area': _manualArea ? numOf(_area) : derivedArea(numOf(_l), numOf(_w), _lengthUnit, _areaUnit),
        'floor': textOf(_floor),
        'remarks': textOf(_remarks),
      };

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(caseRepositoryProvider);
    if (widget.item == null) {
      await repo.createItem(widget.c.id, Entity.measurement, _dto());
    } else {
      await repo.updateItem(widget.c.id, Entity.measurement, widget.item!, _dto());
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete measurement?', '"${widget.item!['label']}" will be removed.', ok: 'Delete', destructive: true)) return;
    await ref.read(caseRepositoryProvider).deleteItem(widget.c.id, Entity.measurement, widget.item!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final preview = derivedArea(numOf(_l), numOf(_w), _lengthUnit, _areaUnit);
    final lu = unitLabel(_lengthUnit);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(widget.item == null ? 'New measurement' : 'Measurement', style: AppText.headlineMd)),
              if (widget.item != null && _editable) IconButton(tooltip: 'Delete', onPressed: _delete, icon: const Icon(Icons.delete_outline, color: AppColors.danger)),
            ]),
            const SizedBox(height: 12),
            Fields.dropdown('Category', _category, MeasurementsScreen.categories, (v) => setState(() => _category = v ?? 'PLOT'), required: true, enabled: _editable),
            Fields.text(_label, 'Label (e.g. Plot – front, Hall)', required: true, maxLength: 100, enabled: _editable),
            Row(children: [
              Expanded(child: SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'FT', label: Text('Feet')), ButtonSegment(value: 'M', label: Text('Metres'))],
                selected: {_lengthUnit},
                onSelectionChanged: _editable ? (s) => setState(() {
                      _lengthUnit = s.first;
                      _areaUnit = _lengthUnit == 'FT' ? 'SQFT' : 'SQM';
                    }) : null,
              )),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Fields.number(_l, 'Length', suffixText: lu, max: 1e5, enabled: _editable)),
              const SizedBox(width: 10),
              Expanded(child: Fields.number(_w, 'Width', suffixText: lu, max: 1e5, enabled: _editable)),
              const SizedBox(width: 10),
              Expanded(child: Fields.number(_h, 'Height', suffixText: lu, max: 1e5, enabled: _editable)),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enter area manually'),
              subtitle: const Text('For irregular shapes measured separately'),
              value: _manualArea,
              onChanged: _editable ? (v) => setState(() => _manualArea = v) : null,
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 2,
                child: _manualArea
                    ? Fields.number(_area, 'Area', required: true, max: 1e9, enabled: _editable)
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Area (length × width)', fillColor: AppColors.sandLight),
                          child: Text(preview == null ? 'Enter length and width' : fmtNumber(preview), style: preview == null ? AppText.bodyMd : AppText.titleLg.copyWith(color: AppColors.vermilion, fontWeight: FontWeight.w800)),
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Fields.dropdown('Area unit', _areaUnit, const ['SQFT', 'SQM'], (v) => setState(() => _areaUnit = v ?? 'SQFT'), enabled: _editable)),
            ]),
            Fields.text(_floor, 'Floor (optional)', maxLength: 40, enabled: _editable),
            Fields.text(_remarks, 'Remarks', maxLength: 500, enabled: _editable),
            if (_editable)
              FilledButton(
                onPressed: () {
                  if (!_manualArea && (numOf(_l) == null) != (numOf(_w) == null)) {
                    showSnack(context, 'Enter both length and width, or switch to manual area', error: true);
                    return;
                  }
                  _save();
                },
                child: const Text('Save'),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Category heading with the sum of areas entered in that category (only when all share one unit).
/// Read-only typed dimension, shown as a labelled box (tap the card to edit).
class _DimBox extends StatelessWidget {
  const _DimBox(this.label, this.value);
  final String label;
  final Object? value;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: AppText.labelMd.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.surfaceLow, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.hairline)),
          child: Text(value == null ? '—' : fmtNumber(value), style: const TextStyle(fontFamily: AppFonts.display, fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.graphite, fontFeatures: [FontFeature.tabularFigures()])),
        ),
      ]);
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader(this.cat, this.items);
  final String cat;
  final List<Map<String, dynamic>> items;
  @override
  Widget build(BuildContext context) {
    final units = {for (final m in items) m['areaUnit'] ?? 'SQFT'};
    final areas = [for (final m in items) toDouble(m['area']) ?? derivedArea(toDouble(m['length']), toDouble(m['width']), m['lengthUnit'] ?? 'FT', m['areaUnit'] ?? 'SQFT')];
    final total = units.length == 1 && items.length > 1 && areas.every((a) => a != null) ? areas.fold<double>(0, (t, a) => t + a!) : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      child: Row(children: [
        Expanded(child: Text(humanize(cat), style: AppText.titleLg)),
        if (total != null) Pill('Total ${fmtNumber(total)} ${unitLabel(units.first)}', bg: AppColors.graphite, fg: Colors.white),
      ]),
    );
  }
}
