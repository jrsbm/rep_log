import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../../data/providers.dart';
import '../../data/repositories/workout_repository.dart';
import '../common/confirm_dialog.dart';
import '../common/format.dart';
import '../exercises/exercise_library_screen.dart';
import '../progress/exercise_progress_screen.dart';
import 'set_suggestion.dart';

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
          // Item 0 is the header; then the exercises (or a hint if none).
          final bodyCount = exercises.isEmpty ? 1 : exercises.length;
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            itemCount: bodyCount + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return workout == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _WorkoutHeader(
                            key: ValueKey(workout.id), workout: workout),
                      );
              }
              if (exercises.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.only(top: 48),
                  child: Center(
                    child: Text('No exercises yet.\nTap "Add exercise" to start.',
                        textAlign: TextAlign.center),
                  ),
                );
              }
              final index = i - 1;
              return _ExerciseCard(
                key: ValueKey(exercises[index].entry.id),
                workoutId: workoutId,
                logged: exercises[index],
                linkedAbove:
                    index > 0 && exercises[index].entry.supersetWithPrevious,
                linkedBelow: index + 1 < exercises.length &&
                    exercises[index + 1].entry.supersetWithPrevious,
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _addExercise(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(workoutRepositoryProvider);
    final picked = await _pickExercise(context);
    if (picked == null) return;
    await repo.addExercise(workoutId, picked.id);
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
    await repo.updateWorkoutDate(workoutId,
        DateTime(picked.year, picked.month, picked.day, d.hour, d.minute));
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

Future<Exercise?> _pickExercise(BuildContext context) {
  return Navigator.of(context).push<Exercise>(
    MaterialPageRoute(
      builder: (ctx) =>
          ExerciseLibraryScreen(onSelect: (ex) => Navigator.of(ctx).pop(ex)),
    ),
  );
}

// ------------------------------------------------------------ header

/// Title, start time and end time of the workout.
class _WorkoutHeader extends ConsumerStatefulWidget {
  const _WorkoutHeader({super.key, required this.workout});
  final Workout workout;

  @override
  ConsumerState<_WorkoutHeader> createState() => _WorkoutHeaderState();
}

class _WorkoutHeaderState extends ConsumerState<_WorkoutHeader> {
  late final WorkoutRepository _repo;
  late final TextEditingController _title;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(workoutRepositoryProvider);
    _title = TextEditingController(text: widget.workout.title ?? '');
  }

  @override
  void dispose() {
    // Don't lose a title typed just before leaving the screen.
    final timer = _debounce;
    if (timer != null && timer.isActive) {
      timer.cancel();
      _repo.updateWorkoutTitle(widget.workout.id, _title.text);
    }
    _title.dispose();
    super.dispose();
  }

  void _onTitleChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600),
        () => _repo.updateWorkoutTitle(widget.workout.id, text));
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickStart() async {
    final w = widget.workout;
    final picked = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(w.date));
    if (picked == null || !mounted) return;

    final start =
        DateTime(w.date.year, w.date.month, w.date.day, picked.hour, picked.minute);
    final end = w.endedAt;
    if (end != null && !end.isAfter(start)) {
      _snack('The start time must be before the end time.');
      return;
    }
    await _repo.updateWorkoutStart(w.id, start);
  }

  Future<void> _pickEnd() async {
    final w = widget.workout;
    final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(w.endedAt ?? DateTime.now()));
    if (picked == null || !mounted) return;

    final end =
        DateTime(w.date.year, w.date.month, w.date.day, picked.hour, picked.minute);
    if (!end.isAfter(w.date)) {
      _snack('The end time must be after the start time.');
      return;
    }
    await _repo.updateWorkoutEnd(w.id, end);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workout;
    final end = w.endedAt;
    final theme = Theme.of(context);

    String? duration;
    if (end != null) {
      final minutes = end.difference(w.date).inMinutes;
      duration = minutes >= 60
          ? '${minutes ~/ 60} h ${minutes % 60} min'
          : '$minutes min';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Title',
            hintText: 'e.g. Push day',
            border: OutlineInputBorder(),
          ),
          onChanged: _onTitleChanged,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child:
                  _TimeField(label: 'Start', value: w.date, onTap: _pickStart),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _TimeField(
                label: 'End',
                value: end,
                onTap: _pickEnd,
                onClear:
                    end == null ? null : () => _repo.updateWorkoutEnd(w.id, null),
              ),
            ),
          ],
        ),
        if (duration != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text('Duration: $duration',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
      ],
    );
  }
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final v = value;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: onClear == null
              ? const Icon(Icons.schedule)
              : IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Clear',
                  onPressed: onClear,
                ),
        ),
        child: Text(v == null ? 'Not set' : DateFormat('HH:mm').format(v)),
      ),
    );
  }
}

// ------------------------------------------------------ exercise card

class _ExerciseCard extends ConsumerWidget {
  const _ExerciseCard({
    super.key,
    required this.workoutId,
    required this.logged,
    required this.linkedAbove,
    required this.linkedBelow,
  });
  final int workoutId;
  final LoggedExercise logged;

  /// In a superset with the card above / below.
  final bool linkedAbove;
  final bool linkedBelow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final repo = ref.read(workoutRepositoryProvider);
    final type = logged.exercise.type;
    final sided = logged.exercise.isUnilateral && type.hasSets;

    final previous = type.hasSets
        ? (ref
                .watch(previousSetsProvider(
                    (exerciseId: logged.exercise.id, workoutId: workoutId)))
                .value ??
            const <SetEntry>[])
        : const <SetEntry>[];

    final exerciseNote = logged.exercise.notes ?? '';
    final sessionNote = logged.entry.note ?? '';
    final muted = theme.colorScheme.onSurfaceVariant;
    final inSuperset = linkedAbove || linkedBelow;

    final lefts =
        logged.sets.where((s) => s.side == Side.left.name).toList();
    final rights =
        logged.sets.where((s) => s.side == Side.right.name).toList();
    // Sets without a side: normal exercises, or logged before it was sided.
    final plain = sided
        ? logged.sets.where((s) => s.side == null).toList()
        : logged.sets;
    final pairRows = max(lefts.length, rights.length);

    final plainLabels = setLabels(plain);
    final leftLabels = setLabels(lefts);
    final rightLabels = setLabels(rights);
    String plainLabel(SetEntry s) {
      final base = plainLabels[s.id] ?? '';
      final tag = s.sideEnum?.short; // only if the exercise isn't sided now
      return tag == null ? base : '$tag $base';
    }

    const radius = Radius.circular(12);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: linkedAbove ? Radius.zero : radius,
        bottom: linkedBelow ? Radius.zero : radius,
      ),
    );

    // The one row of buttons at the bottom of the card.
    final supersetButton = IconButton(
      icon: const Icon(Icons.add_link),
      tooltip: 'Add superset exercise',
      onPressed: () => _addSuperset(context, repo),
    );
    final progressButton = IconButton(
      icon: const Icon(Icons.bar_chart),
      tooltip: 'Progress',
      onPressed: () => _openProgress(context),
    );
    final Widget actions;
    if (!type.hasSets) {
      actions = Row(children: [supersetButton]);
    } else if (sided) {
      actions = Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add left'),
            onPressed: () => _openAdd(context, repo, previous, Side.left),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [supersetButton, progressButton],
          ),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add right'),
            onPressed: () => _openAdd(context, repo, previous, Side.right),
          ),
        ],
      );
    } else {
      actions = Row(
        children: [
          IconButton.filledTonal(
            icon: const Icon(Icons.add),
            tooltip: 'Add set',
            onPressed: () => _openAdd(context, repo, previous, null),
          ),
          supersetButton,
          progressButton,
        ],
      );
    }

    return Card(
      margin: EdgeInsets.only(bottom: linkedBelow ? 0 : 12),
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: inSuperset
              ? Border(
                  left: BorderSide(color: theme.colorScheme.tertiary, width: 4))
              : null,
        ),
        child: Column(
          children: [
            if (linkedAbove) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (linkedBelow && !linkedAbove)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('SUPERSET',
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: theme.colorScheme.tertiary)),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(logged.exercise.name,
                            style: theme.textTheme.titleMedium),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (action) {
                          if (action == 'note') _editNote(context, repo);
                          if (action == 'unlink') {
                            repo.unlinkSuperset(logged.entry.id);
                          }
                          if (action == 'remove') _confirmRemove(context, repo);
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                              value: 'note',
                              child: Text(sessionNote.isEmpty
                                  ? 'Add note'
                                  : 'Edit note')),
                          if (linkedAbove)
                            const PopupMenuItem(
                                value: 'unlink',
                                child: Text('Remove from superset')),
                          const PopupMenuItem(
                              value: 'remove', child: Text('Remove exercise')),
                        ],
                      ),
                    ],
                  ),
                  if (exerciseNote.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4, right: 8),
                      child: Text(exerciseNote,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: muted, fontStyle: FontStyle.italic)),
                    ),
                  if (previous.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4, right: 8),
                      child: Text(
                        'Last time: ${previous.map((s) => formatSetWithSide(s, type)).join(', ')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                  if (sessionNote.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 4),
                      child: InkWell(
                        onTap: () => _editNote(context, repo),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(sessionNote),
                        ),
                      ),
                    )
                  else if (!type.hasSets)
                    TextButton.icon(
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Add note'),
                      onPressed: () => _editNote(context, repo),
                    ),
                  if (type.hasSets) ...[
                    for (final set in plain)
                      SizedBox(
                        width: double.infinity,
                        child: _SetTile(
                          key: ValueKey(set.id),
                          set: set,
                          type: type,
                          label: plainLabel(set),
                          alignEnd: false,
                          onTap: () => _openEdit(context, repo, set),
                        ),
                      ),
                    if (sided)
                      for (var i = 0; i < pairRows; i++)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: i < lefts.length
                                  ? _SetTile(
                                      key: ValueKey(lefts[i].id),
                                      set: lefts[i],
                                      type: type,
                                      label: leftLabels[lefts[i].id] ?? '',
                                      alignEnd: false,
                                      onTap: () =>
                                          _openEdit(context, repo, lefts[i]),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            Expanded(
                              child: i < rights.length
                                  ? _SetTile(
                                      key: ValueKey(rights[i].id),
                                      set: rights[i],
                                      type: type,
                                      label: rightLabels[rights[i].id] ?? '',
                                      alignEnd: true,
                                      onTap: () =>
                                          _openEdit(context, repo, rights[i]),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                  ],
                  actions,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openProgress(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ExerciseProgressScreen(exercise: logged.exercise)));
  }

  void _openAdd(BuildContext context, WorkoutRepository repo,
      List<SetEntry> previous, Side? side) {
    final other = side == null
        ? null
        : (side == Side.left ? Side.right : Side.left);
    bool on(SetEntry s, Side? x) => s.side == x?.name;

    // Values for a new set of the given kind, copied from the same set
    // last time or from the other side.
    SetValues? suggest(SetKind kind) {
      final suggestion = suggestSet(
        kind: kind,
        current: logged.sets.where((s) => on(s, side)).toList(),
        otherSideCurrent: other == null
            ? const []
            : logged.sets.where((s) => on(s, other)).toList(),
        previous: previous.where((s) => on(s, side)).toList(),
        previousOtherSide: other == null
            ? const []
            : previous.where((s) => on(s, other)).toList(),
      );
      return suggestion == null
          ? null
          : SetValues(
              weight: suggestion.weight,
              reps: suggestion.reps,
              durationSeconds: suggestion.durationSeconds,
              distanceMeters: suggestion.distanceMeters,
            );
    }

    final sideName = side == null ? '' : '${side.label.toLowerCase()} ';
    _showEditor(
      context,
      title: '${logged.exercise.name} · New ${sideName}set',
      type: logged.exercise.type,
      initial: suggest(SetKind.normal),
      suggest: suggest,
      onSave: (v) => repo.addSet(
        logged.entry.id,
        weight: v.weight,
        reps: v.reps,
        durationSeconds: v.durationSeconds,
        distanceMeters: v.distanceMeters,
        rpe: v.rpe,
        side: side,
        kind: v.kind,
      ),
    );
  }

  void _openEdit(BuildContext context, WorkoutRepository repo, SetEntry set) {
    final side = set.sideEnum;
    final sideName = side == null ? '' : '${side.label.toLowerCase()} ';

    _showEditor(
      context,
      title: '${logged.exercise.name} · Edit ${sideName}set',
      type: logged.exercise.type,
      initial: SetValues(
        weight: set.weight,
        reps: set.reps,
        durationSeconds: set.durationSeconds,
        distanceMeters: set.distanceMeters,
        rpe: set.rpe,
        kind: set.kindEnum,
      ),
      onSave: (v) => repo.updateSet(
        set.id,
        weight: v.weight,
        reps: v.reps,
        durationSeconds: v.durationSeconds,
        distanceMeters: v.distanceMeters,
        rpe: v.rpe,
        kind: v.kind,
      ),
      onDelete: () => repo.deleteSet(set.id),
    );
  }

  Future<void> _addSuperset(BuildContext context, WorkoutRepository repo) async {
    final picked = await _pickExercise(context);
    if (picked == null) return;
    await repo.addExercise(workoutId, picked.id, supersetWith: logged.entry.id);
  }

  Future<void> _editNote(BuildContext context, WorkoutRepository repo) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(
        title: 'Note · ${logged.exercise.name}',
        initial: logged.entry.note ?? '',
      ),
    );
    if (result != null) await repo.updateExerciseNote(logged.entry.id, result);
  }

  Future<void> _confirmRemove(
      BuildContext context, WorkoutRepository repo) async {
    final ok = await confirmDialog(
      context,
      title: 'Remove "${logged.exercise.name}"?',
      message: 'Its sets and note in this workout will be deleted too.',
      confirmLabel: 'Remove',
    );
    if (ok) await repo.removeExercise(logged.entry.id);
  }
}

/// One set: its label ("1", "Warm up", "3D") on the left, then the values.
/// Right-side sets are pushed to the right edge.
class _SetTile extends StatelessWidget {
  const _SetTile({
    super.key,
    required this.set,
    required this.type,
    required this.label,
    required this.alignEnd,
    required this.onTap,
  });

  final SetEntry set;
  final TrackingType type;
  final String label;
  final bool alignEnd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final kind = set.kindEnum;

    final labelColor = switch (kind) {
      SetKind.normal => muted,
      SetKind.warmup => muted,
      SetKind.drop => theme.colorScheme.tertiary,
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisAlignment:
              alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            SizedBox(
              width: 44,
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: labelColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatSet(set, type),
                    style: theme.textTheme.bodyLarge?.copyWith(
                        color: kind == SetKind.warmup ? muted : null),
                  ),
                  if (set.rpe != null)
                    Text('RPE ${fmtNum(set.rpe!)}',
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.title, required this.initial});
  final String title;
  final String initial;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 3,
        maxLines: null,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text),
            child: const Text('Save')),
      ],
    );
  }
}

// ------------------------------------------------------- set editor

Future<void> _showEditor(
  BuildContext context, {
  required String title,
  required TrackingType type,
  required Future<void> Function(SetValues values) onSave,
  SetValues? initial,
  SetValues? Function(SetKind kind)? suggest,
  Future<void> Function()? onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SetEditorSheet(
      title: title,
      type: type,
      initial: initial,
      suggest: suggest,
      onSave: onSave,
      onDelete: onDelete,
    ),
  );
}

class _SetEditorSheet extends StatefulWidget {
  const _SetEditorSheet({
    required this.title,
    required this.type,
    required this.onSave,
    this.initial,
    this.suggest,
    this.onDelete,
  });

  final String title;
  final TrackingType type;
  final SetValues? initial;

  /// For new sets: the values to suggest for a set of the given kind. Used
  /// again when the user switches the kind before changing any value.
  final SetValues? Function(SetKind kind)? suggest;
  final Future<void> Function(SetValues values) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_SetEditorSheet> createState() => _SetEditorSheetState();
}

class _SetEditorSheetState extends State<_SetEditorSheet> {
  String _num(double? v) => v == null ? '' : fmtNum(v);

  late final _weight = TextEditingController(text: _num(widget.initial?.weight));
  late final _reps =
      TextEditingController(text: widget.initial?.reps?.toString() ?? '');
  late final _time = TextEditingController(
      text: widget.initial?.durationSeconds == null
          ? ''
          : formatDuration(widget.initial!.durationSeconds!));
  late final _distance = TextEditingController(
      text: widget.initial?.distanceMeters == null
          ? ''
          : fmtNum(widget.initial!.distanceMeters! /
              widget.type.distanceUnitMeters));
  late final _rpe = TextEditingController(text: _num(widget.initial?.rpe));
  late SetKind _kind = widget.initial?.kind ?? SetKind.normal;
  String? _error;

  // Has the user changed a value? (Then switching the kind keeps it.)
  bool _touched = false;
  bool _seeding = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_weight, _reps, _time, _distance]) {
      c.addListener(() {
        if (!_seeding) _touched = true;
      });
    }
  }

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    _time.dispose();
    _distance.dispose();
    _rpe.dispose();
    super.dispose();
  }

  void _fail(String message) => setState(() => _error = message);

  void _onKindChanged(SetKind kind) {
    setState(() => _kind = kind);
    final suggest = widget.suggest;
    if (suggest == null || _touched) return;
    final values = suggest(kind);
    if (values == null) return;

    _seeding = true;
    _weight.text = _num(values.weight);
    _reps.text = values.reps?.toString() ?? '';
    _time.text = values.durationSeconds == null
        ? ''
        : formatDuration(values.durationSeconds!);
    _distance.text = values.distanceMeters == null
        ? ''
        : fmtNum(values.distanceMeters! / widget.type.distanceUnitMeters);
    _seeding = false;
  }

  void _save() {
    final t = widget.type;
    double? weight;
    int? reps;
    int? seconds;
    double? meters;
    double? rpe;

    if (t.usesWeight) {
      final text = _weight.text.trim();
      if (text.isEmpty) {
        if (t.weightRequired) return _fail('Enter a weight');
      } else {
        weight = parseDecimal(text);
        if (weight == null || weight < 0) return _fail('Enter a valid weight');
      }
    }
    if (t.usesReps) {
      reps = int.tryParse(_reps.text.trim());
      if (reps == null || reps < 1) return _fail('Enter the number of reps');
    }
    if (t.usesTime) {
      final text = _time.text.trim();
      if (text.isNotEmpty) {
        seconds = parseDuration(text);
        if (seconds == null || seconds <= 0) {
          return _fail('Enter a time like 1:30');
        }
      }
    }
    if (t.usesDistance) {
      final text = _distance.text.trim();
      if (text.isNotEmpty) {
        final value = parseDecimal(text);
        if (value == null || value <= 0) return _fail('Enter a valid distance');
        meters = value * t.distanceUnitMeters;
      }
    }
    if (t.timeRequired && seconds == null) return _fail('Enter a time');
    if (t.distanceRequired && meters == null) return _fail('Enter a distance');
    if (t == TrackingType.cardio && seconds == null && meters == null) {
      return _fail('Enter a time or a distance');
    }
    if (t.usesRpe) {
      final text = _rpe.text.trim();
      if (text.isNotEmpty) {
        rpe = parseDecimal(text);
        if (rpe == null || rpe < 1 || rpe > 10) {
          return _fail('RPE must be between 1 and 10');
        }
      }
    }

    widget.onSave(SetValues(
      weight: weight,
      reps: reps,
      durationSeconds: seconds,
      distanceMeters: meters,
      rpe: rpe,
      kind: _kind,
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.type;
    final fields = <Widget>[
      if (t.usesWeight)
        _StepperField(label: t.weightLabel, controller: _weight, step: 2.5),
      if (t.usesReps)
        _StepperField(label: 'Reps', controller: _reps, step: 1),
      if (t.usesTime)
        _StepperField(
          label: t == TrackingType.cardio ? 'Time (m:ss, optional)' : 'Time (m:ss)',
          controller: _time,
          step: t == TrackingType.cardio ? 60 : 5,
          parse: (s) => parseDuration(s)?.toDouble(),
          format: (v) => formatDuration(v.round()),
          keyboard: TextInputType.datetime,
        ),
      if (t.usesDistance)
        _StepperField(
          label: t == TrackingType.cardio
              ? t.distanceLabel.replaceAll(')', ', optional)')
              : t.distanceLabel,
          controller: _distance,
          step: t.distanceInKm ? 0.5 : 10,
        ),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SegmentedButton<SetKind>(
              showSelectedIcon: false,
              segments: [
                for (final k in SetKind.values)
                  ButtonSegment(value: k, label: Text(k.label)),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => _onKindChanged(s.first),
            ),
            const SizedBox(height: 16),
            for (final field in fields) ...[field, const SizedBox(height: 12)],
            if (t.usesRpe)
              TextField(
                controller: _rpe,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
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

/// Accepts "82.5" and "82,5".
double? parseDecimal(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

class _StepperField extends StatelessWidget {
  const _StepperField({
    required this.label,
    required this.controller,
    required this.step,
    this.parse = parseDecimal,
    this.format = fmtNum,
    this.keyboard = const TextInputType.numberWithOptions(decimal: true),
  });

  final String label;
  final TextEditingController controller;
  final double step;
  final double? Function(String) parse;
  final String Function(double) format;
  final TextInputType keyboard;

  void _bump(double delta) {
    final current = parse(controller.text) ?? 0;
    final next = (current + delta).clamp(0, 1000000).toDouble();
    controller.text = format(next);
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
            keyboardType: keyboard,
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