import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import 'geo.dart';

/// Everything shown on a GPS stamp — taken from the stored location record of the photo.
class StampData {
  const StampData({
    required this.company,
    this.ticket,
    this.financeCompany,
    this.category,
    this.latitude,
    this.longitude,
    this.accuracyM,
    this.address,
    this.place,
    this.addressLate = false,
    this.capturedAt,
    this.headingDeg,
    this.source,
  });
  final String company;
  final String? ticket, financeCompany, category, address, place, source;
  final double? latitude, longitude, accuracyM, headingDeg;
  final bool addressLate;
  final DateTime? capturedAt;
}

DateTime _ist(DateTime d) => d.toUtc().add(const Duration(hours: 5, minutes: 30));

/// Time as a GPS map camera prints it, in IST: "Sat, 19 Dec 2026  10:00:00 AM IST (GMT+05:30)".
String stampTime(DateTime d) {
  final t = _ist(d);
  return '${DateFormat('EEE, dd MMM yyyy').format(t)}  ${DateFormat('hh:mm:ss a').format(t)} IST (GMT+05:30)';
}

/// Same lines as the server's stamp (src/locations/stamp.service.ts): place headline, full address,
/// coordinates, time — then the case details.
List<String> stampLines(StampData s) {
  final coords = s.latitude != null && s.longitude != null
      ? 'Lat ${formatCoord(s.latitude)}°  Long ${formatCoord(s.longitude)}°${s.accuracyM != null ? '  ±${s.accuracyM!.round()} m' : ''}'
      : 'GPS location not available';
  return [
    if (s.address != null && s.place != null) s.place!,
    if (s.address != null) '${s.address}${s.addressLate ? ' (address looked up after capture)' : ''}',
    coords,
    [
      s.capturedAt == null ? 'Capture time not recorded' : stampTime(s.capturedAt!),
      compassPoint(s.headingDeg),
      s.source != null && s.source != 'GPS' ? 'Source: ${s.source}' : null,
    ].whereType<String>().join('  ·  '),
    [s.company, s.ticket].whereType<String>().where((e) => e.isNotEmpty).join('  ·  '),
    [s.financeCompany, s.category].whereType<String>().where((e) => e.isNotEmpty).join('  ·  '),
  ].where((l) => l.isNotEmpty).toList();
}

/// GPS-map-camera style information card: satellite thumbnail on the left, place headline,
/// full address, coordinates and time on the right. Drawn live over the camera and in the viewer.
class StampPanel extends StatelessWidget {
  const StampPanel(this.data, {super.key, this.leading, this.scale = 1});
  final StampData data;
  final Widget? leading;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final lines = stampLines(data);
    final headline = data.address != null && data.place != null;
    return Container(
      margin: EdgeInsets.fromLTRB(8 * scale, 0, 8 * scale, 8 * scale),
      decoration: BoxDecoration(color: const Color(0xC71D2024), borderRadius: BorderRadius.circular(14 * scale), border: Border(bottom: BorderSide(color: const Color(0xFFD03B24), width: 3 * scale))),
      padding: EdgeInsets.all(10 * scale),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        if (leading != null) ...[leading!, SizedBox(width: 10 * scale)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < lines.length; i++)
              Padding(
                padding: EdgeInsets.only(bottom: i == 0 && headline ? 2 * scale : 0),
                child: Text(
                  lines[i],
                  maxLines: i == 1 && headline ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: (i == 0 && headline ? 15 : 11.5) * scale,
                    fontWeight: i == 0 && headline ? FontWeight.w700 : FontWeight.w400,
                    height: 1.3,
                    shadows: const [Shadow(color: Color(0x99000000), blurRadius: 2)],
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// PhotoStampService: renders a stamped derivative on demand. The original file is untouched.
class PhotoStampService {
  const PhotoStampService();

  Future<Uint8List> render(Uint8List original, StampData data, {int maxDimension = 2048}) async {
    final codec = await ui.instantiateImageCodec(original);
    var img = (await codec.getNextFrame()).image;
    final scaleDown = (maxDimension / (img.width > img.height ? img.width : img.height)).clamp(0.0, 1.0);
    final w = (img.width * scaleDown).round(), h = (img.height * scaleDown).round();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..filterQuality = FilterQuality.high);
    final portrait = h > w;
    final font = (portrait ? w / 30 : w / 48).clamp(12, 80).toDouble();
    final pad = font * 0.7;
    final lines = stampLines(data);
    final painters = [
      for (var i = 0; i < lines.length; i++)
        TextPainter(
          text: TextSpan(text: lines[i], style: TextStyle(color: Colors.white, fontSize: i == 0 ? font * 1.1 : font, fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w400, height: 1.3)),
          textDirection: TextDirection.ltr,
          maxLines: 3,
        )..layout(maxWidth: w - pad * 2),
    ];
    final textH = painters.fold<double>(0, (s, p) => s + p.height) + pad * 2;
    final panelH = textH.clamp(0, h * 0.4).toDouble();
    final top = h - panelH;
    canvas.drawRect(Rect.fromLTWH(0, top, w.toDouble(), panelH), Paint()..color = const Color(0xB31D2024));
    canvas.drawRect(Rect.fromLTWH(0, top, w.toDouble(), (font / 6).clamp(2, 12)), Paint()..color = const Color(0xFFD03B24));
    var y = top + pad;
    for (final p in painters) {
      p.paint(canvas, Offset(pad, y));
      y += p.height;
    }
    final out = await rec.endRecording().toImage(w, h);
    final png = (await out.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    img.dispose();
    out.dispose();
    try {
      return await FlutterImageCompress.compressWithList(png, quality: 88, format: CompressFormat.jpeg, minWidth: w, minHeight: h);
    } catch (_) {
      return png;
    }
  }
}
