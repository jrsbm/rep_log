import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust to your package name

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> newWorkoutExercise() async {
    final exId = (await db.select(db.exercises).get()).first.id;
    final wId = await db
        .into(db.workouts)
        .insert(WorkoutsCompanion.insert(date: DateTime.now()));
    return db.into(db.workoutExercises).insert(WorkoutExercisesCompanion.insert(
        workoutId: wId, exerciseId: exId, position: 0));
  }

  test('seeds exercises on creation', () async {
    final all = await db.select(db.exercises).get();
    expect(all, isNotEmpty);
  });

  test('saves a set with and without RPE', () async {
    final weId = await newWorkoutExercise();

    await db.into(db.setEntries).insert(SetEntriesCompanion.insert(
        workoutExerciseId: weId,
        setNumber: 1,
        weight: const Value(100.0),
        reps: const Value(5),
        rpe: const Value(8.5)));
    await db.into(db.setEntries).insert(SetEntriesCompanion.insert(
        workoutExerciseId: weId,
        setNumber: 2,
        weight: const Value(100.0),
        reps: const Value(5)));

    final sets = await db.select(db.setEntries).get();
    expect(sets[0].rpe, 8.5);
    expect(sets[1].rpe, isNull);
  });

  test('rejects RPE outside 1-10', () async {
    final weId = await newWorkoutExercise();

    expect(
      () => db.into(db.setEntries).insert(SetEntriesCompanion.insert(
          workoutExerciseId: weId,
          setNumber: 1,
          weight: const Value(100.0),
          reps: const Value(5),
          rpe: const Value(11))),
      throwsA(anything),
    );
  });

  test('a timed set needs no weight or reps', () async {
    final weId = await newWorkoutExercise();

    await db.into(db.setEntries).insert(SetEntriesCompanion.insert(
        workoutExerciseId: weId,
        setNumber: 1,
        durationSeconds: const Value(90)));

    final set = (await db.select(db.setEntries).get()).single;
    expect(set.weight, isNull);
    expect(set.reps, isNull);
    expect(set.durationSeconds, 90);
  });

  test('seeding adds cardio exercises with the cardio type', () async {
    final running = await (db.select(db.exercises)
          ..where((e) => e.name.equals('Treadmill')))
        .getSingle();
    expect(running.trackingType, 'cardio');
    expect(running.muscleGroup, 'Cardio');
  });
}