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

class SearchQuery extends Notifier<String> {
  @override
  String build() => '';
  void set(String value) => state = value;
}

final exerciseSearchProvider =
    NotifierProvider<SearchQuery, String>(SearchQuery.new);

final exercisesProvider = StreamProvider<List<Exercise>>((ref) {
  final query = ref.watch(exerciseSearchProvider);
  return ref.watch(exerciseRepositoryProvider).watchAll(query: query);
});

final workoutRepositoryProvider = Provider<WorkoutRepository>(
  (ref) => WorkoutRepository(ref.watch(databaseProvider)),
);

final todaysWorkoutProvider = StreamProvider<Workout?>(
  (ref) => ref.watch(workoutRepositoryProvider).watchWorkoutOn(DateTime.now()),
);

final workoutProvider = StreamProvider.family<Workout, int>(
  (ref, id) => ref.watch(workoutRepositoryProvider).watchWorkout(id),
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