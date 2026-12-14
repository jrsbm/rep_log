import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../exercises/exercise_library_screen.dart';
import '../workout/workout_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todaysWorkoutProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('RepLog')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.fitness_center),
            label: Text(today == null
                ? 'Start workout'
                : "Continue today's workout"),
            onPressed: () => _openWorkout(context, ref, today),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.list),
            label: const Text('Exercise library'),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const ExerciseLibraryScreen()));
              ref.invalidate(exerciseSearchProvider);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openWorkout(
      BuildContext context, WidgetRef ref, Workout? today) async {
    final id =
        today?.id ?? await ref.read(workoutRepositoryProvider).createWorkout();
    if (!context.mounted) return;
    Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => WorkoutScreen(workoutId: id)));
  }
}