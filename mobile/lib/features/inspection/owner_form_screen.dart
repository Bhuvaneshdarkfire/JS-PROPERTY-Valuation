import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/form_fields.dart';
import '../cases/case_repository.dart';
import 'case_form_scaffold.dart';

class OwnerFormScreen extends StatelessWidget {
  const OwnerFormScreen(this.caseId, {super.key});
  final String caseId;
  @override
  Widget build(BuildContext context) => CaseLoader(caseId: caseId, title: 'Owner & documents', builder: (c) => _OwnerForm(c));
}

class _OwnerForm extends ConsumerStatefulWidget {
  const _OwnerForm(this.c);
  final WorkingCase c;
  @override
  ConsumerState<_OwnerForm> createState() => _OwnerFormState();
}

class _OwnerFormState extends ConsumerState<_OwnerForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _phone, _email, _address;
  String? _ownership;
  late List<Map<String, dynamic>> _docs;
  bool _dirty = false, _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.c.property;
    TextEditingController ctl(String k) => TextEditingController(text: textFrom(p[k]))..addListener(() => _dirty ? null : setState(() => _dirty = true));
    _name = ctl('ownerName');
    _phone = ctl('ownerPhone');
    _email = ctl('ownerEmail');
    _address = ctl('ownerAddress');
    _ownership = p['ownershipType'];
    _docs = [for (final d in (p['documentRefs'] as List? ?? const [])) Map<String, dynamic>.from(d)];
  }

  Future<void> _editDoc([int? index]) async {
    final defs = ref.read(formDefsProvider).value;
    final res = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DocRefSheet(initial: index == null ? null : _docs[index], types: defs?.documentTypes ?? const []),
    );
    if (res == null) return;
    setState(() {
      if (index == null) {
        _docs.add(res);
      } else {
        _docs[index] = res;
      }
      _dirty = true;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    await ref.read(caseRepositoryProvider).saveSingleton(widget.c, Entity.property, {
      'ownerName': textOf(_name),
      'ownerPhone': textOf(_phone),
      'ownerEmail': textOf(_email),
      'ownerAddress': textOf(_address),
      'ownershipType': _ownership,
      'documentRefs': _docs,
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
        appBar: AppBar(title: const Text('Owner & documents')),
        bottomNavigationBar: editable ? SaveBar(onSave: _save, saving: _saving) : null,
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!editable) LockedBanner(widget.c.status),
            SectionCard(title: 'Owner', child: Column(children: [
              Fields.text(_name, 'Owner name', required: true, maxLength: 150, caps: TextCapitalization.words, enabled: editable),
              Fields.text(_phone, 'Phone', keyboard: TextInputType.phone, maxLength: 15, enabled: editable,
                  validator: (v) => RegExp(r'^\+?[0-9 -]{7,15}$').hasMatch(v) ? null : 'Enter a valid phone number'),
              Fields.text(_email, 'Email', keyboard: TextInputType.emailAddress, caps: TextCapitalization.none, maxLength: 254, enabled: editable,
                  validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v) ? null : 'Enter a valid email'),
              Fields.text(_address, 'Owner address', maxLines: 3, maxLength: 300, enabled: editable),
              Fields.dropdown('Ownership type', _ownership, defs?.ownershipTypes ?? const [], (v) => setState(() {
                    _ownership = v;
                    _dirty = true;
                  }), enabled: editable),
            ])),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Document references',
              trailing: editable ? TextButton.icon(onPressed: () => _editDoc(), icon: const Icon(Icons.add), label: const Text('Add')) : null,
              child: _docs.isEmpty
                  ? const Text('Record sale deed, patta, EC, approved plan and other reference numbers.', style: TextStyle(color: AppColors.textMuted))
                  : Column(children: [
                      for (var i = 0; i < _docs.length; i++)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.article_outlined),
                          title: Text('${_docs[i]['type']} — ${_docs[i]['number']}'),
                          subtitle: Text([if (_docs[i]['date'] != null) fmtDate(_docs[i]['date']), if (_docs[i]['issuedBy'] != null) _docs[i]['issuedBy']].join(' · ')),
                          onTap: editable ? () => _editDoc(i) : null,
                          trailing: editable
                              ? IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() {
                                    _docs.removeAt(i);
                                    _dirty = true;
                                  }))
                              : null,
                        ),
                    ]),
            ),
            const SizedBox(height: 8),
            const Text('Upload scanned copies under Documents on the case screen.', style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
          ]),
        ),
      ),
    );
  }
}

class _DocRefSheet extends StatefulWidget {
  const _DocRefSheet({this.initial, required this.types});
  final Map<String, dynamic>? initial;
  final List<String> types;
  @override
  State<_DocRefSheet> createState() => _DocRefSheetState();
}

class _DocRefSheetState extends State<_DocRefSheet> {
  final _form = GlobalKey<FormState>();
  late String? _type = widget.initial?['type'];
  late final _number = TextEditingController(text: widget.initial?['number']);
  late final _issuedBy = TextEditingController(text: widget.initial?['issuedBy']);
  late final _remarks = TextEditingController(text: widget.initial?['remarks']);
  late DateTime? _date = parseDate(widget.initial?['date']);

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Document reference', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            Fields.dropdown('Document type', _type, widget.types, (v) => setState(() => _type = v), required: true),
            Fields.text(_number, 'Reference number', required: true, maxLength: 80, caps: TextCapitalization.characters),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(_date == null ? 'Document date (optional)' : fmtDate(_date!.toIso8601String())),
                onPressed: () async {
                  final d = await showDatePicker(context: context, firstDate: DateTime(1900), lastDate: DateTime.now(), initialDate: _date ?? DateTime.now());
                  if (d != null) setState(() => _date = d);
                },
              ),
            ),
            Fields.text(_issuedBy, 'Issued by / registrar office', maxLength: 150),
            Fields.text(_remarks, 'Remarks', maxLength: 300),
            FilledButton(
              onPressed: () {
                if (!_form.currentState!.validate()) return;
                Navigator.pop(context, {
                  'type': _type,
                  'number': _number.text.trim(),
                  if (_date != null) 'date': '${_date!.year.toString().padLeft(4, '0')}-${_date!.month.toString().padLeft(2, '0')}-${_date!.day.toString().padLeft(2, '0')}',
                  'issuedBy': ?textOf(_issuedBy),
                  'remarks': ?textOf(_remarks),
                });
              },
              child: const Text('Done'),
            ),
          ]),
        ),
      );
}
