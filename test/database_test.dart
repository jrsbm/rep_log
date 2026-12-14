import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust to your package name

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('seeds exercises on creation', () async {
    final all = await db.select(db.exercises).get();
    expect(all, isNotEmpty);
  });

  test('saves a set with and without RPE', () async {
    final exId = (await db.select(db.exercises).get()).first.id;
    final wId = await db.into(db.workouts)
        .insert(WorkoutsCompanion.insert(date: DateTime.now()));
    final weId = await db.into(db.workoutExercises).insert(
        WorkoutExercisesCompanion.insert(
            workoutId: wId, exerciseId: exId, position: 0));

    await db.into(db.setEntries).insert(SetEntriesCompanion.insert(
        workoutExerciseId: weId, setNumber: 1, weight: 100, reps: 5,
        rpe: const Value(8.5)));
    await db.into(db.setEntries).insert(SetEntriesCompanion.insert(
        workoutExerciseId: weId, setNumber: 2, weight: 100, reps: 5));

    final sets = await db.select(db.setEntries).get();
    expect(sets[0].rpe, 8.5);
    expect(sets[1].rpe, isNull);
  });

  test('rejects RPE outside 1-10', () async {
    final exId = (await db.select(db.exercises).get()).first.id;
    final wId = await db.into(db.workouts)
        .insert(WorkoutsCompanion.insert(date: DateTime.now()));
    final weId = await db.into(db.workoutExercises).insert(
        WorkoutExercisesCompanion.insert(
            workoutId: wId, exerciseId: exId, position: 0));

    expect(
      () => db.into(db.setEntries).insert(SetEntriesCompanion.insert(
          workoutExerciseId: weId, setNumber: 1, weight: 100, reps: 5,
          rpe: const Value(11))),
      throwsA(anything),
    );
  });
}