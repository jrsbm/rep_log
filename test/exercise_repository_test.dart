import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/repositories/exercise_repository.dart';

void main() {
  late AppDatabase db;
  late ExerciseRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = ExerciseRepository(db);
  });
  tearDown(() => db.close());

  test('search filters by name, case-insensitively', () async {
    final results = await repo.watchAll(query: 'bench').first;
    expect(results, isNotEmpty);
    expect(results.every((e) => e.name.toLowerCase().contains('bench')), true);
  });

  test('adds a custom exercise', () async {
    await repo.addCustom('  Zercher Squat ', 'Legs');
    final results = await repo.watchAll(query: 'zercher').first;
    expect(results.single.name, 'Zercher Squat');
    expect(results.single.isCustom, true);
  });

  test('rejects duplicates regardless of case', () async {
    expect(() => repo.addCustom('bench press', 'Chest'),
        throwsA(isA<DuplicateExerciseException>()));
  });

  test('cannot delete built-in exercises', () async {
    final builtIn = (await repo.watchAll().first).first;
    expect(await repo.deleteCustom(builtIn.id), false);
  });

  test('deletes an unused custom exercise', () async {
    await repo.addCustom('Zercher Squat', 'Legs');
    final id = (await repo.watchAll(query: 'zercher').first).single.id;
    expect(await repo.deleteCustom(id), true);
  });

  test('cannot delete a custom exercise used in a workout', () async {
    await repo.addCustom('Zercher Squat', 'Legs');
    final id = (await repo.watchAll(query: 'zercher').first).single.id;
    final wId = await db.into(db.workouts).insert(
        WorkoutsCompanion.insert(date: DateTime.now()));
    await db.into(db.workoutExercises).insert(
        WorkoutExercisesCompanion.insert(
            workoutId: wId, exerciseId: id, position: 0));
    expect(await repo.deleteCustom(id), false);
  });
}