import 'package:drift/drift.dart';
import '../database.dart';
import '../search_utils.dart';

const muscleGroups = ['Chest', 'Back', 'Shoulders', 'Legs', 'Biceps', 'Triceps', 'Core'];

class DuplicateExerciseException implements Exception {
  DuplicateExerciseException(this.name);
  final String name;
  @override
  String toString() => 'An exercise named "$name" already exists';
}

class ExerciseRepository {
  ExerciseRepository(this._db);
  final AppDatabase _db;

  /// Live list, sorted by muscle group then name, filtered by search text.
  Stream<List<Exercise>> watchAll({String query = ''}) {
    final q = _db.select(_db.exercises)
      ..orderBy([
        (e) => OrderingTerm.asc(e.muscleGroup),
        (e) => OrderingTerm.asc(e.name),
      ]);
    return q.watch().map(
      (rows) =>
          rows.where((e) => matchesExerciseQuery(e.name, query)).toList(),
    );
  }

  Future<void> addCustom(String name, String muscleGroup) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Name is required');

    final existing = await (_db.select(_db.exercises)
          ..where((e) => e.name.lower().equals(trimmed.toLowerCase())))
        .getSingleOrNull();
    if (existing != null) throw DuplicateExerciseException(trimmed);

    await _db.into(_db.exercises).insert(ExercisesCompanion.insert(
          name: trimmed,
          muscleGroup: muscleGroup,
          isCustom: const Value(true),
        ));
  }

  /// Deletes a custom exercise. Returns false if it's built in or already
  /// used in a logged workout (so history is never broken).
  Future<bool> deleteCustom(int id) async {
    final used = await (_db.select(_db.workoutExercises)
          ..where((w) => w.exerciseId.equals(id))
          ..limit(1))
        .get();
    if (used.isNotEmpty) return false;

    final deleted = await (_db.delete(_db.exercises)
          ..where((e) => e.id.equals(id) & e.isCustom.equals(true)))
        .go();
    return deleted > 0;
  }
}