import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/repositories/workout_repository.dart';
import '../exercises/exercise_library_screen.dart';
import '../common/confirm_dialog.dart';

/// 100.0 -> "100", 82.5 -> "82.5"
String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';

/// Opens a workout; when you come back, removes it if nothing was logged.
Future<void> openWorkout(
    BuildContext context, WidgetRef ref, int workoutId) async {
  final repo = ref.read(workoutRepositoryProvider);
  await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkoutScreen(workoutId: workoutId)));
  await repo.deleteWorkoutIfEmpty(workoutId);
}

class WorkoutScreen extends ConsumerWidget {
  const WorkoutScreen({super.key, required this.workoutId});
  final int workoutId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workout = ref.watch(workoutProvider(workoutId)).value;
    final logged = ref.watch(loggedExercisesProvider(workoutId));

    return Scaffold(
      appBar: AppBar(
        title: Text(workout == null
            ? 'Workout'
            : DateFormat('EEE d MMM').format(workout.date)),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_calendar),
            tooltip: 'Change date',
            onPressed: workout == null
                ? null
                : () => _changeDate(context, ref, workout),
          ),
          PopupMenuButton<String>(
            onSelected: (_) => _deleteWorkout(context, ref),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'delete', child: Text('Delete workout')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addExercise(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Add exercise'),
      ),
      body: logged.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Something went wrong: $e')),
        data: (exercises) {
          if (exercises.isEmpty) {
            return const Center(
              child: Text('No exercises yet.\nTap "Add exercise" to start.',
                  textAlign: TextAlign.center),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            itemCount: exercises.length,
            itemBuilder: (_, i) => _ExerciseCard(
              key: ValueKey(exercises[i].entry.id),
              workoutId: workoutId,
              logged: exercises[i],
            ),
          );
        },
      ),
    );
  }

  Future<void> _addExercise(BuildContext context, WidgetRef ref) async {
    final picked = await Navigator.of(context).push<Exercise>(
      MaterialPageRoute(
        builder: (ctx) =>
            ExerciseLibraryScreen(onSelect: (ex) => Navigator.of(ctx).pop(ex)),
      ),
    );
    if (!context.mounted) return;
    if (picked == null) return;
    await ref.read(workoutRepositoryProvider).addExercise(workoutId, picked.id);
  }

    Future<void> _changeDate(
      BuildContext context, WidgetRef ref, Workout workout) async {
    final repo = ref.read(workoutRepositoryProvider);
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: workout.date.isAfter(now) ? now : workout.date,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked == null) return;
    final d = workout.date; // keep the time of day
    await repo.updateWorkoutDate(
        workoutId, DateTime(picked.year, picked.month, picked.day, d.hour, d.minute));
  }

  Future<void> _deleteWorkout(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(workoutRepositoryProvider);
    final ok = await confirmDialog(
      context,
      title: 'Delete this workout?',
      message: 'All its exercises and sets will be deleted.',
    );
    if (!ok || !context.mounted) return;
    Navigator.of(context).pop();
    await repo.deleteWorkout(workoutId);
  }
}

class _ExerciseCard extends ConsumerWidget {
  const _ExerciseCard(
      {super.key, required this.workoutId, required this.logged});
  final int workoutId;
  final LoggedExercise logged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final repo = ref.read(workoutRepositoryProvider);
    final previous = ref
            .watch(previousSetsProvider(
                (exerciseId: logged.exercise.id, workoutId: workoutId)))
            .value ??
        const <SetEntry>[];

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(logged.exercise.name,
                      style: theme.textTheme.titleMedium),
                ),
                PopupMenuButton<String>(
                  onSelected: (_) => _confirmRemove(context, repo),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'remove', child: Text('Remove exercise')),
                  ],
                ),
              ],
            ),
            if (previous.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 8),
                child: Text(
                  'Last time: ${previous.map((s) => '${_fmt(s.weight)}×${s.reps}').join(', ')}',
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            for (final set in logged.sets)
              ListTile(
                key: ValueKey(set.id),
                dense: true,
                contentPadding: const EdgeInsets.only(right: 8),
                leading: CircleAvatar(
                  radius: 14,
                  child: Text('${set.setNumber}',
                      style: const TextStyle(fontSize: 12)),
                ),
                title: Text('${_fmt(set.weight)} kg × ${set.reps}'),
                subtitle: set.rpe == null ? null : Text('RPE ${_fmt(set.rpe!)}'),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () => _showEditor(
                  context,
                  title: '${logged.exercise.name} · Set ${set.setNumber}',
                  weight: set.weight,
                  reps: set.reps,
                  rpe: set.rpe,
                  onSave: (w, r, rpe) =>
                      repo.updateSet(set.id, weight: w, reps: r, rpe: rpe),
                  onDelete: () => repo.deleteSet(set.id),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add set'),
                onPressed: () {
                  // Prefill: last set of this workout, else first set last time.
                  final seed = logged.sets.isNotEmpty
                      ? logged.sets.last
                      : (previous.isNotEmpty ? previous.first : null);
                  _showEditor(
                    context,
                    title:
                        '${logged.exercise.name} · Set ${logged.sets.length + 1}',
                    weight: seed?.weight,
                    reps: seed?.reps,
                    onSave: (w, r, rpe) => repo.addSet(logged.entry.id,
                        weight: w, reps: r, rpe: rpe),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemove(
      BuildContext context, WorkoutRepository repo) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove "${logged.exercise.name}"?'),
        content: const Text('Its sets in this workout will be deleted too.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) await repo.removeExercise(logged.entry.id);
  }
}

Future<void> _showEditor(
  BuildContext context, {
  required String title,
  double? weight,
  int? reps,
  double? rpe,
  required Future<void> Function(double weight, int reps, double? rpe) onSave,
  Future<void> Function()? onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SetEditorSheet(
      title: title,
      initialWeight: weight,
      initialReps: reps,
      initialRpe: rpe,
      onSave: onSave,
      onDelete: onDelete,
    ),
  );
}

class _SetEditorSheet extends StatefulWidget {
  const _SetEditorSheet({
    required this.title,
    required this.onSave,
    this.initialWeight,
    this.initialReps,
    this.initialRpe,
    this.onDelete,
  });

  final String title;
  final double? initialWeight;
  final int? initialReps;
  final double? initialRpe;
  final Future<void> Function(double weight, int reps, double? rpe) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_SetEditorSheet> createState() => _SetEditorSheetState();
}

class _SetEditorSheetState extends State<_SetEditorSheet> {
  late final _weight = TextEditingController(
      text: widget.initialWeight == null ? '' : _fmt(widget.initialWeight!));
  late final _reps =
      TextEditingController(text: widget.initialReps?.toString() ?? '');
  late final _rpe = TextEditingController(
      text: widget.initialRpe == null ? '' : _fmt(widget.initialRpe!));
  String? _error;

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    _rpe.dispose();
    super.dispose();
  }

  double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  void _fail(String message) => setState(() => _error = message);

  void _save() {
    final weight = _parse(_weight.text);
    final reps = int.tryParse(_reps.text.trim());
    final rpeText = _rpe.text.trim();
    final rpe = rpeText.isEmpty ? null : _parse(rpeText);

    if (weight == null || weight < 0) return _fail('Enter a valid weight');
    if (reps == null || reps < 1) return _fail('Enter the number of reps');
    if (rpeText.isNotEmpty && (rpe == null || rpe < 1 || rpe > 10)) {
      return _fail('RPE must be between 1 and 10');
    }
    widget.onSave(weight, reps, rpe);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            _StepperField(
                label: 'Weight (kg)', controller: _weight, step: 2.5, decimal: true),
            const SizedBox(height: 12),
            _StepperField(label: 'Reps', controller: _reps, step: 1),
            const SizedBox(height: 12),
            TextField(
              controller: _rpe,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'RPE (optional, 1–10)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (widget.onDelete != null)
                  TextButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete'),
                    onPressed: () {
                      widget.onDelete!();
                      Navigator.pop(context);
                    },
                  ),
                const Spacer(),
                FilledButton(onPressed: _save, child: const Text('Save')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StepperField extends StatelessWidget {
  const _StepperField({
    required this.label,
    required this.controller,
    required this.step,
    this.decimal = false,
  });

  final String label;
  final TextEditingController controller;
  final double step;
  final bool decimal;

  void _bump(double delta) {
    final current =
        double.tryParse(controller.text.trim().replaceAll(',', '.')) ?? 0;
    final next = (current + delta).clamp(0, 10000).toDouble();
    controller.text = _fmt(next);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton.filledTonal(
            icon: const Icon(Icons.remove), onPressed: () => _bump(-step)),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.numberWithOptions(decimal: decimal),
            decoration: InputDecoration(
                labelText: label, border: const OutlineInputBorder()),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
            icon: const Icon(Icons.add), onPressed: () => _bump(step)),
      ],
    );
  }
}