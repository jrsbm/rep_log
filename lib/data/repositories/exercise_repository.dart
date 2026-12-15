import 'package:drift/drift.dart';
import '../database.dart';
import '../exercise_types.dart';
import '../search_utils.dart';

const muscleGroups = ['Chest', 'Back', 'Shoulders', 'Legs', 'Biceps', 'Triceps', 'Core', 'Cardio'];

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

  String? _cleanNote(String? note) {
    final trimmed = note?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<bool> _nameTaken(String name, {int? exceptId}) async {
    final existing = await (_db.select(_db.exercises)
          ..where((e) => e.name.lower().equals(name.toLowerCase())))
        .get();
    return existing.any((e) => e.id != exceptId);
  }

  Future<void> addCustom(
    String name,
    String muscleGroup, {
    TrackingType type = TrackingType.weightReps,
    bool isUnilateral = false,
    String? notes,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Name is required');
    if (await _nameTaken(trimmed)) throw DuplicateExerciseException(trimmed);

    await _db.into(_db.exercises).insert(ExercisesCompanion.insert(
          name: trimmed,
          muscleGroup: muscleGroup,
          isCustom: const Value(true),
          trackingType: Value(type.name),
          isUnilateral: Value(isUnilateral && type.hasSets),
          notes: Value(_cleanNote(notes)),
        ));
  }

  /// Edits any exercise. Existing sets are never changed: they are displayed
  /// from the values they contain, whatever the exercise's type is now.
  Future<void> updateExercise(
    int id, {
    required String name,
    required String muscleGroup,
    required TrackingType type,
    required bool isUnilateral,
    String? notes,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Name is required');
    if (await _nameTaken(trimmed, exceptId: id)) {
      throw DuplicateExerciseException(trimmed);
    }

    await (_db.update(_db.exercises)..where((e) => e.id.equals(id))).write(
      ExercisesCompanion(
        name: Value(trimmed),
        muscleGroup: Value(muscleGroup),
        trackingType: Value(type.name),
        isUnilateral: Value(isUnilateral && type.hasSets),
        notes: Value(_cleanNote(notes)),
      ),
    );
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