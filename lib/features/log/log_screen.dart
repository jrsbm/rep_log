import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/providers.dart';
import '../../data/repositories/workout_repository.dart';
import '../common/confirm_dialog.dart';
import '../workout/workout_screen.dart';
import '../export/export_service.dart';
import '../import/import_preview_dialog.dart';
import '../import/import_service.dart';

class LogScreen extends ConsumerWidget {
  const LogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaries = ref.watch(workoutSummariesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Log'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'export') _export(context, ref);
              if (action == 'import') _import(context, ref);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'export', child: Text('Export to Excel')),
              PopupMenuItem(value: 'import', child: Text('Import from Excel')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addWorkout(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Add new workout'),
      ),
      body: summaries.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Something went wrong: $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Text('No workouts yet.\nTap "Add new workout" to log one.',
                  textAlign: TextAlign.center),
            );
          }
          final rows = <Widget>[];
          String? currentMonth;
          for (final s in list) {
            final month = DateFormat('MMMM yyyy').format(s.workout.date);
            if (month != currentMonth) {
              currentMonth = month;
              rows.add(_MonthHeader(month));
            }
            rows.add(_WorkoutTile(key: ValueKey(s.workout.id), summary: s));
          }
          return ListView(
              padding: const EdgeInsets.only(bottom: 88), children: rows);
        },
      ),
    );
  }

  /// Starts a workout now and opens it.
  Future<void> _addWorkout(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(workoutRepositoryProvider);
    final id = await repo.createWorkout();
    if (!context.mounted) return;
    await openWorkout(context, ref, id);
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(exportServiceProvider);

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Preparing export…'),
        duration: Duration(minutes: 1),
      ));

    try {
      final file = await service.exportToFile();
      messenger.hideCurrentSnackBar();
      if (file == null) {
        messenger.showSnackBar(
            const SnackBar(content: Text('Nothing to export yet')));
        return;
      }
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: ExportService.mimeType)],
        title: 'RepLog export',
      ));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

    Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(importServiceProvider);

    try {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('Reading file…'),
          duration: Duration(minutes: 1),
        ));
      final preview = await service.pickAndPreview();
      messenger.hideCurrentSnackBar();
      if (preview == null || !context.mounted) return; // cancelled

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => ImportPreviewDialog(preview: preview),
      );
      if (confirmed != true) return;

      await service.apply(preview);
      messenger.showSnackBar(SnackBar(
        content: Text('Imported ${preview.newWorkouts.length} '
            '${preview.newWorkouts.length == 1 ? 'workout' : 'workouts'}'),
      ));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(
          title.toUpperCase(),
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      );
}

class _WorkoutTile extends ConsumerWidget {
  const _WorkoutTile({super.key, required this.summary});
  final WorkoutSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final w = summary.workout;

    final rawTitle = w.title;
    final title = (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : null;
    final dateText = DateFormat('EEE d MMM').format(w.date);
    final time = DateFormat('HH:mm');
    final end = w.endedAt;
    final timeText =
        end == null ? time.format(w.date) : '${time.format(w.date)}–${time.format(end)}';

    final names = summary.exerciseNames;
    final shown = names.take(3).join(', ');
    final extra = names.length > 3 ? ' +${names.length - 3}' : '';
    final statParts = [
      if (summary.setCount > 0) '${summary.setCount} sets',
      if (summary.volume > 0)
        '${NumberFormat.decimalPattern().format(summary.volume.round())} kg',
    ];
    final stats = statParts.isEmpty ? null : statParts.join(' · ');

    return ListTile(
      title: Text(title ?? dateText),
      isThreeLine: title != null || stats != null,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Text('$dateText · $timeText', style: theme.textTheme.bodySmall),
          Text(names.isEmpty ? 'Empty workout' : '$shown$extra',
              maxLines: 2, overflow: TextOverflow.ellipsis),
          if (stats != null) Text(stats, style: theme.textTheme.bodySmall),
        ],
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (_) => _delete(context, ref),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'delete', child: Text('Delete workout')),
        ],
      ),
      onTap: () => openWorkout(context, ref, w.id),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(workoutRepositoryProvider);
    final ok = await confirmDialog(
      context,
      title: 'Delete this workout?',
      message: 'All its exercises and sets will be deleted.',
    );
    if (ok) await repo.deleteWorkout(summary.workout.id);
  }
}