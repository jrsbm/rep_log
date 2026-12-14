import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/repositories/workout_repository.dart';

void main() {
  late AppDatabase db;
  late WorkoutRepository repo;
  late int benchId;
  late int squatId;

  Future<int> idOf(String name) async => (await (db.select(db.exercises)
            ..where((e) => e.name.equals(name)))
          .getSingle())
      .id;

  Future<int> workoutWithSets(
      DateTime date, int exerciseId, List<(double, int)> sets) async {
    final w = await repo.createWorkout(date);
    final we = await repo.addExercise(w, exerciseId);
    for (final s in sets) {
      await repo.addSet(we, weight: s.$1, reps: s.$2);
    }
    return w;
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = WorkoutRepository(db);
    benchId = await idOf('Bench Press');
    squatId = await idOf('Squat');
  });
  tearDown(() => db.close());

  test('exercises keep their order and sets are numbered', () async {
    final w = await repo.createWorkout();
    final bench = await repo.addExercise(w, benchId);
    await repo.addExercise(w, squatId);
    await repo.addSet(bench, weight: 100, reps: 5, rpe: 8);
    await repo.addSet(bench, weight: 100, reps: 4);

    final logged = await repo.watchLoggedExercises(w).first;
    expect(logged.map((l) => l.exercise.name), ['Bench Press', 'Squat']);
    expect(logged[0].sets.map((s) => s.setNumber), [1, 2]);
    expect(logged[0].sets[0].rpe, 8);
    expect(logged[0].sets[1].rpe, isNull);
    expect(logged[1].sets, isEmpty);
  });

  test('updateSet can clear RPE', () async {
    final w = await repo.createWorkout();
    final bench = await repo.addExercise(w, benchId);
    await repo.addSet(bench, weight: 100, reps: 5, rpe: 8);
    final set = (await repo.watchLoggedExercises(w).first).first.sets.first;

    await repo.updateSet(set.id, weight: 102.5, reps: 5, rpe: null);

    final updated = (await repo.watchLoggedExercises(w).first).first.sets.first;
    expect(updated.weight, 102.5);
    expect(updated.rpe, isNull);
  });

  test('deleteSet renumbers remaining sets', () async {
    final w = await workoutWithSets(
        DateTime.now(), benchId, [(100.0, 5), (100.0, 4), (100.0, 3)]);
    final sets = (await repo.watchLoggedExercises(w).first).first.sets;

    await repo.deleteSet(sets[0].id);

    final after = (await repo.watchLoggedExercises(w).first).first.sets;
    expect(after.map((s) => s.setNumber), [1, 2]);
    expect(after.map((s) => s.reps), [4, 3]);
  });

  test('removing an exercise deletes its sets', () async {
    final w = await workoutWithSets(DateTime.now(), benchId, [(100.0, 5)]);
    final entry = (await repo.watchLoggedExercises(w).first).first.entry;

    await repo.removeExercise(entry.id);

    expect(await db.select(db.setEntries).get(), isEmpty);
  });

  test('previousSets finds the latest other session that has sets', () async {
    await workoutWithSets(DateTime(2026, 1, 1), benchId, [(100.0, 5)]);
    final recent = await workoutWithSets(
        DateTime(2026, 2, 1), benchId, [(105.0, 5), (105.0, 4)]);
    final emptyLater = await repo.createWorkout(DateTime(2026, 3, 1));
    await repo.addExercise(emptyLater, benchId); // no sets, must be skipped
    final current = await repo.createWorkout();

    final prev = await repo.previousSets(benchId, current);
    expect(prev.map((s) => s.weight), [105, 105]);

    final beforeRecent = await repo.previousSets(benchId, recent);
    expect(beforeRecent.map((s) => s.weight), [100]);

    expect(await repo.previousSets(squatId, current), isEmpty);
  });
}