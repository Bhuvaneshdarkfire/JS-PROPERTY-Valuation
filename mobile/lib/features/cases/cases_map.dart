import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../location/location_widgets.dart';
import 'case_card.dart';

/// All site pins from the office on one map (only cases whose property has
/// coordinates; nothing is guessed). Tap a pin to see that case.
class CasesMap extends ConsumerStatefulWidget {
  const CasesMap(this.cases, {super.key});
  final List<WorkingCase> cases;

  @override
  ConsumerState<CasesMap> createState() => _CasesMapState();
}

class _CasesMapState extends ConsumerState<CasesMap> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final pinned = widget.cases.where((c) => c.assignedLat != null && c.assignedLng != null).toList();
    final missing = widget.cases.length - pinned.length;
    final selected = pinned.where((c) => c.id == _selected).firstOrNull;
    if (pinned.isEmpty) {
      return ListView(children: [
        const SizedBox(height: 60),
        EmptyState(
          icon: Icons.location_off_outlined,
          title: 'No site pins yet',
          message: widget.cases.isEmpty ? 'No cases match these filters.' : 'The office has not added a map location to ${widget.cases.length == 1 ? 'this case' : 'these cases'}.',
        ),
      ]);
    }
    return Stack(children: [
      Positioned.fill(
        child: PropertyMap(
          key: ValueKey(pinned.map((c) => c.id).join()),
          tiles: ref.watch(mapTilesProvider),
          points: [
            for (final c in pinned) MapPoint(MapPointKind.assigned, c.assignedLat!, c.assignedLng!, id: c.id, label: c.applicantName ?? c.title, selected: c.id == _selected),
          ],
          onTapPoint: (p) => setState(() => _selected = p.id),
        ),
      ),
      Positioned(
        left: 12,
        top: 10,
        child: Pill(
          missing == 0 ? '${pinned.length} site${pinned.length == 1 ? '' : 's'}' : '${pinned.length} on map · $missing without pin',
          icon: Icons.location_on,
          bg: const Color(0xF2FFFFFF),
          fg: AppColors.graphite,
        ),
      ),
      if (selected != null)
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: Stack(children: [
            ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45), child: SingleChildScrollView(child: CaseCard(selected))),
            Positioned(
              right: 4,
              top: 4,
              child: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => setState(() => _selected = null)),
            ),
          ]),
        )
      else
        const Positioned(
          left: 0,
          right: 0,
          bottom: 14,
          child: Center(child: Pill('Tap a pin to see the case', icon: Icons.touch_app_outlined, bg: AppColors.graphite, fg: Colors.white)),
        ),
    ]);
  }
}
