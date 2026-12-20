import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';

/// Loads a case once and hands it to a form builder. Forms initialise their
/// controllers from this snapshot so later rebuilds don't overwrite typing.
class CaseLoader extends ConsumerStatefulWidget {
  const CaseLoader({super.key, required this.caseId, required this.title, required this.builder});
  final String caseId;
  final String title;
  final Widget Function(WorkingCase c) builder;

  @override
  ConsumerState<CaseLoader> createState() => _CaseLoaderState();
}

class _CaseLoaderState extends ConsumerState<CaseLoader> {
  WorkingCase? _case;

  @override
  Widget build(BuildContext context) {
    if (_case != null) return widget.builder(_case!);
    final async = ref.watch(caseProvider(widget.caseId));
    return async.when(
      loading: () => Scaffold(appBar: AppBar(title: Text(widget.title)), body: const SkeletonList(count: 6, height: 56)),
      error: (e, _) => Scaffold(appBar: AppBar(title: Text(widget.title)), body: ErrorView(e)),
      data: (c) {
        if (c == null) return Scaffold(appBar: AppBar(title: Text(widget.title)), body: const EmptyState(icon: Icons.search_off, title: 'Case not found'));
        _case = c;
        return widget.builder(c);
      },
    );
  }
}

/// Unsaved-changes guard for forms.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.dirty, required this.child});
  final bool dirty;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !dirty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await confirm(context, 'Discard changes?', 'You have unsaved changes on this form.', ok: 'Discard', destructive: true)) {
            if (context.mounted) Navigator.of(context).pop();
          }
        },
        child: child,
      );
}
