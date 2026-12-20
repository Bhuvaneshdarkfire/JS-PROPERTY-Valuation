import 'dart:convert';
import 'dart:ui' show Color;

/// Shared catalogue (photo categories, drawing materials, patterns, line styles,
/// symbols). Generated from backend/src/catalog/catalog.ts into
/// assets/catalog/catalog.json and refreshed from GET /config/form-definitions.
/// IDs are stable across server, web and app.

Color hexColor(String hex, [double opacity = 1]) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0x2563EB;
  return Color(0xFF000000 | v).withValues(alpha: opacity);
}

class PhotoSub {
  const PhotoSub(this.id, this.label);
  final String id, label;
}

class PhotoCat {
  PhotoCat.fromJson(Map j)
      : id = j['id'],
        label = j['label'],
        icon = j['icon'] ?? 'photo',
        legacy = j['legacy'] ?? 'SITE_PHOTO',
        reportOrder = (j['reportOrder'] as num?)?.toInt() ?? 99,
        subcategories = [for (final s in (j['subcategories'] as List? ?? const [])) PhotoSub(s['id'], s['label'])];
  final String id, label, icon, legacy;
  final int reportOrder;
  final List<PhotoSub> subcategories;
  PhotoSub? sub(String? id) => subcategories.where((s) => s.id == id).firstOrNull;
}

class FillPatternDef {
  FillPatternDef.fromJson(Map j)
      : id = j['id'],
        label = j['label'],
        size = (j['size'] as num).toDouble(),
        tile = [for (final t in (j['tile'] as List? ?? const [])) List<Object>.from(t as List)];
  final String id, label;
  final double size;
  final List<List<Object>> tile;
}

class MaterialDef {
  MaterialDef.fromJson(Map j)
      : id = j['id'],
        label = j['label'],
        fill = j['fill'],
        opacity = (j['opacity'] as num).toDouble(),
        pattern = j['pattern'],
        border = j['border'],
        borderWidth = (j['borderWidth'] as num).toDouble(),
        lineStyle = j['lineStyle'];
  final String id, label, fill, pattern, border, lineStyle;
  final double opacity, borderWidth;
}

class LineStyleDef {
  LineStyleDef.fromJson(Map j)
      : id = j['id'],
        label = j['label'],
        color = j['color'],
        width = (j['width'] as num).toDouble(),
        dash = (j['dash'] as List?)?.map((e) => (e as num).toDouble()).toList();
  final String id, label, color;
  final double width;
  final List<double>? dash;
}

class SymbolDef {
  SymbolDef.fromJson(Map j)
      : id = j['id'],
        label = j['label'],
        icon = j['icon'] ?? 'category',
        color = j['color'],
        parts = [for (final p in (j['parts'] as List? ?? const [])) List<Object>.from(p as List)];
  final String id, label, icon, color;
  final List<List<Object>> parts;
}

class Floor {
  const Floor(this.id, this.label);
  final String id, label;
}

class Catalog {
  Catalog.fromJson(Map<String, dynamic> j)
      : version = (j['catalogVersion'] as num?)?.toInt() ?? 0,
        photoCategories = [for (final c in (j['photoCategories'] as List? ?? const [])) PhotoCat.fromJson(c)],
        floors = [for (final f in (j['photoFloors'] as List? ?? const [])) Floor(f['id'], f['label'])],
        patterns = [for (final p in (j['fillPatterns'] as List? ?? const [])) FillPatternDef.fromJson(p)],
        materials = [for (final m in (j['materials'] as List? ?? const [])) MaterialDef.fromJson(m)],
        lineStyles = [for (final l in (j['lineStyles'] as List? ?? const [])) LineStyleDef.fromJson(l)],
        symbols = [for (final s in (j['symbols'] as List? ?? const [])) SymbolDef.fromJson(s)],
        unclassifiedLabel = (j['unclassified'] as Map?)?['label'] ?? 'Unclassified';

  final int version;
  final List<PhotoCat> photoCategories;
  final List<Floor> floors;
  final List<FillPatternDef> patterns;
  final List<MaterialDef> materials;
  final List<LineStyleDef> lineStyles;
  final List<SymbolDef> symbols;
  final String unclassifiedLabel;

  static Catalog _current = Catalog.fromJson(const {});
  static Catalog get current => _current;
  static bool get loaded => _current.photoCategories.isNotEmpty;

  static void loadJson(String source) => _current = Catalog.fromJson(jsonDecode(source) as Map<String, dynamic>);

  /// Adopts the server's catalogue when it is at least as new as the bundled one.
  static void adopt(Object? server) {
    if (server is! Map) return;
    final c = Catalog.fromJson(Map<String, dynamic>.from(server));
    if (c.photoCategories.isNotEmpty && c.version >= _current.version) _current = c;
  }

  PhotoCat? category(String? id) => photoCategories.where((c) => c.id == id).firstOrNull;
  List<PhotoCat> get byReportOrder => [...photoCategories]..sort((a, b) => a.reportOrder.compareTo(b.reportOrder));
  MaterialDef? material(String? id) => materials.where((m) => m.id == id).firstOrNull;
  FillPatternDef? pattern(String? id) => patterns.where((p) => p.id == id).firstOrNull;
  LineStyleDef? lineStyle(String? id) => lineStyles.where((l) => l.id == id).firstOrNull;
  SymbolDef? symbol(String? id) => symbols.where((s) => s.id == id).firstOrNull;

  String floorLabel(String? id) {
    if (id == null) return '';
    final f = floors.where((f) => f.id == id).firstOrNull;
    if (f != null) return f.label;
    final m = RegExp(r'^FLOOR_(\d+)$').firstMatch(id);
    return m != null ? 'Floor ${m.group(1)}' : id;
  }

  /// "Kitchen · First floor · Master" style description of a photo's tag.
  String describe(String? categoryId, String? subId, String? floor, String? room) {
    final c = category(categoryId);
    return [c?.sub(subId)?.label, if (floor != null) floorLabel(floor), if (room != null && room.isNotEmpty) room].whereType<String>().join(' · ');
  }
}
