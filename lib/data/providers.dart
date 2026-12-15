import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'database.dart';
import 'repositories/exercise_repository.dart';
import 'repositories/workout_repository.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final exerciseRepositoryProvider = Provider<ExerciseRepository>(
  (ref) => ExerciseRepository(ref.watch(databaseProvider)),
);

final exercisesProvider =
    StreamProvider.autoDispose.family<List<Exercise>, String>(
  (ref, query) =>
      ref.watch(exerciseRepositoryProvider).watchAll(query: query),
);

final workoutRepositoryProvider = Provider<WorkoutRepository>(
  (ref) => WorkoutRepository(ref.watch(databaseProvider)),
);

final exerciseHistoriesProvider = StreamProvider<List<ExerciseHistory>>(
  (ref) => ref.watch(workoutRepositoryProvider).watchExerciseHistories(),
);

final workoutProvider = StreamProvider.family<Workout?, int>(
  (ref, id) => ref.watch(workoutRepositoryProvider).watchWorkout(id),
);

final workoutSummariesProvider = StreamProvider<List<WorkoutSummary>>(
  (ref) => ref.watch(workoutRepositoryProvider).watchSummaries(),
);

final loggedExercisesProvider =
    StreamProvider.family<List<LoggedExercise>, int>(
  (ref, workoutId) =>
      ref.watch(workoutRepositoryProvider).watchLoggedExercises(workoutId),
);

final previousSetsProvider = FutureProvider.autoDispose
    .family<List<SetEntry>, ({int exerciseId, int workoutId})>(
  (ref, args) => ref
      .watch(workoutRepositoryProvider)
      .previousSets(args.exerciseId, args.workoutId),
);

final exerciseSessionsProvider =
    StreamProvider.autoDispose.family<List<ExerciseSession>, int>(
  (ref, exerciseId) =>
      ref.watch(workoutRepositoryProvider).watchExerciseSessions(exerciseId),
);