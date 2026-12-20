import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/db/working_case.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/form_fields.dart';
import '../cases/case_repository.dart';
import 'case_form_scaffold.dart';

/// Valuation figures and remarks. Every value is entered by the engineer —
/// the app never calculates or suggests valuation amounts.
class ValuationFormScreen extends StatelessWidget {
  const ValuationFormScreen(this.caseId, {super.key});
  final String caseId;
  @override
  Widget build(BuildContext context) => CaseLoader(caseId: caseId, title: 'Valuation details', builder: (c) => _ValuationForm(c));
}

class _ValuationForm extends ConsumerStatefulWidget {
  const _ValuationForm(this.c);
  final WorkingCase c;
  @override
  ConsumerState<_ValuationForm> createState() => _ValuationFormState();
}

class _ValuationFormState extends ConsumerState<_ValuationForm> {
  final _form = GlobalKey<FormState>();
  static const _money = ['landRate', 'landValue', 'buildingRate', 'buildingValue', 'marketValue', 'guidelineValue', 'realizableValue', 'distressValue'];
  late final Map<String, TextEditingController> t;
  late String _landUnit, _buildingUnit;
  bool _dirty = false, _saving = false;

  @override
  void initState() {
    super.initState();
    final v = widget.c.valuation;
    t = {
      for (final k in [..._money, 'landArea', 'buildingArea', 'depreciationPct', 'remarks']) k: TextEditingController(text: textFrom(v[k]))..addListener(() => _dirty ? null : setState(() => _dirty = true)),
    };
    _landUnit = v['landAreaUnit'] ?? 'SQFT';
    _buildingUnit = v['buildingAreaUnit'] ?? 'SQFT';
  }

  Widget _m(String k, String label) => Fields.number(t[k]!, label, decimals: 2, max: 1e13, enabled: widget.c.editable);

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    await ref.read(caseRepositoryProvider).saveSingleton(widget.c, Entity.valuation, {
      for (final k in _money) k: numOf(t[k]!),
      'landArea': numOf(t['landArea']!),
      'landAreaUnit': numOf(t['landArea']!) == null ? null : _landUnit,
      'buildingArea': numOf(t['buildingArea']!),
      'buildingAreaUnit': numOf(t['buildingArea']!) == null ? null : _buildingUnit,
      'depreciationPct': numOf(t['depreciationPct']!),
      'remarks': textOf(t['remarks']!),
    });
    if (!mounted) return;
    setState(() => _dirty = _saving = false);
    showSnack(context, 'Saved on phone ✓');
    context.pop();
  }

  Widget _area(String k, String label, String unit, ValueChanged<String> setUnit) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 2, child: Fields.number(t[k]!, label, max: 1e9, enabled: widget.c.editable)),
        const SizedBox(width: 12),
        Expanded(child: Fields.dropdown('Unit', unit, const ['SQFT', 'SQM'], (v) => setState(() {
              setUnit(v ?? 'SQFT');
              _dirty = true;
            }), enabled: widget.c.editable)),
      ]);

  @override
  Widget build(BuildContext context) {
    final ed = widget.c.editable;
    return UnsavedGuard(
      dirty: _dirty,
      child: Scaffold(
        appBar: AppBar(title: const Text('Valuation details')),
        bottomNavigationBar: ed ? SaveBar(onSave: _save, saving: _saving) : null,
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!ed) LockedBanner(widget.c.status),
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(color: AppColors.tealLight, borderRadius: BorderRadius.circular(10)),
              child: const Text('Enter figures exactly as assessed. The app does not calculate or suggest valuation amounts. Amounts in ₹.', style: TextStyle(color: AppColors.teal)),
            ),
            SectionCard(title: 'Land', child: Column(children: [
              _area('landArea', 'Land area', _landUnit, (u) => _landUnit = u),
              _m('landRate', 'Land rate (₹ per unit area)'),
              _m('landValue', 'Land value (₹)'),
            ])),
            const SizedBox(height: 12),
            SectionCard(title: 'Building', child: Column(children: [
              _area('buildingArea', 'Built-up area', _buildingUnit, (u) => _buildingUnit = u),
              _m('buildingRate', 'Construction rate (₹ per unit area)'),
              Fields.number(t['depreciationPct']!, 'Depreciation (%)', max: 100, decimals: 2, enabled: ed),
              _m('buildingValue', 'Building value (₹)'),
            ])),
            const SizedBox(height: 12),
            SectionCard(title: 'Values', child: Column(children: [
              _m('marketValue', 'Fair market value (₹)'),
              _m('guidelineValue', 'Guideline value (₹)'),
              _m('realizableValue', 'Realizable value (₹)'),
              _m('distressValue', 'Distress / forced sale value (₹)'),
            ])),
            const SizedBox(height: 12),
            SectionCard(title: 'Valuation remarks', child: Fields.text(t['remarks']!, 'Remarks', maxLines: 6, maxLength: 5000, enabled: ed)),
          ]),
        ),
      ),
    );
  }
}
