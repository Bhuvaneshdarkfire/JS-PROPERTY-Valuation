import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/location/geo.dart';
import '../../core/location/geocoding.dart';
import '../../core/location/location_fix.dart';
import '../../core/location/location_service.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_repository.dart';
import '../inspection/case_form_scaffold.dart';
import 'location_widgets.dart';

class PropertyLocationScreen extends StatelessWidget {
  const PropertyLocationScreen(this.caseId, {super.key});
  final String caseId;
  @override
  Widget build(BuildContext context) => CaseLoader(caseId: caseId, title: 'Property location', builder: (c) => _LocationBody(c));
}

class _LocationBody extends ConsumerStatefulWidget {
  const _LocationBody(this.c);
  final WorkingCase c;
  @override
  ConsumerState<_LocationBody> createState() => _LocationBodyState();
}

class _LocationBodyState extends ConsumerState<_LocationBody> {
  StreamSubscription<LocationFix>? _live;
  StreamSubscription<double>? _compass;
  LocationFix? _liveFix, _captured;
  double? _heading;
  String? _gpsError;
  LocationFailureKind? _failure;
  bool _capturing = false, _saving = false;
  LocationAccess? _access;
  // address
  Address? _detected;
  DateTime? _geocodedAt;
  String? _geocoder;
  String _addrState = 'PENDING';
  String? _addrNote;
  Address? _confirmed;
  final _remarks = TextEditingController();

  late WorkingCase _c = widget.c;
  WorkingCase get c => _c;
  LocationService get _svc => ref.read(locationServiceProvider);

  @override
  void initState() {
    super.initState();
    _startLive();
    _compass = ref.read(compassProvider)?.heading().listen((h) => _heading = h, onError: (_) {});
  }

  @override
  void dispose() {
    _live?.cancel();
    _compass?.cancel();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _startLive() async {
    await _live?.cancel();
    setState(() {
      _gpsError = null;
      _failure = null;
    });
    _access = await _svc.access();
    if (!mounted) return;
    setState(() {});
    _live = _svc.watch().listen(
      (f) => mounted ? setState(() => _liveFix = f) : null,
      onError: (Object e) => mounted
          ? setState(() {
              _gpsError = e.toString();
              _failure = e is LocationFailure ? e.kind : LocationFailureKind.unavailable;
            })
          : null,
    );
  }

  Future<void> _capture() async {
    setState(() {
      _capturing = true;
      _gpsError = null;
    });
    try {
      final rules = ref.read(locationRulesProvider);
      final fix = (await _svc.freshFix(maxAge: rules.maxFixAge)).withHeading(_heading);
      if (!mounted) return;
      setState(() {
        _captured = fix;
        _detected = null;
        _addrState = 'PENDING';
        _addrNote = null;
      });
      _lookup(fix);
    } on LocationFailure catch (e) {
      if (mounted) {
        setState(() {
          _gpsError = e.message;
          _failure = e.kind;
        });
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _lookup(LocationFix fix) async {
    if (!ref.read(geocoderConfiguredProvider)) {
      setState(() => _addrNote = 'Address lookup is not configured on the server; enter the address manually.');
      return;
    }
    setState(() => _addrNote = 'Looking up address…');
    try {
      final r = await ref.read(geocoderProvider).reverse(fix.latitude, fix.longitude);
      if (!mounted || _captured != fix) return;
      setState(() {
        _detected = r.address;
        _geocodedAt = r.at;
        _geocoder = r.provider;
        _addrState = r.address == null ? 'UNAVAILABLE' : 'DETECTED';
        _addrNote = null;
      });
    } on GeocodeException catch (e) {
      if (mounted) setState(() => _addrNote = e.kind == GeocodeFailure.offline ? 'Offline — the address will be looked up after sync.' : e.message);
    }
  }

  ({double? distanceM, Verification result})? _verify(double lat, double lng, double? acc) =>
      LocationVerificationService(ref.read(locationRulesProvider)).verify(lat: lat, lng: lng, accuracyM: acc, assignedLat: c.assignedLat, assignedLng: c.assignedLng);

  Future<void> _editAddress() async {
    final r = await showModalBottomSheet<Address>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => AddressEditor(initial: _confirmed ?? _detected ?? const {}));
    if (r != null) setState(() => _confirmed = r);
  }

  Future<void> _confirm() async {
    final fix = _captured!;
    final v = _verify(fix.latitude, fix.longitude, fix.accuracyM)!;
    if (v.result == Verification.mismatch && _remarks.text.trim().isEmpty) {
      showSnack(context, 'This point is ${formatDistance(v.distanceM!)} from the assigned location. Add an explanation for the reviewer.', error: true);
      return;
    }
    setState(() => _saving = true);
    await ref.read(caseRepositoryProvider).addLocation(
          caseId: c.id,
          type: 'ENGINEER_CONFIRMED',
          latitude: fix.latitude,
          longitude: fix.longitude,
          source: fix.source,
          fix: fix,
          detected: _detected,
          confirmed: _confirmed,
          addressState: _confirmed != null ? (_detected != null && !_sameAddress(_confirmed!, _detected!) ? 'CORRECTED' : 'CONFIRMED') : _addrState,
          geocoder: _detected == null ? null : _geocoder,
          geocodedAt: _detected == null ? null : _geocodedAt,
          remarks: _remarks.text.trim().isEmpty ? null : _remarks.text.trim(),
        );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _captured = null;
      _confirmed = null;
      _remarks.clear();
    });
    showSnack(context, ref.read(isOnlineProvider).value == true ? 'Location confirmed. It will be sent on the next sync.' : 'Location saved on this device (offline). It will sync later.');
  }

  bool _sameAddress(Address a, Address b) => a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  Future<void> _correctAt(double lat, double lng) async {
    final target = c.propertyLocation;
    if (target == null) {
      showSnack(context, 'Confirm the location with GPS first; a map correction is recorded against it.', error: true);
      return;
    }
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Correct property location?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('New point: ${formatLatLng(lat, lng)}', style: AppText.bodyMd),
          const SizedBox(height: 4),
          const Text('The GPS-confirmed point is kept; this correction is saved as a separate, audited record without GPS accuracy.', style: AppText.labelMd),
          const SizedBox(height: 8),
          TextField(controller: note, maxLength: 500, decoration: const InputDecoration(labelText: 'Reason (required)')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => note.text.trim().isEmpty ? null : Navigator.pop(d, true), child: const Text('Save correction'))],
      ),
    );
    if (ok != true || !mounted) return;
    await ref.read(caseRepositoryProvider).addLocation(
          caseId: c.id,
          type: 'MANUAL_CORRECTION',
          latitude: canonicalCoord(lat),
          longitude: canonicalCoord(lng),
          source: 'MAP',
          addressState: 'PENDING',
          remarks: note.text.trim(),
          correctsId: (target['id'] ?? target['clientId']) as String,
        );
    if (mounted) showSnack(context, 'Correction saved; it will sync with an audit entry.');
  }

  @override
  Widget build(BuildContext context) {
    // Live case: new local records and synced copies appear immediately.
    _c = ref.watch(caseProvider(widget.c.id)).value ?? _c;
    final rules = ref.watch(locationRulesProvider);
    final tiles = ref.watch(mapTilesProvider);
    final live = _liveFix;
    final shown = _captured ?? live;
    final grade = rules.grade(shown?.accuracyM);
    final stale = live != null && live.age() > rules.maxFixAge;
    final prop = c.propertyLocation;
    final points = <MapPoint>[
      if (c.assignedLat != null) MapPoint(MapPointKind.assigned, c.assignedLat!, c.assignedLng!, label: 'Assigned by admin'),
      for (final l in c.locations)
        if (l['type'] == 'ENGINEER_CONFIRMED' || l['type'] == 'MANUAL_CORRECTION')
          MapPoint(l['type'] == 'MANUAL_CORRECTION' ? MapPointKind.corrected : MapPointKind.confirmed, double.parse('${l['latitude']}'), double.parse('${l['longitude']}'), accuracyM: double.tryParse('${l['accuracyM']}'), id: (l['id'] ?? l['clientId']) as String?),
      if (shown != null) MapPoint(MapPointKind.current, shown.latitude, shown.longitude, accuracyM: shown.accuracyM, label: _captured != null ? 'Captured fix' : 'Live GPS'),
    ];
    final v = _captured == null ? null : _verify(_captured!.latitude, _captured!.longitude, _captured!.accuracyM);
    return Scaffold(
      appBar: AppBar(title: const Text('Check Site Location'), actions: [IconButton(tooltip: 'Refresh GPS', onPressed: _startLive, icon: const Icon(Icons.refresh))]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Stack(children: [
              PropertyMap(key: ValueKey('map-${points.length}-${_captured?.fixTime}'), points: points, tiles: tiles, height: 320, onLongPress: c.editable ? _correctAt : null),
              if (v != null)
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 10,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: v.result == Verification.mismatch ? AppColors.danger : v.result == Verification.nearby ? AppColors.success : AppColors.graphite,
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: const [BoxShadow(color: Color(0x401D2024), blurRadius: 12, offset: Offset(0, 4))],
                        ),
                        child: Text(
                          switch (v.result) {
                            Verification.nearby => '✓ You are at the site${v.distanceM == null ? '' : ' (${formatDistance(v.distanceM!)} away)'}',
                            Verification.review => 'Please check · ${v.distanceM == null ? '' : '${formatDistance(v.distanceM!)} from pin'}',
                            Verification.mismatch => 'Far from the pin${v.distanceM == null ? '' : ' · ${formatDistance(v.distanceM!)}'}',
                            Verification.noReference => 'No pin from office to compare',
                          },
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                MapLegend({for (final p in points) p.kind}),
                if (c.editable)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Row(children: [
                      Icon(Icons.touch_app_outlined, size: 18, color: AppColors.charcoal),
                      SizedBox(width: 6),
                      Expanded(child: Text('Pin in wrong place? Long-press the map on the right spot to adjust it.', style: AppText.labelMd)),
                    ]),
                  ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
              const Text('Your GPS', style: AppText.titleLg),
              AccuracyBadge(grade: live == null ? AccuracyGrade.unknown : rules.grade(live.accuracyM), accuracyM: live?.accuracyM),
            ]),
            const SizedBox(height: 6),
            Text(
              _gpsError ??
                  (live == null
                      ? 'Waiting for a GPS fix… Stand outdoors with a clear view of the sky.'
                      : stale
                          ? 'Last fix is ${live.age().inSeconds}s old — waiting for a fresh one.'
                          : 'Live fix ${DateFormat('HH:mm:ss').format(live.fixTime)} · ${live.source}${live.isMock == true ? ' · mock location reported' : ''}'),
              style: AppText.bodyMd.copyWith(color: _gpsError != null ? AppColors.danger : null),
            ),
            if (_access == LocationAccess.approximate)
              const Padding(padding: EdgeInsets.only(top: 6), child: Text('Approximate location only — allow precise location in Settings for accurate coordinates.', style: TextStyle(color: AppColors.warning, fontSize: 12.5, fontWeight: FontWeight.w600))),
            if (_failure == LocationFailureKind.deniedForever || _failure == LocationFailureKind.servicesOff)
              TextButton.icon(onPressed: _svc.openSettings, icon: const Icon(Icons.settings), label: const Text('Open settings')),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('capture-location'),
                  onPressed: _capturing || !c.editable ? null : _capture,
                  icon: _capturing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.my_location),
                  label: Text(_capturing ? 'Finding location…' : 'I am at the site'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: _startLive, child: const Text('Refresh')),
            ]),
          ]),
        ),
        const SizedBox(height: 4),
        if (_captured != null) ...[
          const SizedBox(height: 12),
          GlassCard(
            key: const ValueKey('captured-card'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconCircle(v!.result == Verification.nearby ? Icons.check_rounded : Icons.location_on_outlined, size: 48, bg: v.result == Verification.nearby ? AppColors.successContainer : AppColors.vermilionTint, fg: v.result == Verification.nearby ? AppColors.success : AppColors.vermilion),
                const SizedBox(width: 12),
                Expanded(child: Text(v.result == Verification.nearby ? 'Location Matched' : 'Captured location', style: AppText.titleLg)),
                AccuracyBadge(grade: grade, accuracyM: _captured!.accuracyM),
              ]),
              const SizedBox(height: 6),
              CoordRows(rows: [
                ('Latitude', formatCoord(_captured!.latitude)),
                ('Longitude', formatCoord(_captured!.longitude)),
                ('Accuracy', _captured!.accuracyM == null ? 'Not reported' : '±${_captured!.accuracyM!.toStringAsFixed(1)} m'),
                ('Altitude', _captured!.altitudeM == null ? null : '${_captured!.altitudeM!.toStringAsFixed(1)} m'),
                ('Direction', compassPoint(_captured!.headingDeg)),
                ('Fix time', DateFormat('dd MMM yyyy, HH:mm:ss').format(_captured!.fixTime)),
                ('Source', '${_captured!.source}${_captured!.precise ? '' : ' (approximate permission)'}'),
                if (_captured!.isMock == true) ('Device note', 'Android reported a mock-location provider (indicator only)'),
              ]),
              const Text('Coordinates shown to 7 decimals; accuracy is the GPS uncertainty.', style: AppText.labelMd),
              if (grade == AccuracyGrade.poor || grade == AccuracyGrade.veryPoor)
                const Padding(padding: EdgeInsets.only(top: 6), child: Text('Accuracy is poor. Move outdoors and capture again for a better fix, or save this as a draft.', style: TextStyle(color: AppColors.warning, fontSize: 12.5))),
              const Divider(height: 20),
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                const Text('Address', style: AppText.labelLg),
                Pill(addressStateLabels[_confirmed != null ? 'CONFIRMED' : _addrState]!, bg: AppColors.surfaceContainer, fg: AppColors.textMuted),
                TextButton.icon(key: const ValueKey('edit-address'), onPressed: _editAddress, icon: const Icon(Icons.edit_outlined, size: 18), label: Text(_confirmed == null ? 'Confirm / correct' : 'Edit')),
              ]),
              if (_addrNote != null) Text(_addrNote!, style: AppText.labelMd),
              if (_detected != null) Text('Detected: ${addressLine(_detected)}', style: AppText.bodyMd),
              if (_confirmed != null) Text('Confirmed: ${addressLine(_confirmed)}', style: AppText.bodyMd.copyWith(color: AppColors.ink)),
              if (c.assignedAddress != null) Text('Assigned: ${c.assignedAddress}', style: AppText.labelMd),
              const Divider(height: 20),
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [const Text('Verification', style: AppText.labelLg), VerificationBadge(v.result, distanceM: v.distanceM)]),
              if (c.assignedLat == null) const Text('No assigned coordinates on this case — nothing to compare with.', style: AppText.labelMd),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('location-remarks'),
                controller: _remarks,
                maxLines: 2,
                maxLength: 1000,
                decoration: InputDecoration(labelText: v.result == Verification.mismatch ? 'Explanation for the reviewer (required)' : 'Remarks (optional)', hintText: 'e.g. Assigned pin is on the main road; plot is inside the lane'),
              ),
              FilledButton.icon(
                key: const ValueKey('confirm-location'),
                onPressed: _saving ? null : _confirm,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Confirm location'),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        const SectionLabel('Location records'),
        const SizedBox(height: 6),
        if (c.locations.isEmpty) const Text('No location confirmed yet.', style: AppText.bodyMd),
        for (final l in c.locations.reversed) _RecordTile(l, isCurrent: identical(l, prop), verify: _verify),
      ]),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile(this.l, {required this.isCurrent, required this.verify});
  final Map<String, dynamic> l;
  final bool isCurrent;
  final ({double? distanceM, Verification result})? Function(double, double, double?) verify;
  @override
  Widget build(BuildContext context) {
    final lat = double.parse('${l['latitude']}'), lng = double.parse('${l['longitude']}');
    final acc = double.tryParse('${l['accuracyM']}');
    final v = verify(lat, lng, acc)!;
    final addr = addressLine(cleanAddress(l['confirmedAddress']) ?? cleanAddress(l['detectedAddress']));
    final type = switch (l['type']) { 'MANUAL_CORRECTION' => 'Manual correction', 'IMPORTED_OCR' => 'Read from photo (unverified)', _ => 'Engineer confirmed' };
    final sync = l['_local'] == true ? (l['_state'] == 'failed' ? 'Not sent: ${l['_error']}' : 'Waiting to send') : 'Sent';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(l['type'] == 'MANUAL_CORRECTION' ? Icons.edit_location_alt : Icons.where_to_vote, color: isCurrent ? AppColors.vermilion : AppColors.outline),
        title: Text('$type${isCurrent ? ' · used for the report' : ''}', style: AppText.labelLg),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${formatLatLng(lat, lng)}${acc != null ? '  ±${acc.toStringAsFixed(1)} m' : ''}', style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 12)),
          if (addr != null) Text(addr, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (l['engineerRemarks'] != null) Text('Note: ${l['engineerRemarks']}', style: AppText.labelMd),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            VerificationBadge(v.result, distanceM: v.distanceM),
            Pill(sync, bg: l['_state'] == 'failed' ? AppColors.errorContainer : AppColors.surfaceContainer, fg: l['_state'] == 'failed' ? AppColors.onErrorContainer : AppColors.textMuted),
            if (l['reviewStatus'] != null) Pill('Review: ${humanize('${l['reviewStatus']}')}', bg: AppColors.surfaceContainer, fg: AppColors.textMuted),
          ]),
        ]),
      ),
    );
  }
}

/// Edit address fields; GPS coordinates are not affected.
class AddressEditor extends StatefulWidget {
  const AddressEditor({super.key, required this.initial});
  final Address initial;
  @override
  State<AddressEditor> createState() => _AddressEditorState();
}

class _AddressEditorState extends State<AddressEditor> {
  late final _ctl = {for (final k in addressKeys) k: TextEditingController(text: widget.initial[k] ?? '')};
  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: 16, right: 16, bottom: MediaQuery.viewInsetsOf(context).bottom + 16),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Confirm address', style: AppText.titleLg),
            const Text('Editing the address never changes the GPS coordinates.', style: AppText.labelMd),
            const SizedBox(height: 8),
            for (final k in addressKeys)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: TextField(key: ValueKey('addr-$k'), controller: _ctl[k], maxLength: 300, maxLines: k == 'formatted' ? 2 : 1, decoration: InputDecoration(labelText: addressLabels[k], isDense: true, counterText: '')),
              ),
            FilledButton(
              key: const ValueKey('addr-save'),
              onPressed: () {
                final a = cleanAddress({for (final e in _ctl.entries) e.key: e.value.text});
                Navigator.pop(context, a ?? <String, String>{});
              },
              child: const Text('Use this address'),
            ),
          ]),
        ),
      );
}
