import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/utils/location.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/form_fields.dart';
import '../cases/case_repository.dart';
import 'case_form_scaffold.dart';

class SiteInspectionScreen extends StatelessWidget {
  const SiteInspectionScreen(this.caseId, {super.key});
  final String caseId;
  @override
  Widget build(BuildContext context) => CaseLoader(caseId: caseId, title: 'Site inspection', builder: (c) => _InspectionForm(c));
}

class _InspectionForm extends ConsumerStatefulWidget {
  const _InspectionForm(this.c);
  final WorkingCase c;
  @override
  ConsumerState<_InspectionForm> createState() => _InspectionFormState();
}

class _InspectionFormState extends ConsumerState<_InspectionForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> t;
  DateTime? _inspectedAt;
  String? _construction, _condition, _road, _roadUnit, _stage;
  late Set<String> _amenities;
  late List<Map<String, dynamic>> _floors;
  bool _dirty = false, _saving = false, _locating = false;

  @override
  void initState() {
    super.initState();
    final i = widget.c.inspection;
    t = {
      for (final k in ['siteLatitude', 'siteLongitude', 'buildingAgeYears', 'numberOfFloors', 'roadWidth', 'surroundings', 'observations', 'stageProgress'])
        k: TextEditingController(text: textFrom(i[k]))..addListener(_markDirty),
    };
    _inspectedAt = parseDate(i['inspectedAt']);
    _construction = i['constructionType'];
    _condition = i['buildingCondition'];
    _stage = i['constructionStage'] as String?;
    _road = i['roadAccess'];
    _roadUnit = i['roadWidthUnit'] ?? 'FT';
    _amenities = {...List<String>.from(i['amenities'] as List? ?? const [])};
    _floors = [for (final f in (i['floorDetails'] as List? ?? const [])) Map<String, dynamic>.from(f)];
  }

  void _markDirty() => _dirty ? null : setState(() => _dirty = true);
  void _set(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      final pos = await currentPosition();
      t['siteLatitude']!.text = pos.latitude.toStringAsFixed(6);
      t['siteLongitude']!.text = pos.longitude.toStringAsFixed(6);
    } catch (e) {
      if (mounted) showSnack(context, e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, firstDate: now.subtract(const Duration(days: 365)), lastDate: now, initialDate: _inspectedAt ?? now);
    if (d == null || !mounted) return;
    final tm = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_inspectedAt ?? now));
    _set(() => _inspectedAt = DateTime(d.year, d.month, d.day, tm?.hour ?? now.hour, tm?.minute ?? now.minute));
  }

  Future<void> _editFloor([int? index]) async {
    final defs = ref.read(formDefsProvider).value;
    final res = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FloorSheet(initial: index == null ? null : _floors[index], names: defs?.floorNames ?? const [], uses: defs?.floorUses ?? const []),
    );
    if (res != null) _set(() => index == null ? _floors.add(res) : _floors[index] = res);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_inspectedAt == null) {
      showSnack(context, 'Set the inspection date and time', error: true);
      return;
    }
    setState(() => _saving = true);
    await ref.read(caseRepositoryProvider).saveSingleton(widget.c, Entity.inspection, {
      'inspectedAt': _inspectedAt!.toUtc().toIso8601String(),
      'siteLatitude': numOf(t['siteLatitude']!),
      'siteLongitude': numOf(t['siteLongitude']!),
      'constructionType': _construction,
      'buildingCondition': _condition,
      'buildingAgeYears': intOf(t['buildingAgeYears']!),
      'numberOfFloors': intOf(t['numberOfFloors']!),
      'floorDetails': _floors,
      'roadAccess': _road,
      'roadWidth': numOf(t['roadWidth']!),
      'roadWidthUnit': numOf(t['roadWidth']!) == null ? null : _roadUnit,
      'surroundings': textOf(t['surroundings']!),
      'amenities': _amenities.toList(),
      'observations': textOf(t['observations']!),
      // Stage fields are sent only for types that track stages, so a type change never erases a recorded stage.
      if (widget.c.caseType?.tracksStages ?? false) ...{
        'constructionStage': _stage,
        'stageProgress': _stage == null ? null : intOf(t['stageProgress']!),
      },
      'clientUpdatedAt': DateTime.now().toUtc().toIso8601String(),
    });
    if (!mounted) return;
    setState(() => _dirty = _saving = false);
    showSnack(context, 'Saved on phone ✓');
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final defs = ref.watch(formDefsProvider).value;
    final ed = widget.c.editable;
    return UnsavedGuard(
      dirty: _dirty,
      child: Scaffold(
        appBar: AppBar(title: const Text('Site inspection')),
        bottomNavigationBar: ed ? SaveBar(onSave: _save, saving: _saving) : null,
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!ed) LockedBanner(widget.c.status),
            SectionCard(
              title: 'Visit',
              child: Column(children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const IconCircle(Icons.event_available, size: 44),
                  title: Text(_inspectedAt == null ? 'Inspection date & time *' : fmtDateTime(_inspectedAt!.toIso8601String())),
                  trailing: ed ? TextButton(onPressed: _pickDateTime, child: Text(_inspectedAt == null ? 'Set' : 'Change')) : null,
                ),
                if (ed && _inspectedAt == null) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => _set(() => _inspectedAt = DateTime.now()), child: const Text('Use now'))),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: Fields.number(t['siteLatitude']!, 'Site latitude', min: -90, max: 90, decimals: 6, enabled: ed)),
                  const SizedBox(width: 12),
                  Expanded(child: Fields.number(t['siteLongitude']!, 'Site longitude', min: -180, max: 180, decimals: 6, enabled: ed)),
                ]),
                if (ed)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(onPressed: _locating ? null : _locate, icon: const Icon(Icons.my_location), label: Text(_locating ? 'Finding location…' : 'Use my GPS location')),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(title: 'Building', child: Column(children: [
              Fields.dropdown('Construction type', _construction, defs?.constructionTypes ?? const [], (v) => _set(() => _construction = v), enabled: ed),
              Fields.dropdown('Building condition', _condition, defs?.buildingConditions ?? const [], (v) => _set(() => _condition = v), required: true, enabled: ed),
              Row(children: [
                Expanded(child: Fields.number(t['buildingAgeYears']!, 'Age (years)', max: 300, decimals: 0, enabled: ed)),
                const SizedBox(width: 12),
                Expanded(child: Fields.number(t['numberOfFloors']!, 'No. of floors', max: 200, decimals: 0, enabled: ed)),
              ]),
            ])),
            if (widget.c.caseType?.tracksStages ?? false) ...[
              const SizedBox(height: 12),
              SectionCard(
                key: const ValueKey('stage-section'),
                title: 'Building stage',
                child: _StagePicker(
                  typeName: widget.c.caseType!.name,
                  // A stage recorded before the administrator edited the list stays selectable.
                  stages: [...widget.c.caseType!.stages, if (_stage != null && !widget.c.caseType!.stages.contains(_stage)) _stage!],
                  required: widget.c.caseType!.requireStage,
                  value: _stage,
                  progress: t['stageProgress']!,
                  enabled: ed,
                  onChanged: (v) => _set(() => _stage = v),
                ),
              ),
            ],
            const SizedBox(height: 12),
            SectionCard(
              title: 'Floor details',
              trailing: ed ? TextButton.icon(onPressed: () => _editFloor(), icon: const Icon(Icons.add), label: const Text('Add floor')) : null,
              child: _floors.isEmpty
                  ? const Text('Add each floor with its use and built-up area.', style: TextStyle(color: AppColors.textMuted))
                  : Column(children: [
                      for (var i = 0; i < _floors.length; i++)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const IconCircle(Icons.layers_outlined, size: 40),
                          title: Text('${_floors[i]['floor']}${_floors[i]['use'] != null ? ' · ${_floors[i]['use']}' : ''}'),
                          subtitle: Text(_floors[i]['area'] == null ? 'Area not entered' : '${fmtNumber(_floors[i]['area'])} ${unitLabel(_floors[i]['areaUnit'])}'),
                          onTap: ed ? () => _editFloor(i) : null,
                          trailing: ed ? IconButton(tooltip: 'Remove floor', icon: const Icon(Icons.delete_outline), onPressed: () => _set(() => _floors.removeAt(i))) : null,
                        ),
                    ]),
            ),
            const SizedBox(height: 12),
            SectionCard(title: 'Access & surroundings', child: Column(children: [
              Fields.dropdown('Road access', _road, defs?.roadAccessTypes ?? const [], (v) => _set(() => _road = v), enabled: ed),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 2, child: Fields.number(t['roadWidth']!, 'Road width', max: 1000, decimals: 2, enabled: ed)),
                const SizedBox(width: 12),
                Expanded(child: Fields.dropdown('Unit', _roadUnit, const ['FT', 'M'], (v) => _set(() => _roadUnit = v), enabled: ed)),
              ]),
              Fields.text(t['surroundings']!, 'Surrounding properties', maxLines: 3, maxLength: 2000, enabled: ed),
            ])),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Amenities',
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final a in defs?.amenities ?? const <String>[])
                  FilterChip(
                    label: Text(a),
                    selected: _amenities.contains(a),
                    selectedColor: AppColors.vermilionTint,
                    checkmarkColor: AppColors.vermilion,
                    onSelected: ed ? (s) => _set(() => s ? _amenities.add(a) : _amenities.remove(a)) : null,
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(title: 'Engineer observations', child: Fields.text(t['observations']!, 'Observations', maxLines: 6, maxLength: 5000, enabled: ed)),
          ]),
        ),
      ),
    );
  }
}

class _FloorSheet extends StatefulWidget {
  const _FloorSheet({this.initial, required this.names, required this.uses});
  final Map<String, dynamic>? initial;
  final List<String> names, uses;
  @override
  State<_FloorSheet> createState() => _FloorSheetState();
}

class _FloorSheetState extends State<_FloorSheet> {
  final _form = GlobalKey<FormState>();
  late String? _floor = widget.initial?['floor'], _use = widget.initial?['use'];
  late String _unit = widget.initial?['areaUnit'] ?? 'SQFT';
  late final _area = TextEditingController(text: textFrom(widget.initial?['area']));
  late final _construction = TextEditingController(text: widget.initial?['construction']);
  late final _remarks = TextEditingController(text: widget.initial?['remarks']);

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Floor', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 16),
              Fields.dropdown('Floor', _floor, widget.names, (v) => setState(() => _floor = v), required: true),
              Fields.dropdown('Use', _use, widget.uses, (v) => setState(() => _use = v)),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 2, child: Fields.number(_area, 'Built-up area', max: 1e7)),
                const SizedBox(width: 12),
                Expanded(child: Fields.dropdown('Unit', _unit, const ['SQFT', 'SQM'], (v) => setState(() => _unit = v ?? 'SQFT'))),
              ]),
              Fields.text(_construction, 'Construction (e.g. RCC roof)', maxLength: 60),
              Fields.text(_remarks, 'Remarks', maxLength: 300),
              FilledButton(
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(context, {
                    'floor': _floor,
                    'use': ?_use,
                    if (numOf(_area) != null) ...{'area': numOf(_area), 'areaUnit': _unit},
                    'construction': ?textOf(_construction),
                    'remarks': ?textOf(_remarks),
                  });
                },
                child: const Text('Done'),
              ),
            ]),
          ),
        ),
      );
}

/// Tap-to-pick tiles for the construction stage (stages come from the admin's
/// case type, in order), plus the engineer's own completion estimate.
class _StagePicker extends StatelessWidget {
  const _StagePicker({required this.typeName, required this.stages, required this.required, required this.value, required this.progress, required this.enabled, required this.onChanged});
  final String typeName;
  final List<String> stages;
  final bool required, enabled;
  final String? value;
  final TextEditingController progress;
  final ValueChanged<String?> onChanged;

  void _bump(int by) {
    final v = ((int.tryParse(progress.text) ?? 0) + by).clamp(0, 100);
    progress.text = '$v';
  }

  @override
  Widget build(BuildContext context) {
    final selected = value == null ? -1 : stages.indexOf(value!);
    return FormField<String>(
      initialValue: value,
      validator: (_) => required && value == null ? 'Pick the stage reached on site' : null,
      builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$typeName: tap the stage reached on site.${required ? ' Required before submission.' : ''}', style: AppText.bodyMd),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth < 340 ? 2 : 3;
          final w = (box.maxWidth - 10 * (cols - 1)) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (var i = 0; i < stages.length; i++)
              SizedBox(
                width: w,
                child: _StageTile(
                  number: i + 1,
                  label: stages[i],
                  selected: i == selected,
                  passed: selected >= 0 && i < selected,
                  onTap: enabled
                      ? () {
                          onChanged(i == selected ? null : stages[i]);
                          field.didChange(i == selected ? null : stages[i]);
                        }
                      : null,
                ),
              ),
          ]);
        }),
        if (field.hasError) Padding(padding: const EdgeInsets.only(top: 8), child: Text(field.errorText!, style: const TextStyle(color: AppColors.danger, fontSize: 13))),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: progress,
          builder: (context, _) {
            final pct = (int.tryParse(progress.text) ?? 0).clamp(0, 100);
            final on = enabled && value != null;
            return Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
              decoration: BoxDecoration(color: AppColors.surfaceLow, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.hairline)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(progress.text.isEmpty ? '—' : '$pct%', style: AppText.statNumber.copyWith(color: on ? AppColors.vermilion : AppColors.charcoal)),
                  const SizedBox(width: 8),
                  const Padding(padding: EdgeInsets.only(bottom: 4), child: Text('Complete', style: AppText.titleMd)),
                ]),
                Slider(value: pct.toDouble(), max: 100, divisions: 20, label: '$pct%', onChanged: on ? (v) => progress.text = '${v.round()}' : null),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _RoundBtn(icon: Icons.remove, tooltip: 'Less', onTap: on ? () => _bump(-5) : null),
                  const SizedBox(width: 10),
                  Expanded(child: Fields.number(progress, 'Stage completion (%)', max: 100, decimals: 0, enabled: on)),
                  const SizedBox(width: 10),
                  _RoundBtn(icon: Icons.add, tooltip: 'More', onTap: on ? () => _bump(5) : null),
                ]),
                const Text('Your own estimate of how far this stage is complete.', style: TextStyle(color: AppColors.charcoal, fontSize: 13)),
                const SizedBox(height: 8),
              ]),
            );
          },
        ),
      ]),
    );
  }
}

class _StageTile extends StatelessWidget {
  const _StageTile({required this.number, required this.label, required this.selected, required this.passed, this.onTap});
  final int number;
  final String label;
  final bool selected, passed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? AppColors.vermilionTint : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: selected ? AppColors.vermilion : AppColors.hairline, width: selected ? 2.5 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 96),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(stageIcon(label), size: 26, color: selected ? AppColors.vermilion : passed ? AppColors.success : AppColors.charcoal),
                    const Spacer(),
                    if (selected)
                      const Icon(Icons.check_circle, color: AppColors.vermilion, size: 22)
                    else if (passed)
                      const Icon(Icons.check_circle_outline, color: AppColors.success, size: 20)
                    else
                      Text('$number', style: AppText.labelMd),
                  ]),
                  const SizedBox(height: 8),
                  Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.labelLg.copyWith(color: selected ? AppColors.onVermilionTint : AppColors.graphite)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({required this.icon, required this.tooltip, this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => IconButton.filled(
        tooltip: tooltip,
        onPressed: onTap,
        style: IconButton.styleFrom(backgroundColor: AppColors.graphite, foregroundColor: Colors.white, disabledBackgroundColor: AppColors.sand, minimumSize: const Size(52, 52)),
        icon: Icon(icon, size: 26),
      );
}

/// Picture for a construction stage, matched on common words in the admin's stage name.
IconData stageIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('found') || n.contains('footing')) return Icons.foundation;
  if (n.contains('base') || n.contains('plinth')) return Icons.layers_outlined;
  if (n.contains('wall') || n.contains('brick') || n.contains('mason')) return Icons.view_module_outlined;
  if (n.contains('roof') || n.contains('slab') || n.contains('lintel')) return Icons.roofing;
  if (n.contains('plaster') || n.contains('paint')) return Icons.format_paint_outlined;
  if (n.contains('finish') || n.contains('complete')) return Icons.verified_outlined;
  return Icons.apartment_rounded;
}
