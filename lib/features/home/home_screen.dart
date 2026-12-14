import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../workout/workout_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todaysWorkoutProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('RepLog')),
      body: Center(
        child: FilledButton.icon(
          icon: const Icon(Icons.fitness_center),
          label: Text(
              today == null ? 'Start workout' : "Continue today's workout"),
          onPressed: () async {
            final repo = ref.read(workoutRepositoryProvider);
            final id = today?.id ?? await repo.createWorkout();
            if (!context.mounted) return;
            await openWorkout(context, ref, id);
          },
        ),
      ),
    );
  }
}