import 'dart:math';
import 'package:drift/drift.dart';
import '../database.dart';
import '../exercise_types.dart';
import '../import_models.dart';

/// The values of one set, as entered in the editor.
class SetValues {
  const SetValues({
    this.weight,
    this.reps,
    this.durationSeconds,
    this.distanceMeters,
    this.rpe,
    this.kind = SetKind.normal,
  });
  final double? weight;
  final int? reps;
  final int? durationSeconds;
  final double? distanceMeters;
  final double? rpe;
  final SetKind kind;
}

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
  int repCount = 0;
  int setCount = 0;
  double volume = 0; // sum of weight × reps in kg (assisted sets excluded)
}

/// All sets of one exercise in one workout (for progress tracking).
class ExerciseSession {
  ExerciseSession(this.workoutId, this.date);
  final int workoutId;
  final DateTime date;
  final List<SetEntry> sets = [];
}

/// An exercise with all its sessions (workouts that have sets for it).
class ExerciseHistory {
  ExerciseHistory(this.exercise);
  final Exercise exercise;
  final List<ExerciseSession> sessions = [];
}

/// Everything in the database, for exporting.
class ExportData {
  const ExportData({
    required this.exercises,
    required this.workouts,
    required this.entries,
    required this.sets,
  });
  final List<Exercise> exercises;
  final List<Workout> workouts;
  final List<WorkoutExercise> entries;
  final List<SetEntry> sets;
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
        final exercise = row.readTableOrNull(_db.exercises);

        final entry = row.readTableOrNull(we);
        if (entry != null && seenEntries.add(entry.id) && exercise != null) {
          summary.exerciseNames.add(exercise.name);
        }

        final set = row.readTableOrNull(s);
        if (set != null && !set.isWarmup) {
          summary.setCount++;
          if (set.reps != null) summary.repCount += set.reps!;
          if (set.weight != null &&
              set.reps != null &&
              exercise?.type != TrackingType.assistedReps) {
            summary.volume += set.weight! * set.reps!;
          }
        }
      }
      return byId.values.toList();
    });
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
        OrderingTerm.asc(_db.setEntries.id),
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

  /// Adds an exercise to a workout. With [supersetWith], it is placed right
  /// after the superset that exercise belongs to and linked to it.
  Future<int> addExercise(int workoutId, int exerciseId, {int? supersetWith}) {
    return _db.transaction(() async {
      final entries = await (_db.select(_db.workoutExercises)
            ..where((w) => w.workoutId.equals(workoutId))
            ..orderBy([
              (w) => OrderingTerm.asc(w.position),
              (w) => OrderingTerm.asc(w.id),
            ]))
          .get();

      var position =
          entries.isEmpty ? 0 : entries.map((w) => w.position).reduce(max) + 1;
      var linked = false;

      final anchor = supersetWith == null
          ? -1
          : entries.indexWhere((w) => w.id == supersetWith);
      if (anchor >= 0) {
        // Go to the last exercise of the superset the anchor is part of.
        var last = anchor;
        while (last + 1 < entries.length &&
            entries[last + 1].supersetWithPrevious) {
          last++;
        }
        position = entries[last].position + 1;
        linked = true;
        // Make room by moving everything after it down one place.
        await (_db.update(_db.workoutExercises)
              ..where((w) =>
                  w.workoutId.equals(workoutId) &
                  w.position.isBiggerOrEqualValue(position)))
            .write(WorkoutExercisesCompanion.custom(
          position: _db.workoutExercises.position + const Constant(1),
        ));
      }

      return _db.into(_db.workoutExercises).insert(
          WorkoutExercisesCompanion.insert(
              workoutId: workoutId,
              exerciseId: exerciseId,
              position: position,
              supersetWithPrevious: Value(linked)));
    });
  }

  /// Removes the exercise and (via cascade) its sets. If it was the first
  /// exercise of a superset, the next one becomes the first.
  Future<void> removeExercise(int workoutExerciseId) {
    return _db.transaction(() async {
      final entry = await (_db.select(_db.workoutExercises)
            ..where((w) => w.id.equals(workoutExerciseId)))
          .getSingleOrNull();
      if (entry == null) return;

      final next = await (_db.select(_db.workoutExercises)
            ..where((w) =>
                w.workoutId.equals(entry.workoutId) &
                w.position.isBiggerThanValue(entry.position))
            ..orderBy([(w) => OrderingTerm.asc(w.position)])
            ..limit(1))
          .getSingleOrNull();

      await (_db.delete(_db.workoutExercises)
            ..where((w) => w.id.equals(workoutExerciseId)))
          .go();

      if (!entry.supersetWithPrevious &&
          next != null &&
          next.supersetWithPrevious) {
        await (_db.update(_db.workoutExercises)
              ..where((w) => w.id.equals(next.id)))
            .write(const WorkoutExercisesCompanion(
                supersetWithPrevious: Value(false)));
      }
    });
  }

  /// Takes the exercise out of its superset (the ones after it stay linked
  /// to each other).
  Future<void> unlinkSuperset(int workoutExerciseId) =>
      (_db.update(_db.workoutExercises)
            ..where((w) => w.id.equals(workoutExerciseId)))
          .write(const WorkoutExercisesCompanion(
              supersetWithPrevious: Value(false)));

  /// Sets the note of an exercise within a workout. Empty clears it.
  Future<void> updateExerciseNote(int workoutExerciseId, String? note) {
    final trimmed = note?.trim();
    return (_db.update(_db.workoutExercises)
          ..where((w) => w.id.equals(workoutExerciseId)))
        .write(WorkoutExercisesCompanion(
      note: Value(trimmed == null || trimmed.isEmpty ? null : trimmed),
    ));
  }

  /// Adds a set. Sets are numbered per side, so left 1, 2, 3 and right 1, 2, 3.
  Future<void> addSet(
    int workoutExerciseId, {
    double? weight,
    int? reps,
    int? durationSeconds,
    double? distanceMeters,
    double? rpe,
    Side? side,
    SetKind kind = SetKind.normal,
    String? note,
  }) {
    return _db.transaction(() async {
      final sideMatch = side == null
          ? _db.setEntries.side.isNull()
          : _db.setEntries.side.equals(side.name);
      final existing = await (_db.select(_db.setEntries)
            ..where((s) =>
                s.workoutExerciseId.equals(workoutExerciseId) & sideMatch))
          .get();
      final next = existing.isEmpty
          ? 1
          : existing.map((s) => s.setNumber).reduce(max) + 1;

      await _db.into(_db.setEntries).insert(SetEntriesCompanion.insert(
            workoutExerciseId: workoutExerciseId,
            setNumber: next,
            weight: Value(weight),
            reps: Value(reps),
            durationSeconds: Value(durationSeconds),
            distanceMeters: Value(distanceMeters),
            rpe: Value(rpe),
            side: Value(side?.name),
            kind: Value(kind.name),
            note: Value(note),
          ));
    });
  }

  /// Replaces the values of a set (null clears a value).
  Future<void> updateSet(
    int setId, {
    double? weight,
    int? reps,
    int? durationSeconds,
    double? distanceMeters,
    double? rpe,
    SetKind kind = SetKind.normal,
  }) {
    return (_db.update(_db.setEntries)..where((s) => s.id.equals(setId))).write(
      SetEntriesCompanion(
        weight: Value(weight),
        reps: Value(reps),
        durationSeconds: Value(durationSeconds),
        distanceMeters: Value(distanceMeters),
        rpe: Value(rpe),
        kind: Value(kind.name),
      ),
    );
  }

  /// Deletes a set and renumbers the remaining sets of the same side.
  Future<void> deleteSet(int setId) {
    return _db.transaction(() async {
      final set = await (_db.select(_db.setEntries)
            ..where((s) => s.id.equals(setId)))
          .getSingleOrNull();
      if (set == null) return;
      await (_db.delete(_db.setEntries)..where((s) => s.id.equals(setId))).go();

      final sideMatch = set.side == null
          ? _db.setEntries.side.isNull()
          : _db.setEntries.side.equals(set.side!);
      final rest = await (_db.select(_db.setEntries)
            ..where((s) =>
                s.workoutExerciseId.equals(set.workoutExerciseId) & sideMatch)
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
          ..orderBy([
            (s) => OrderingTerm.asc(s.setNumber),
            (s) => OrderingTerm.asc(s.id),
          ]))
        .get();
  }

  /// Moves the workout to another day; the end time moves with it.
  Future<void> updateWorkoutDate(int id, DateTime date) {
    return _db.transaction(() async {
      final workout = await (_db.select(_db.workouts)
            ..where((w) => w.id.equals(id)))
          .getSingleOrNull();
      if (workout == null) return;

      final end = workout.endedAt;
      await (_db.update(_db.workouts)..where((w) => w.id.equals(id))).write(
        WorkoutsCompanion(
          date: Value(date),
          endedAt: end == null
              ? const Value<DateTime?>.absent()
              : Value<DateTime?>(end.add(date.difference(workout.date))),
        ),
      );
    });
  }

  Future<void> updateWorkoutTitle(int id, String? title) {
    final trimmed = title?.trim();
    return (_db.update(_db.workouts)..where((w) => w.id.equals(id))).write(
      WorkoutsCompanion(
          title: Value(trimmed == null || trimmed.isEmpty ? null : trimmed)),
    );
  }

  /// The start of a workout is its [Workouts.date] (date and time).
  Future<void> updateWorkoutStart(int id, DateTime start) =>
      (_db.update(_db.workouts)..where((w) => w.id.equals(id)))
          .write(WorkoutsCompanion(date: Value(start)));

  Future<void> updateWorkoutEnd(int id, DateTime? end) =>
      (_db.update(_db.workouts)..where((w) => w.id.equals(id)))
          .write(WorkoutsCompanion(endedAt: Value(end)));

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

  /// Every workout in which this exercise has sets, oldest first.
  Stream<List<ExerciseSession>> watchExerciseSessions(int exerciseId) {
    final we = _db.workoutExercises;
    final query = _db.select(_db.setEntries).join([
      innerJoin(we, we.id.equalsExp(_db.setEntries.workoutExerciseId)),
      innerJoin(_db.workouts, _db.workouts.id.equalsExp(we.workoutId)),
    ])
      ..where(we.exerciseId.equals(exerciseId))
      ..orderBy([
        OrderingTerm.asc(_db.workouts.date),
        OrderingTerm.asc(_db.workouts.id),
        OrderingTerm.asc(we.id),
        OrderingTerm.asc(_db.setEntries.setNumber),
      ]);

    return query.watch().map((rows) {
      final byWorkout = <int, ExerciseSession>{};
      for (final row in rows) {
        final workout = row.readTable(_db.workouts);
        final session = byWorkout.putIfAbsent(
            workout.id, () => ExerciseSession(workout.id, workout.date));
        session.sets.add(row.readTable(_db.setEntries));
      }
      return byWorkout.values.toList();
    });
  }

  /// Every exercise that has logged sets, each with its sessions oldest first.
  Stream<List<ExerciseHistory>> watchExerciseHistories() {
    final we = _db.workoutExercises;
    final query = _db.select(_db.setEntries).join([
      innerJoin(we, we.id.equalsExp(_db.setEntries.workoutExerciseId)),
      innerJoin(_db.workouts, _db.workouts.id.equalsExp(we.workoutId)),
      innerJoin(_db.exercises, _db.exercises.id.equalsExp(we.exerciseId)),
    ])
      ..orderBy([
        OrderingTerm.asc(_db.workouts.date),
        OrderingTerm.asc(_db.workouts.id),
        OrderingTerm.asc(we.id),
        OrderingTerm.asc(_db.setEntries.setNumber),
      ]);

    return query.watch().map((rows) {
      final byExercise = <int, ExerciseHistory>{};
      final sessions = <(int, int), ExerciseSession>{};
      for (final row in rows) {
        final exercise = row.readTable(_db.exercises);
        final workout = row.readTable(_db.workouts);
        final history = byExercise.putIfAbsent(
            exercise.id, () => ExerciseHistory(exercise));
        final session = sessions.putIfAbsent((exercise.id, workout.id), () {
          final created = ExerciseSession(workout.id, workout.date);
          history.sessions.add(created);
          return created;
        });
        session.sets.add(row.readTable(_db.setEntries));
      }
      return byExercise.values.toList();
    });
  }

  /// A consistent snapshot of all data, oldest workouts first.
  Future<ExportData> loadExportData() {
    return _db.transaction(() async {
      final exercises = await _db.select(_db.exercises).get();
      final workouts = await (_db.select(_db.workouts)
            ..orderBy([
              (w) => OrderingTerm.asc(w.date),
              (w) => OrderingTerm.asc(w.id),
            ]))
          .get();
      final entries = await (_db.select(_db.workoutExercises)
            ..orderBy([
              (e) => OrderingTerm.asc(e.workoutId),
              (e) => OrderingTerm.asc(e.position),
            ]))
          .get();
      final sets = await (_db.select(_db.setEntries)
            ..orderBy([
              (s) => OrderingTerm.asc(s.workoutExerciseId),
              (s) => OrderingTerm.asc(s.setNumber),
              (s) => OrderingTerm.asc(s.id),
            ]))
          .get();
      return ExportData(
          exercises: exercises, workouts: workouts, entries: entries, sets: sets);
    });
  }

    /// Adds exercises and workouts in one transaction: all or nothing.
  /// Exercises are matched by name (ignoring case); existing ones are untouched.
  Future<void> importDrafts({
    required List<ExerciseDraft> newExercises,
    required List<WorkoutDraft> workouts,
  }) {
    return _db.transaction(() async {
      final ids = {
        for (final e in await _db.select(_db.exercises).get())
          e.name.toLowerCase(): e.id,
      };

      for (final e in newExercises) {
        if (ids.containsKey(e.name.toLowerCase())) continue;
        ids[e.name.toLowerCase()] =
            await _db.into(_db.exercises).insert(ExercisesCompanion.insert(
                  name: e.name,
                  muscleGroup: e.muscleGroup,
                  isCustom: const Value(true),
                  trackingType: Value(e.type.name),
                  isUnilateral: Value(e.isUnilateral && e.type.hasSets),
                  notes: Value(e.notes),
                ));
      }

      for (final w in workouts) {
        final workoutId = await _db.into(_db.workouts).insert(
            WorkoutsCompanion.insert(
                date: w.date,
                title: Value(w.title),
                endedAt: Value(w.endedAt)));

                var position = 0;
        EntryDraft? previous;
        for (final entry in w.entries) {
          final exerciseId = ids[entry.exerciseName.toLowerCase()];
          if (exerciseId == null) {
            throw StateError('Unknown exercise "${entry.exerciseName}"');
          }
          final linked = previous != null &&
              entry.supersetGroup != null &&
              entry.supersetGroup == previous.supersetGroup;
          previous = entry;

          final entryId = await _db.into(_db.workoutExercises).insert(
              WorkoutExercisesCompanion.insert(
                  workoutId: workoutId,
                  exerciseId: exerciseId,
                  position: position++,
                  note: Value(entry.note),
                  supersetWithPrevious: Value(linked)));

          // Sets are numbered per side, in file order.
          final counters = <String?, int>{};
          for (final s in entry.sets) {
            final number = (counters[s.side?.name] ?? 0) + 1;
            counters[s.side?.name] = number;
            await _db.into(_db.setEntries).insert(SetEntriesCompanion.insert(
                  workoutExerciseId: entryId,
                  setNumber: number,
                  weight: Value(s.weight),
                  reps: Value(s.reps),
                  durationSeconds: Value(s.durationSeconds),
                  distanceMeters: Value(s.distanceMeters),
                  rpe: Value(s.rpe),
                  side: Value(s.side?.name),
                  kind: Value(s.kind.name),
                ));
          }
        }
      }
    });
  }
}