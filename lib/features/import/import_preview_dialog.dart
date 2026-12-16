import 'package:material_ui/material_ui.dart';

import 'import_service.dart';

String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// Shows what an import would do. Pops true if the user confirms.
class ImportPreviewDialog extends StatelessWidget {
  const ImportPreviewDialog({super.key, required this.preview});
  final ImportPreview preview;

  List<Widget> _bullets(List<String> items, {int max = 8}) => [
        for (final item in items.take(max))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('• $item'),
          ),
        if (items.length > max) Text('…and ${items.length - max} more'),
      ];

  @override
  Widget build(BuildContext context) {
    final errors = preview.plan.errors;
    final String title = 'Import from Excel';
    final List<Widget> content;
    final List<Widget> actions;

    if (errors.isNotEmpty) {
      content = [
        const Text(
            'Nothing was imported. Please fix these problems in the file and try again:'),
        const SizedBox(height: 8),
        ..._bullets(errors),
      ];
      actions = [
        FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close')),
      ];
    } else if (preview.isEmpty) {
      content = [
        Text(preview.duplicateCount > 0
            ? 'Nothing new to import. '
                '${_plural(preview.duplicateCount, 'workout is', 'workouts are')} already in your log.'
            : 'The file contains nothing to import.'),
        if (preview.warnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          ..._bullets(preview.warnings, max: 3),
        ],
      ];
      actions = [
        FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close')),
      ];
    } else {
      content = [
        if (preview.newWorkouts.isNotEmpty)
          Text('• ${_plural(preview.newWorkouts.length, 'new workout', 'new workouts')} '
              '(${_plural(preview.setCount, 'set', 'sets')})'),
        if (preview.newExercises.isNotEmpty)
          Text('• ${_plural(preview.newExercises.length, 'new exercise', 'new exercises')}'),
        if (preview.duplicateCount > 0)
          Text('• ${_plural(preview.duplicateCount, 'workout', 'workouts')} '
              'already in your log will be skipped'),
        if (preview.warnings.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Notes:'),
          const SizedBox(height: 4),
          ..._bullets(preview.warnings, max: 3),
        ],
      ];
      actions = [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import')),
      ];
    }

    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: content,
        ),
      ),
      actions: actions,
    );
  }
}