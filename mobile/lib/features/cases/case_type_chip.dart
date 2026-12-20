import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/theme.dart';

/// Pill in the case type's colour (set by the administrator on the web portal).
class CaseTypeChip extends StatelessWidget {
  const CaseTypeChip(this.type, {super.key, this.dense = false});
  final CaseTypeInfo type;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = Color(type.colorValue);
    return Container(
      key: ValueKey('case-type-${type.code}'),
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 2 : 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999), border: Border.all(color: c.withValues(alpha: 0.4))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Flexible(child: Text(type.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: AppFonts.body, fontSize: dense ? 11 : 12, fontWeight: FontWeight.w600, color: Color.lerp(c, Colors.black, 0.25)))),
      ]),
    );
  }
}
