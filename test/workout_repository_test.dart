import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/repositories/workout_repository.dart';
import 'package:rep_log/data/exercise_types.dart';
import 'package:rep_log/data/repositories/exercise_repository.dart';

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

    test('summaries are newest first with set count and volume', () async {
    final older = await workoutWithSets(
        DateTime(2026, 1, 1), benchId, [(100.0, 5), (100.0, 5)]);
    final newer = await repo.createWorkout(DateTime(2026, 2, 1));
    final bench = await repo.addExercise(newer, benchId);
    await repo.addExercise(newer, squatId);
    await repo.addSet(bench, weight: 50, reps: 10);

    final list = await repo.watchSummaries().first;

    expect(list.map((s) => s.workout.id), [newer, older]);
    expect(list[0].exerciseNames, ['Bench Press', 'Squat']);
    expect(list[0].setCount, 1);
    expect(list[0].volume, 500);
    expect(list[1].setCount, 2);
    expect(list[1].volume, 1000);
  });

  test('an empty workout still appears in summaries', () async {
    await repo.createWorkout();
    final list = await repo.watchSummaries().first;
    expect(list.single.exerciseNames, isEmpty);
    expect(list.single.setCount, 0);
  });

  test('deleteWorkout removes exercises and sets too', () async {
    final w = await workoutWithSets(DateTime.now(), benchId, [(100.0, 5)]);

    await repo.deleteWorkout(w);

    expect(await repo.watchWorkout(w).first, isNull);
    expect(await db.select(db.workoutExercises).get(), isEmpty);
    expect(await db.select(db.setEntries).get(), isEmpty);
  });

  test('deleteWorkoutIfEmpty only deletes workouts without exercises', () async {
    final empty = await repo.createWorkout();
    final used = await workoutWithSets(DateTime.now(), benchId, [(100.0, 5)]);

    await repo.deleteWorkoutIfEmpty(empty);
    await repo.deleteWorkoutIfEmpty(used);

    expect(await repo.watchWorkout(empty).first, isNull);
    expect(await repo.watchWorkout(used).first, isNotNull);
  });

  test('updateWorkoutDate moves a workout to another day', () async {
    final w = await repo.createWorkout(DateTime(2026, 5, 1, 10, 30));
    await repo.updateWorkoutDate(w, DateTime(2026, 4, 28, 10, 30));

    expect((await repo.watchWorkout(w).first)!.date, DateTime(2026, 4, 28, 10, 30));
    expect(await repo.watchWorkoutOn(DateTime(2026, 4, 28)).first, isNotNull);
    expect(await repo.watchWorkoutOn(DateTime(2026, 5, 1)).first, isNull);
  });

  test('left and right sets are numbered separately', () async {
    final w = await repo.createWorkout();
    final we = await repo.addExercise(w, benchId);
    await repo.addSet(we, weight: 20, reps: 8, side: Side.left);
    await repo.addSet(we, weight: 20, reps: 8, side: Side.right);
    await repo.addSet(we, weight: 22.5, reps: 6, side: Side.left);

    final sets = (await repo.watchLoggedExercises(w).first).first.sets;
    expect(sets.where((s) => s.sideEnum == Side.left).map((s) => s.setNumber),
        [1, 2]);
    expect(sets.where((s) => s.sideEnum == Side.right).map((s) => s.setNumber),
        [1]);
  });

  test('deleting a set renumbers only its own side', () async {
    final w = await repo.createWorkout();
    final we = await repo.addExercise(w, benchId);
    await repo.addSet(we, weight: 20, reps: 8, side: Side.left);
    await repo.addSet(we, weight: 20, reps: 7, side: Side.left);
    await repo.addSet(we, weight: 20, reps: 8, side: Side.right);

    var sets = (await repo.watchLoggedExercises(w).first).first.sets;
    await repo.deleteSet(sets.firstWhere((s) => s.sideEnum == Side.left).id);

    sets = (await repo.watchLoggedExercises(w).first).first.sets;
    final left = sets.where((s) => s.sideEnum == Side.left).single;
    expect(left.setNumber, 1);
    expect(left.reps, 7);
    expect(sets.where((s) => s.sideEnum == Side.right).single.setNumber, 1);
  });

  test('time and distance sets are stored without weight or reps', () async {
    final w = await repo.createWorkout();
    final we = await repo.addExercise(w, benchId);
    await repo.addSet(we, durationSeconds: 1800, distanceMeters: 5000);

    final set = (await repo.watchLoggedExercises(w).first).first.sets.single;
    expect(set.weight, isNull);
    expect(set.reps, isNull);
    expect(set.durationSeconds, 1800);
    expect(set.distanceMeters, 5000);
  });

  test('assisted sets do not count towards history volume', () async {
    await ExerciseRepository(db)
        .addCustom('Assisted Pull-Up', 'Back', type: TrackingType.assistedReps);
    final assistedId = await idOf('Assisted Pull-Up');

    final w = await repo.createWorkout();
    final bench = await repo.addExercise(w, benchId);
    final assisted = await repo.addExercise(w, assistedId);
    await repo.addSet(bench, weight: 100, reps: 5);
    await repo.addSet(assisted, weight: 30, reps: 5);

    final summary = (await repo.watchSummaries().first).single;
    expect(summary.setCount, 2);
    expect(summary.volume, 500);
  });

  test('a note can be set and cleared per workout exercise', () async {
    final w = await repo.createWorkout();
    final we = await repo.addExercise(w, benchId);

    await repo.updateExerciseNote(we, '  felt heavy  ');
    expect((await repo.watchLoggedExercises(w).first).first.entry.note,
        'felt heavy');

    await repo.updateExerciseNote(we, '   ');
    expect((await repo.watchLoggedExercises(w).first).first.entry.note, isNull);
  });

  test('exercise sessions group sets by workout, oldest first', () async {
    final w1 = await workoutWithSets(DateTime(2026, 1, 1), benchId, [(100.0, 5)]);
    final w2 = await workoutWithSets(
        DateTime(2026, 2, 1), benchId, [(105.0, 5), (105.0, 4)]);
    await workoutWithSets(DateTime(2026, 3, 1), squatId, [(140.0, 5)]);
    final noSets = await repo.createWorkout(DateTime(2026, 4, 1));
    await repo.addExercise(noSets, benchId); // no sets, so not a session

    final sessions = await repo.watchExerciseSessions(benchId).first;

    expect(sessions.map((s) => s.workoutId), [w1, w2]);
    expect(sessions[1].sets.map((s) => s.reps), [5, 4]);
  });

    test('summaries count total reps', () async {
    await workoutWithSets(
        DateTime(2026, 1, 1), benchId, [(100.0, 5), (100.0, 4)]);
    final summary = (await repo.watchSummaries().first).single;
    expect(summary.repCount, 9);
  });

  test('exercise histories group sessions per exercise, oldest first', () async {
    final w1 = await workoutWithSets(DateTime(2026, 1, 1), benchId, [(100.0, 5)]);
    final w2 = await repo.createWorkout(DateTime(2026, 2, 1));
    final bench = await repo.addExercise(w2, benchId);
    final squat = await repo.addExercise(w2, squatId);
    await repo.addSet(bench, weight: 105, reps: 5);
    await repo.addSet(squat, weight: 140, reps: 5);

    final histories = await repo.watchExerciseHistories().first;

    final benchHistory = histories.singleWhere((h) => h.exercise.id == benchId);
    expect(benchHistory.sessions.map((s) => s.workoutId), [w1, w2]);
    final squatHistory = histories.singleWhere((h) => h.exercise.id == squatId);
    expect(squatHistory.sessions.single.sets.single.weight, 140);
  });

    test('sets are normal by default and warm-ups stay out of the totals', () async {
    final w = await repo.createWorkout(DateTime(2026, 5, 4));
    final we = await repo.addExercise(w, benchId);
    await repo.addSet(we, weight: 60, reps: 8, kind: SetKind.warmup);
    await repo.addSet(we, weight: 100, reps: 5);
    await repo.addSet(we, weight: 90, reps: 8, kind: SetKind.drop);

    final sets = (await repo.watchLoggedExercises(w).first).first.sets;
    expect(sets.map((s) => s.kindEnum),
        [SetKind.warmup, SetKind.normal, SetKind.drop]);

    final summary = (await repo.watchSummaries().first).single;
    expect(summary.setCount, 2); // the warm-up is not counted
    expect(summary.repCount, 13);
    expect(summary.volume, 100 * 5 + 90 * 8);
  });

  test('updateSet can change the set type', () async {
    final w = await repo.createWorkout();
    final we = await repo.addExercise(w, benchId);
    await repo.addSet(we, weight: 100, reps: 5);
    final set = (await repo.watchLoggedExercises(w).first).first.sets.single;

    await repo.updateSet(set.id, weight: 100, reps: 5, kind: SetKind.warmup);

    final updated = (await repo.watchLoggedExercises(w).first).first.sets.single;
    expect(updated.kindEnum, SetKind.warmup);
  });

  test('a superset exercise is inserted after its group and linked', () async {
    final w = await repo.createWorkout();
    final a = await repo.addExercise(w, benchId);
    final c = await repo.addExercise(w, squatId);
    final b = await repo.addExercise(w, squatId, supersetWith: a);
    final d = await repo.addExercise(w, benchId, supersetWith: a); // joins a+b

    final entries =
        (await repo.watchLoggedExercises(w).first).map((l) => l.entry).toList();
    expect(entries.map((e) => e.id), [a, b, d, c]);
    expect(entries.map((e) => e.supersetWithPrevious), [false, true, true, false]);
  });

  test('removing the first exercise of a superset keeps the rest linked', () async {
    final w = await repo.createWorkout();
    final a = await repo.addExercise(w, benchId);
    final b = await repo.addExercise(w, squatId, supersetWith: a);
    final d = await repo.addExercise(w, benchId, supersetWith: a);

    await repo.removeExercise(a);

    final entries =
        (await repo.watchLoggedExercises(w).first).map((l) => l.entry).toList();
    expect(entries.map((e) => e.id), [b, d]);
    expect(entries.map((e) => e.supersetWithPrevious), [false, true]);
  });

  test('removing a middle exercise keeps the chain, unlinking splits it', () async {
    final w = await repo.createWorkout();
    final a = await repo.addExercise(w, benchId);
    final b = await repo.addExercise(w, squatId, supersetWith: a);
    final d = await repo.addExercise(w, benchId, supersetWith: a);

    await repo.removeExercise(b);
    var entries =
        (await repo.watchLoggedExercises(w).first).map((l) => l.entry).toList();
    expect(entries.map((e) => e.supersetWithPrevious), [false, true]);

    await repo.unlinkSuperset(d);
    entries =
        (await repo.watchLoggedExercises(w).first).map((l) => l.entry).toList();
    expect(entries.map((e) => e.supersetWithPrevious), [false, false]);
  });
}