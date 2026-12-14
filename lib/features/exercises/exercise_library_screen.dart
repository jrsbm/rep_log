import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/repositories/exercise_repository.dart';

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
          // The list is already sorted by group, so insert a header
          // whenever the group changes.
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
              trailing: ex.isCustom
                  ? IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete',
                      onPressed: () => _delete(ex),
                    )
                  : null,
              onTap: onSelect == null ? null : () => onSelect(ex),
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

  Future<void> _addExercise() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _AddExerciseDialog(),
    );
    if (result == null) return;

    try {
      await ref
          .read(exerciseRepositoryProvider)
          .addCustom(result.$1, result.$2);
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

class _AddExerciseDialog extends StatefulWidget {
  const _AddExerciseDialog();

  @override
  State<_AddExerciseDialog> createState() => _AddExerciseDialogState();
}

class _AddExerciseDialogState extends State<_AddExerciseDialog> {
  final _name = TextEditingController();
  String _group = muscleGroups.first;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New exercise'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _group,
            decoration: const InputDecoration(labelText: 'Muscle group'),
            items: [
              for (final g in muscleGroups)
                DropdownMenuItem(value: g, child: Text(g)),
            ],
            onChanged: (v) => setState(() => _group = v ?? _group),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, (_name.text, _group)),
          child: const Text('Add'),
        ),
      ],
    );
  }
}