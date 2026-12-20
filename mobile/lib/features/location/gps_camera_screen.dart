import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/db/local_store.dart';
import '../../core/location/geo.dart';
import '../../core/location/location_fix.dart';
import '../../core/location/photo_stamp.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../attachments/attachment_actions.dart';
import '../attachments/photo_capture_screen.dart' show categoryIcon;
import '../cases/case_repository.dart';
import 'capture_logic.dart';
import 'location_widgets.dart';

/// Full-screen GPS camera. Each photo stores the fix chosen at shutter time; that one
/// stored value feeds the stamp, the map markers, the upload and the report.
class GpsCameraScreen extends ConsumerStatefulWidget {
  const GpsCameraScreen({super.key, required this.caseId, this.categoryId});
  final String caseId;
  final String? categoryId;
  @override
  ConsumerState<GpsCameraScreen> createState() => _GpsCameraScreenState();
}

class _GpsCameraScreenState extends ConsumerState<GpsCameraScreen> with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  CameraController? _cam;
  int _camIndex = 0;
  String? _camError;
  bool _camBlocked = false;
  bool _initializing = false;
  bool _active = true;
  FlashMode _flash = FlashMode.off;
  bool _grid = true;
  double _zoom = 1, _minZoom = 1, _maxZoom = 1;
  Offset? _focusAt;

  late String _category = widget.categoryId ?? Catalog.current.byReportOrder.first.id;
  String? _sub;

  StreamSubscription<LocationFix>? _live;
  StreamSubscription<double>? _compass;
  LocationFix? _fix;
  double? _heading;
  String? _gpsError;
  Address? _address;
  LocationFix? _addressFor;

  int _saved = 0;
  bool _shooting = false;
  String? _lastThumb;

  PhotoCat get _cat => Catalog.current.category(_category)!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  /// Permissions one at a time (camera, then location) — two concurrent system dialogs make
  /// Android deny the second request, which left the camera unusable while GPS started.
  Future<void> _start() async {
    final perms = await ensureCameraAndLocation(ref.read(appPermissionsProvider));
    if (!mounted) return;
    if (!perms.camera.ok) {
      setState(() {
        _camBlocked = true;
        _camError = perms.camera == PermState.blocked ? 'Camera access is blocked. Allow it in Settings › Permissions.' : 'Camera permission is needed to take site photos.';
      });
    } else {
      await _initCamera();
    }
    if (mounted) _startLocation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    _live?.cancel();
    _compass?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` also fires while a system permission dialog is shown — keep the camera then.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (!_active) return;
      _active = false;
      final c = _cam;
      _cam = null;
      c?.dispose();
      _live?.cancel();
      _live = null;
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && !_active) {
      _active = true;
      if (_camBlocked) {
        _start(); // may have been allowed in Settings
      } else {
        _initCamera();
        _startLocation();
      }
    }
  }

  Future<CameraController> _open(CameraDescription d) async {
    // Some devices reject the highest preset; fall back instead of failing.
    CameraException? last;
    for (final preset in [ResolutionPreset.veryHigh, ResolutionPreset.high, ResolutionPreset.medium]) {
      final c = CameraController(d, preset, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      try {
        await c.initialize();
        return c;
      } on CameraException catch (e) {
        last = e;
        await c.dispose();
        if (e.code.contains('Denied') || e.code.contains('AccessRestricted')) rethrow;
      }
    }
    throw last!;
  }

  Future<void> _initCamera() async {
    if (_initializing || _cam != null) return;
    _initializing = true;
    try {
      if (_cameras.isEmpty) _cameras = await availableCameras();
      if (_cameras.isEmpty) throw CameraException('none', 'No camera found on this device');
      final c = await _open(_cameras[_camIndex % _cameras.length]);
      _minZoom = await c.getMinZoomLevel();
      _maxZoom = (await c.getMaxZoomLevel()).clamp(1, 10).toDouble();
      _zoom = _minZoom;
      try {
        await c.setFlashMode(_flash);
      } catch (_) {}
      if (!mounted || !_active) {
        await c.dispose();
        return;
      }
      setState(() {
        _cam = c;
        _camError = null;
        _camBlocked = false;
      });
    } on CameraException catch (e) {
      final denied = e.code.contains('Denied') || e.code.contains('AccessRestricted');
      if (mounted) {
        setState(() {
          _camBlocked = denied;
          _camError = denied ? 'Camera permission denied. Allow camera access in Settings.' : 'The camera could not start (${e.description ?? e.code}). Close other camera apps and retry.';
        });
      }
    } finally {
      _initializing = false;
    }
  }

  Future<void> _retryCamera() async {
    setState(() => _camError = null);
    if (_camBlocked) {
      await _start();
    } else {
      await _initCamera();
    }
  }

  Future<void> _startLocation() async {
    await _live?.cancel();
    _compass ??= ref.read(compassProvider)?.heading().listen((h) => _heading = h, onError: (_) {});
    _live = ref.read(locationServiceProvider).watch().listen((f) {
      if (!mounted) return;
      setState(() {
        _fix = f;
        _gpsError = null;
      });
      _maybeLookup(f);
    }, onError: (Object e) => mounted ? setState(() => _gpsError = e.toString()) : null);
  }

  /// One lookup per ~25 m (reused for every photo there); never blocks the shutter.
  Future<void> _maybeLookup(LocationFix f) async {
    if (!ref.read(geocoderConfiguredProvider)) return;
    if (_addressFor != null && haversineM(_addressFor!.latitude, _addressFor!.longitude, f.latitude, f.longitude) < 25) return;
    _addressFor = f;
    try {
      final r = await ref.read(geocoderProvider).reverse(f.latitude, f.longitude);
      if (mounted) setState(() => _address = r.address);
    } catch (_) {
      _addressFor = null; // offline: try again later; photos queue the lookup
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    if (_initializing) return;
    _camIndex++;
    final old = _cam;
    setState(() => _cam = null);
    await old?.dispose();
    await _initCamera();
  }

  Future<void> _cycleFlash() async {
    const order = [FlashMode.off, FlashMode.auto, FlashMode.always, FlashMode.torch];
    final next = order[(order.indexOf(_flash) + 1) % order.length];
    try {
      await _cam?.setFlashMode(next);
      setState(() => _flash = next);
    } catch (_) {
      if (mounted) showSnack(context, 'Flash is not available on this camera', error: true);
    }
  }

  Future<void> _focus(TapUpDetails d, BoxConstraints box) async {
    final c = _cam;
    if (c == null) return;
    final p = Offset(d.localPosition.dx / box.maxWidth, d.localPosition.dy / box.maxHeight);
    setState(() => _focusAt = d.localPosition);
    try {
      await c.setFocusPoint(p);
      await c.setExposurePoint(p);
    } catch (_) {}
    Future.delayed(const Duration(milliseconds: 900), () => mounted ? setState(() => _focusAt = null) : null);
  }

  Future<void> _shoot() async {
    final c = _cam;
    if (c == null || !c.value.isInitialized || _shooting) return;
    setState(() => _shooting = true);
    HapticFeedback.mediumImpact();
    try {
      final takenAt = DateTime.now();
      // Location and shutter in parallel; the location is the one valid at this moment.
      final fixFuture = fixAtShutter(live: _fix, rules: ref.read(locationRulesProvider), service: ref.read(locationServiceProvider), heading: _heading);
      final shot = await c.takePicture();
      final fix = await fixFuture;
      final img = await prepareImage(shot);
      final cached = cachedAddress(ref.read(geocoderProvider), fix);
      await ref.read(caseRepositoryProvider).queueUpload(
            caseId: widget.caseId,
            filePath: img.path,
            fileName: '${_category.toLowerCase()}_${takenAt.millisecondsSinceEpoch}.jpg',
            mime: 'image/jpeg',
            category: _cat.legacy,
            capturedAt: takenAt,
            tag: PhotoTag(category: _category, subcategory: _sub),
            captureSource: 'CAMERA',
            originalSize: img.originalSize,
            compression: img.compression,
            fix: fix,
            address: cached?.address,
            geocodedAt: cached?.at,
            geocoder: cached?.provider,
          );
      try {
        await File(shot.path).delete();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _saved++;
        _lastThumb = img.path;
      });
      if (fix == null) showSnack(context, 'Saved without GPS — no fresh location fix was available', error: true);
    } on CameraException catch (e) {
      if (mounted) showSnack(context, 'Could not take the photo: ${e.description ?? e.code}', error: true);
    } finally {
      if (mounted) setState(() => _shooting = false);
    }
  }

  Future<void> _pickCategory() async {
    final r = await showModalBottomSheet<(String, String?)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scroll) => ListView(controller: scroll, children: [
          for (final cat in Catalog.current.byReportOrder)
            ExpansionTile(
              key: ValueKey('cam-cat-${cat.id}'),
              leading: Icon(categoryIcon(cat.id)),
              title: Text(cat.label),
              initiallyExpanded: cat.id == _category,
              children: [
                ListTile(dense: true, title: const Text('Any / general'), onTap: () => Navigator.pop(ctx, (cat.id, null))),
                for (final s in cat.subcategories) ListTile(dense: true, title: Text(s.label), onTap: () => Navigator.pop(ctx, (cat.id, s.id))),
              ],
            ),
        ]),
      ),
    );
    if (r != null) {
      setState(() {
        _category = r.$1;
        _sub = r.$2;
      });
    }
  }

  Future<void> _finish() async {
    final saved = _saved;
    Navigator.of(context).pop(saved);
    if (saved > 0) await uploadIfOnline(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(caseProvider(widget.caseId)).value;
    final rules = ref.watch(locationRulesProvider);
    final tiles = ref.watch(mapTilesProvider);
    final fresh = _fix != null && _fix!.age() <= rules.maxFixAge;
    final grade = fresh ? rules.grade(_fix!.accuracyM) : AccuracyGrade.unknown;
    final stamp = StampData(
      company: c?.financeCompanyName ?? '',
      ticket: c?.referenceNo,
      category: [_cat.label, _cat.subcategories.where((s) => s.id == _sub).firstOrNull?.label].whereType<String>().join(' › '),
      latitude: fresh ? _fix!.latitude : null,
      longitude: fresh ? _fix!.longitude : null,
      accuracyM: fresh ? _fix!.accuracyM : null,
      address: fresh ? addressLine(_address) : null,
      place: fresh ? placeTitle(_address) : null,
      capturedAt: DateTime.now(),
      headingDeg: _heading ?? _fix?.headingDeg,
    );
    final cam = _cam;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) => didPop ? null : _finish(),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(children: [
            Positioned.fill(
              child: _camError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 48),
                          const SizedBox(height: 12),
                          Text(_camError!, key: const ValueKey('camera-error'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                          const SizedBox(height: 16),
                          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                            FilledButton.icon(key: const ValueKey('camera-retry'), onPressed: _retryCamera, icon: const Icon(Icons.refresh), label: const Text('Retry')),
                            if (_camBlocked) OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white), onPressed: () => ref.read(appPermissionsProvider).openAppSettings(), child: const Text('Open Settings')),
                            OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white), onPressed: () => Navigator.of(context).pop(-1), child: const Text('Use phone camera')),
                          ]),
                        ]),
                      ),
                    )
                  : cam == null || !cam.value.isInitialized
                      ? const Center(child: CircularProgressIndicator())
                      : LayoutBuilder(
                          builder: (_, box) => GestureDetector(
                            onTapUp: (d) => _focus(d, box),
                            onScaleUpdate: (d) async {
                              if (d.pointerCount < 2) return;
                              final z = (_zoom * (1 + (d.scale - 1) * 0.05)).clamp(_minZoom, _maxZoom);
                              setState(() => _zoom = z);
                              await cam.setZoomLevel(z);
                            },
                            child: Stack(fit: StackFit.expand, children: [
                              FittedBox(fit: BoxFit.cover, child: SizedBox(width: box.maxWidth, height: box.maxWidth * cam.value.aspectRatio, child: CameraPreview(cam))),
                              if (_grid) const IgnorePointer(child: CustomPaint(painter: _GridPainter())),
                              if (_focusAt != null)
                                Positioned(left: _focusAt!.dx - 30, top: _focusAt!.dy - 30, child: IgnorePointer(child: Container(width: 60, height: 60, decoration: BoxDecoration(border: Border.all(color: Colors.amber, width: 2), borderRadius: BorderRadius.circular(8))))),
                            ]),
                          ),
                        ),
            ),
            // Top bar
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: Container(
                color: const Color(0xB31D2024),
                child: SafeArea(
                  bottom: false,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      IconButton(tooltip: 'Close', onPressed: _finish, icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28)),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c?.referenceNo ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontFamily: AppFonts.mono)),
                          Text(c?.financeCompanyName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        ]),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(999)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: _gpsError != null ? AppColors.danger : fresh ? const Color(0xFF5BBF77) : AppColors.warning)),
                          const SizedBox(width: 5),
                          Text(_gpsError != null ? 'No GPS' : fresh ? 'GPS Ready' : 'Finding GPS', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                      const SizedBox(width: 6),
                      AccuracyBadge(grade: grade, accuracyM: fresh ? _fix!.accuracyM : null, dark: true),
                      IconButton(
                        tooltip: 'Flash: ${_flash.name}',
                        onPressed: _cycleFlash,
                        icon: Icon(switch (_flash) { FlashMode.off => Icons.flash_off, FlashMode.auto => Icons.flash_auto, FlashMode.always => Icons.flash_on, FlashMode.torch => Icons.highlight }, color: Colors.white),
                      ),
                      IconButton(tooltip: _grid ? 'Hide grid' : 'Show grid', onPressed: () => setState(() => _grid = !_grid), icon: Icon(_grid ? Icons.grid_on : Icons.grid_off, color: Colors.white)),
                    ]),
                    if (_gpsError != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 6), child: Text(_gpsError!, style: const TextStyle(color: Colors.amber, fontSize: 12))),
                    SizedBox(
                      height: 40,
                      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                        _Chip(label: _cat.label, icon: categoryIcon(_category), selected: true, onTap: _pickCategory),
                        for (final s in _cat.subcategories) _Chip(label: s.label, selected: s.id == _sub, onTap: () => setState(() => _sub = _sub == s.id ? null : s.id)),
                      ]),
                    ),
                    const SizedBox(height: 6),
                  ]),
                ),
              ),
            ),
            // Zoom
            if (cam != null && _maxZoom > _minZoom)
              Positioned(
                right: 8,
                top: MediaQuery.sizeOf(context).height * 0.3,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: SizedBox(
                    width: 180,
                    child: Slider(value: _zoom, min: _minZoom, max: _maxZoom, label: '${_zoom.toStringAsFixed(1)}×', divisions: 18, onChanged: (z) {
                      setState(() => _zoom = z);
                      cam.setZoomLevel(z);
                    }),
                  ),
                ),
              ),
            // Bottom: live stamp overlay + toolbar
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                StampPanel(
                  stamp,
                  leading: fresh && tiles.available
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 92,
                            height: 92,
                            child: PropertyMap(
                              key: ValueKey('cam-map-${_fix!.latitude.toStringAsFixed(4)}-${_fix!.longitude.toStringAsFixed(4)}'),
                              points: [MapPoint(MapPointKind.current, _fix!.latitude, _fix!.longitude)],
                              tiles: tiles,
                              interactive: false,
                              satellite: true,
                            ),
                          ),
                        )
                      : null,
                ),
                Container(
                  color: AppColors.graphite,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: SafeArea(
                    top: false,
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      GestureDetector(
                        onTap: _finish,
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white54), image: _lastThumb == null ? null : DecorationImage(image: FileImage(File(_lastThumb!)), fit: BoxFit.cover)),
                          alignment: Alignment.center,
                          child: _lastThumb == null ? const Icon(Icons.photo_library_outlined, color: Colors.white70) : null,
                        ),
                      ),
                      IconButton(tooltip: 'Category', onPressed: _pickCategory, icon: const Icon(Icons.category_outlined, color: Colors.white, size: 28)),
                      GestureDetector(
                        key: const ValueKey('shutter'),
                        onTap: _shoot,
                        child: Container(
                          width: 84,
                          height: 84,
                          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 5)),
                          padding: const EdgeInsets.all(6),
                          child: Container(
                            decoration: BoxDecoration(shape: BoxShape.circle, color: _shooting ? AppColors.vermilionDark : AppColors.vermilion),
                            child: const Icon(Icons.photo_camera, color: Colors.white, size: 30),
                          ),
                        ),
                      ),
                      IconButton(tooltip: 'Switch camera', onPressed: _cameras.length > 1 ? _switchCamera : null, icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white, size: 28)),
                      TextButton(
                        onPressed: _finish,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.check_circle_outline, color: Colors.white),
                          Text(_saved == 0 ? 'Done' : 'Finish ($_saved)', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ActionChip(
          avatar: icon == null ? null : Icon(icon, size: 16, color: Colors.white),
          label: Text(icon != null ? '$label ▾' : label, style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
          backgroundColor: selected ? AppColors.vermilion : const Color(0x661D2024),
          side: BorderSide(color: selected ? AppColors.vermilion : Colors.white38),
          onPressed: onTap,
        ),
      );
}

class _GridPainter extends CustomPainter {
  const _GridPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(size.width * i / 3, 0), Offset(size.width * i / 3, size.height), p);
      canvas.drawLine(Offset(0, size.height * i / 3), Offset(size.width, size.height * i / 3), p);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

/// Opens the GPS camera; falls back to the system camera flow when unavailable.
Future<int?> openGpsCamera(BuildContext context, String caseId, {String? categoryId}) =>
    Navigator.of(context).push<int>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => GpsCameraScreen(caseId: caseId, categoryId: categoryId)));
