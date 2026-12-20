import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/utils/location.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/form_fields.dart';
import '../cases/case_repository.dart';
import 'case_form_scaffold.dart';

class PropertyFormScreen extends StatelessWidget {
  const PropertyFormScreen(this.caseId, {super.key});
  final String caseId;
  @override
  Widget build(BuildContext context) => CaseLoader(caseId: caseId, title: 'Property information', builder: (c) => _PropertyForm(c));
}

class _PropertyForm extends ConsumerStatefulWidget {
  const _PropertyForm(this.c);
  final WorkingCase c;
  @override
  ConsumerState<_PropertyForm> createState() => _PropertyFormState();
}

class _PropertyFormState extends ConsumerState<_PropertyForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> t;
  String? _type;
  bool _dirty = false, _saving = false, _locating = false;

  static const _keys = ['addressLine1', 'addressLine2', 'locality', 'city', 'district', 'state', 'pincode', 'surveyNumber', 'latitude', 'longitude'];

  @override
  void initState() {
    super.initState();
    final p = widget.c.property;
    t = {for (final k in _keys) k: TextEditingController(text: textFrom(p[k]))..addListener(_markDirty)};
    _type = p['propertyType'];
  }

  void _markDirty() => _dirty ? null : setState(() => _dirty = true);

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      // The assigned point is the administrator's; it is not overwritten from GPS.
      // On-site confirmation is recorded separately on the Property location screen.
      if (t['latitude']!.text.trim().isNotEmpty || t['longitude']!.text.trim().isNotEmpty) {
        if (mounted) showSnack(context, 'Coordinates are already set. Use "Property location" to confirm the location on site; it is stored separately.');
        return;
      }
      final pos = await currentPosition();
      t['latitude']!.text = pos.latitude.toStringAsFixed(6);
      t['longitude']!.text = pos.longitude.toStringAsFixed(6);
    } catch (e) {
      if (mounted) showSnack(context, e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    await ref.read(caseRepositoryProvider).saveSingleton(widget.c, Entity.property, {
      'propertyType': _type,
      for (final k in ['addressLine1', 'addressLine2', 'locality', 'city', 'district', 'state', 'pincode', 'surveyNumber']) k: textOf(t[k]!),
      'latitude': numOf(t['latitude']!),
      'longitude': numOf(t['longitude']!),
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
    final editable = widget.c.editable;
    return UnsavedGuard(
      dirty: _dirty,
      child: Scaffold(
        appBar: AppBar(title: const Text('Property information')),
        bottomNavigationBar: editable ? SaveBar(onSave: _save, saving: _saving) : null,
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!editable) LockedBanner(widget.c.status),
            SectionCard(title: 'Property', child: Column(children: [
              Fields.dropdown('Property type', _type, defs?.propertyTypes ?? const [], (v) => setState(() {
                    _type = v;
                    _dirty = true;
                  }), required: true, enabled: editable),
              Fields.text(t['surveyNumber']!, 'Survey / plot number', maxLength: 100, enabled: editable),
            ])),
            const SizedBox(height: 12),
            SectionCard(title: 'Address', child: Column(children: [
              Fields.text(t['addressLine1']!, 'Address line 1', required: true, enabled: editable),
              Fields.text(t['addressLine2']!, 'Address line 2', enabled: editable),
              Fields.text(t['locality']!, 'Locality / area', maxLength: 100, enabled: editable),
              Fields.text(t['city']!, 'City / town', maxLength: 100, enabled: editable),
              Fields.text(t['district']!, 'District', maxLength: 100, enabled: editable),
              Fields.text(t['state']!, 'State', maxLength: 100, enabled: editable),
              Fields.text(t['pincode']!, 'PIN code', keyboard: TextInputType.number, maxLength: 6, enabled: editable,
                  validator: (v) => RegExp(r'^\d{6}$').hasMatch(v) ? null : 'PIN code must be 6 digits'),
            ])),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Site coordinates',
              trailing: editable
                  ? TextButton.icon(onPressed: _locating ? null : _locate, icon: _locating ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location), label: const Text('Use GPS'))
                  : null,
              child: Row(children: [
                Expanded(child: Fields.number(t['latitude']!, 'Latitude', min: -90, max: 90, decimals: 6, enabled: editable)),
                const SizedBox(width: 12),
                Expanded(child: Fields.number(t['longitude']!, 'Longitude', min: -180, max: 180, decimals: 6, enabled: editable)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
