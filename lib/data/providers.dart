import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'database.dart';
import 'repositories/exercise_repository.dart';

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