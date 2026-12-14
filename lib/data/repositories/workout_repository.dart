import 'dart:math';
import 'package:drift/drift.dart';
import '../database.dart';

/// One exercise within a workout, with its sets in order.
class LoggedExercise {
  LoggedExercise(this.entry, this.exercise);
  final WorkoutExercise entry;
  final Exercise exercise;
  final List<SetEntry> sets = [];
}

/// One row in the history list.
class WorkoutSummary {
  WorkoutSummary(this.workout);
  final Workout workout;
  final List<String> exerciseNames = [];
  int setCount = 0;
  double volume = 0; // sum of weight × reps, in kg
}

class WorkoutRepository {
  WorkoutRepository(this._db);
  final AppDatabase _db;

  Future<int> createWorkout([DateTime? date]) => _db
      .into(_db.workouts)
      .insert(WorkoutsCompanion.insert(date: date ?? DateTime.now()));

  Stream<Workout?> watchWorkout(int id) => (_db.select(_db.workouts)
      ..where((w) => w.id.equals(id)))
    .watchSingleOrNull();

  /// The most recent workout on the given calendar day, if any.
  Stream<Workout?> watchWorkoutOn(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final q = _db.select(_db.workouts)
      ..where((w) =>
          w.date.isBiggerOrEqualValue(start) & w.date.isSmallerThanValue(end))
      ..orderBy([(w) => OrderingTerm.desc(w.date)])
      ..limit(1);
    return q.watch().map((rows) => rows.isEmpty ? null : rows.first);
  }

  /// Exercises of a workout with their sets. One joined query, so the stream
  /// updates when exercises OR sets change.
  Stream<List<LoggedExercise>> watchLoggedExercises(int workoutId) {
    final we = _db.workoutExercises;
    final query = _db.select(we).join([
      innerJoin(_db.exercises, _db.exercises.id.equalsExp(we.exerciseId)),
      leftOuterJoin(
          _db.setEntries, _db.setEntries.workoutExerciseId.equalsExp(we.id)),
    ])
      ..where(we.workoutId.equals(workoutId))
      ..orderBy([
        OrderingTerm.asc(we.position),
        OrderingTerm.asc(_db.setEntries.setNumber),
      ]);

    return query.watch().map((rows) {
      final byId = <int, LoggedExercise>{};
      for (final row in rows) {
        final entry = row.readTable(we);
        final logged = byId.putIfAbsent(
            entry.id, () => LoggedExercise(entry, row.readTable(_db.exercises)));
        final set = row.readTableOrNull(_db.setEntries);
        if (set != null) logged.sets.add(set);
      }
      return byId.values.toList();
    });
  }

  Future<int> addExercise(int workoutId, int exerciseId) async {
    final existing = await (_db.select(_db.workoutExercises)
          ..where((w) => w.workoutId.equals(workoutId)))
        .get();
    final next =
        existing.isEmpty ? 0 : existing.map((w) => w.position).reduce(max) + 1;
    return _db.into(_db.workoutExercises).insert(
        WorkoutExercisesCompanion.insert(
            workoutId: workoutId, exerciseId: exerciseId, position: next));
  }

  /// Removes the exercise and (via cascade) its sets.
  Future<void> removeExercise(int workoutExerciseId) =>
      (_db.delete(_db.workoutExercises)
            ..where((w) => w.id.equals(workoutExerciseId)))
          .go();

  Future<void> addSet(
    int workoutExerciseId, {
    required double weight,
    required int reps,
    double? rpe,
    String? note,
  }) {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.setEntries)
            ..where((s) => s.workoutExerciseId.equals(workoutExerciseId)))
          .get();
      final next =
          existing.isEmpty ? 1 : existing.map((s) => s.setNumber).reduce(max) + 1;
      await _db.into(_db.setEntries).insert(SetEntriesCompanion.insert(
            workoutExerciseId: workoutExerciseId,
            setNumber: next,
            weight: weight,
            reps: reps,
            rpe: Value.absentIfNull(rpe),
            note: Value.absentIfNull(note),
          ));
    });
  }

  Future<void> updateSet(int setId,
      {required double weight, required int reps, double? rpe}) {
    return (_db.update(_db.setEntries)..where((s) => s.id.equals(setId))).write(
      SetEntriesCompanion(
          weight: Value(weight), reps: Value(reps), rpe: Value(rpe)),
    );
  }

  /// Deletes a set and renumbers the rest so numbers stay 1, 2, 3...
  Future<void> deleteSet(int setId) {
    return _db.transaction(() async {
      final set = await (_db.select(_db.setEntries)
            ..where((s) => s.id.equals(setId)))
          .getSingleOrNull();
      if (set == null) return;
      await (_db.delete(_db.setEntries)..where((s) => s.id.equals(setId))).go();

      final rest = await (_db.select(_db.setEntries)
            ..where((s) => s.workoutExerciseId.equals(set.workoutExerciseId))
            ..orderBy([(s) => OrderingTerm.asc(s.setNumber)]))
          .get();
      for (var i = 0; i < rest.length; i++) {
        if (rest[i].setNumber != i + 1) {
          await (_db.update(_db.setEntries)
                ..where((s) => s.id.equals(rest[i].id)))
              .write(SetEntriesCompanion(setNumber: Value(i + 1)));
        }
      }
    });
  }

  /// Sets from the most recent other workout where this exercise has logged
  /// sets (used for "last time" hints and prefilling).
  Future<List<SetEntry>> previousSets(
      int exerciseId, int excludingWorkoutId) async {
    final we = _db.workoutExercises;
    final q = _db.select(_db.setEntries).join([
      innerJoin(we, we.id.equalsExp(_db.setEntries.workoutExerciseId)),
      innerJoin(_db.workouts, _db.workouts.id.equalsExp(we.workoutId)),
    ])
      ..where(we.exerciseId.equals(exerciseId) &
          _db.workouts.id.isNotValue(excludingWorkoutId))
      ..orderBy([
        OrderingTerm.desc(_db.workouts.date),
        OrderingTerm.desc(we.id),
      ])
      ..limit(1);

    final row = await q.getSingleOrNull();
    if (row == null) return [];
    final weId = row.readTable(we).id;
    return (_db.select(_db.setEntries)
          ..where((s) => s.workoutExerciseId.equals(weId))
          ..orderBy([(s) => OrderingTerm.asc(s.setNumber)]))
        .get();
  }

  /// All workouts, newest first, with exercise names and totals.
  Stream<List<WorkoutSummary>> watchSummaries() {
    final w = _db.workouts;
    final we = _db.workoutExercises;
    final s = _db.setEntries;
    final query = _db.select(w).join([
      leftOuterJoin(we, we.workoutId.equalsExp(w.id)),
      leftOuterJoin(_db.exercises, _db.exercises.id.equalsExp(we.exerciseId)),
      leftOuterJoin(s, s.workoutExerciseId.equalsExp(we.id)),
    ])
      ..orderBy([
        OrderingTerm.desc(w.date),
        OrderingTerm.desc(w.id),
        OrderingTerm.asc(we.position),
      ]);

    return query.watch().map((rows) {
      final byId = <int, WorkoutSummary>{};
      final seenEntries = <int>{};
      for (final row in rows) {
        final workout = row.readTable(w);
        final summary =
            byId.putIfAbsent(workout.id, () => WorkoutSummary(workout));

        final entry = row.readTableOrNull(we);
        if (entry != null && seenEntries.add(entry.id)) {
          final exercise = row.readTableOrNull(_db.exercises);
          if (exercise != null) summary.exerciseNames.add(exercise.name);
        }

        final set = row.readTableOrNull(s);
        if (set != null) {
          summary.setCount++;
          summary.volume += set.weight * set.reps;
        }
      }
      return byId.values.toList();
    });
  }

  Future<void> updateWorkoutDate(int id, DateTime date) =>
      (_db.update(_db.workouts)..where((w) => w.id.equals(id)))
          .write(WorkoutsCompanion(date: Value(date)));

  /// Deletes the workout; its exercises and sets go with it (cascade).
  Future<void> deleteWorkout(int id) =>
      (_db.delete(_db.workouts)..where((w) => w.id.equals(id))).go();

  /// Deletes the workout only if it has no exercises.
  Future<void> deleteWorkoutIfEmpty(int id) async {
    final entries = await (_db.select(_db.workoutExercises)
          ..where((w) => w.workoutId.equals(id))
          ..limit(1))
        .get();
    if (entries.isEmpty) await deleteWorkout(id);
  }
}