import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../../data/providers.dart';
import '../../data/repositories/exercise_repository.dart';
import '../progress/exercise_progress_screen.dart';

class ExerciseLibraryScreen extends ConsumerStatefulWidget {
  const ExerciseLibraryScreen({super.key, this.onSelect});

  /// If set, the screen acts as a picker.
  final void Function(Exercise exercise)? onSelect;

  @override
  ConsumerState<ExerciseLibraryScreen> createState() =>
      _ExerciseLibraryScreenState();
}

class _ExerciseLibraryScreenState extends ConsumerState<ExerciseLibraryScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final onSelect = widget.onSelect;
    final exercises = ref.watch(exercisesProvider(_query));

    return Scaffold(
      appBar: AppBar(
        title: Text(onSelect == null ? 'Exercises' : 'Pick an exercise'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              hintText: 'Search exercises',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addExercise,
        icon: const Icon(Icons.add),
        label: const Text('Custom'),
      ),
      body: exercises.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Something went wrong: $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('No exercises found'));
          }
          final rows = <Widget>[];
          String? currentGroup;
          for (final ex in list) {
            if (ex.muscleGroup != currentGroup) {
              currentGroup = ex.muscleGroup;
              rows.add(_GroupHeader(currentGroup));
            }
            rows.add(ListTile(
              key: ValueKey(ex.id),
              title: Text(ex.name),
              subtitle: _subtitle(ex),
              isThreeLine: (ex.notes ?? '').isNotEmpty,
                            trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onSelect == null && ex.type.hasSets)
                    IconButton(
                      icon: const Icon(Icons.show_chart),
                      tooltip: 'Progress',
                      onPressed: () => _openProgress(ex),
                    ),
                  if (ex.isCustom)
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete',
                      onPressed: () => _delete(ex),
                    ),
                ],
              ),
              onTap: onSelect == null ? () => _edit(ex) : () => onSelect(ex),
            ));
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: rows,
          );
        },
      ),
    );
  }

  Widget _subtitle(Exercise ex) {
    final info = [
      ex.type.label,
      if (ex.isUnilateral) 'single-sided',
    ].join(' · ');
    final notes = ex.notes ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(info),
        if (notes.isNotEmpty)
          Text(notes,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontStyle: FontStyle.italic)),
      ],
    );
  }

  Future<void> _addExercise() async {
    final form = await showDialog<_ExerciseForm>(
      context: context,
      builder: (_) => const _ExerciseDialog(),
    );
    if (form == null) return;

    try {
      await ref.read(exerciseRepositoryProvider).addCustom(
            form.name,
            form.group,
            type: form.type,
            isUnilateral: form.unilateral,
            notes: form.notes,
          );
    } on DuplicateExerciseException catch (e) {
      if (mounted) _snack(e.toString());
    }
  }

  Future<void> _edit(Exercise ex) async {
    final form = await showDialog<_ExerciseForm>(
      context: context,
      builder: (_) => _ExerciseDialog(initial: ex),
    );
    if (form == null) return;

    try {
      await ref.read(exerciseRepositoryProvider).updateExercise(
            ex.id,
            name: form.name,
            muscleGroup: form.group,
            type: form.type,
            isUnilateral: form.unilateral,
            notes: form.notes,
          );
    } on DuplicateExerciseException catch (e) {
      if (mounted) _snack(e.toString());
    }
  }

  Future<void> _delete(Exercise ex) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${ex.name}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;

    final ok = await ref.read(exerciseRepositoryProvider).deleteCustom(ex.id);
    if (!ok && mounted) {
      _snack('Can\'t delete: it\'s used in a logged workout');
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

    void _openProgress(Exercise ex) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ExerciseProgressScreen(exercise: ex)));
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(
          title.toUpperCase(),
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
      );
}

class _ExerciseForm {
  const _ExerciseForm(
      this.name, this.group, this.type, this.unilateral, this.notes);
  final String name;
  final String group;
  final TrackingType type;
  final bool unilateral;
  final String notes;
}

class _ExerciseDialog extends StatefulWidget {
  const _ExerciseDialog({this.initial});

  /// Null when adding a new exercise.
  final Exercise? initial;

  @override
  State<_ExerciseDialog> createState() => _ExerciseDialogState();
}

class _ExerciseDialogState extends State<_ExerciseDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _notes = TextEditingController(text: widget.initial?.notes ?? '');
  late String _group = widget.initial?.muscleGroup ?? muscleGroups.first;
  late TrackingType _type = widget.initial?.type ?? TrackingType.weightReps;
  late bool _unilateral = widget.initial?.isUnilateral ?? false;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // An old exercise may have a group that is no longer in the list.
    final groups =
        muscleGroups.contains(_group) ? muscleGroups : [...muscleGroups, _group];

    return AlertDialog(
      title: Text(widget.initial == null ? 'New exercise' : 'Edit exercise'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.initial == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _group,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Muscle group'),
              items: [
                for (final g in groups) DropdownMenuItem(value: g, child: Text(g)),
              ],
              onChanged: (v) => setState(() => _group = v ?? _group),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<TrackingType>(
              initialValue: _type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final t in TrackingType.values)
                  DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            if (_type.hasSets)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Single-sided'),
                subtitle: const Text('Log left and right separately'),
                value: _unilateral,
                onChanged: (v) => setState(() => _unilateral = v),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _notes,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                hintText: 'e.g. seat height 4',
              ),
            ),
            if (widget.initial != null) ...[
              const SizedBox(height: 12),
              Text(
                'Sets you already logged keep their values if you change the type.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(
                    context,
                    _ExerciseForm(_name.text, _group, _type,
                        _type.hasSets && _unilateral, _notes.text),
                  ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}