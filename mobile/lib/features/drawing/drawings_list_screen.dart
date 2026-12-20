import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import 'drawing_model.dart';
import 'drawing_painter.dart';

class DrawingsListScreen extends ConsumerWidget {
  const DrawingsListScreen(this.caseId, {super.key});
  final String caseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(caseProvider(caseId));
    final c = async.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Property drawings')),
      floatingActionButton: c?.editable == true
          ? FloatingActionButton.extended(onPressed: () => context.push('/case/$caseId/drawings/new'), icon: const Icon(Icons.add), label: const Text('New drawing'))
          : null,
      body: async.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorView(e),
        data: (c) {
          if (c == null) return const EmptyState(icon: Icons.search_off, title: 'Case not found');
          if (c.drawings.isEmpty) return const EmptyState(icon: Icons.draw_outlined, title: 'No drawings yet', message: 'Sketch the plot boundary, rooms and sections, then enter measured lengths.');
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 320, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.9),
            itemCount: c.drawings.length,
            itemBuilder: (_, i) {
              final d = c.drawings[i];
              final doc = DrawingDoc.fromJson(d['data'] as Map?);
              final total = doc.totalBoundaryArea;
              return Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => context.push('/case/$caseId/drawings/${d['_localId']}'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: Container(color: Colors.white, child: _Thumb(doc))),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(d['name'] ?? 'Drawing', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(total == null ? 'Area: not computable yet' : 'Area: ${fmtNumber(total)} ${doc.areaUnit}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                        if (d['_state'] != 'synced') Padding(padding: const EdgeInsets.only(top: 4), child: SyncStateBadge(d['_state'])),
                      ]),
                    ),
                  ]),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.doc);
  final DrawingDoc doc;
  @override
  Widget build(BuildContext context) {
    if (doc.points.isEmpty) return const Center(child: Icon(Icons.draw_outlined, color: AppColors.border, size: 40));
    final b = doc.bounds.inflate(40);
    return FittedBox(child: SizedBox(width: b.width, height: b.height, child: CustomPaint(painter: _Offset(doc, b.topLeft))));
  }
}

class _Offset extends CustomPainter {
  _Offset(this.doc, this.origin);
  final DrawingDoc doc;
  final Offset origin;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(-origin.dx, -origin.dy);
    DrawingPainter(doc, showGrid: false).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_Offset old) => old.doc != doc;
}
