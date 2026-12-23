import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/exercise_types.dart';
import 'package:rep_log/data/import_models.dart';
import 'package:rep_log/data/repositories/exercise_repository.dart';
import 'package:rep_log/data/repositories/workout_repository.dart';
import 'package:rep_log/features/export/workbook_builder.dart';
import 'package:rep_log/features/import/import_service.dart';
import 'package:rep_log/features/import/workbook_reader.dart';

/// A small workbook with just a Log sheet, built from plain Dart values.
List<int> logWorkbook(List<List<Object?>> rows) {
  final excel = Excel.createExcel();
  excel.rename('Sheet1', 'Log');
  final sheet = excel['Log'];
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      final CellValue? cell = switch (rows[r][c]) {
        String s => TextCellValue(s),
        int i => IntCellValue(i),
        double d => DoubleCellValue(d),
        _ => null,
      };
      if (cell != null) {
        sheet.updateCell(
            CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r), cell);
      }
    }
  }
  return excel.save()!;
}

const _header = ['Date', 'Exercise', 'Weight (kg)', 'Reps', 'RPE', 'Side'];

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late WorkoutRepository repo;
  late ImportService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = WorkoutRepository(db);
    service = ImportService(repo);
  });
  tearDown(() => db.close());

  Future<int> make(
    AppDatabase database,
    String name, {
    String group = 'Chest',
    TrackingType type = TrackingType.weightReps,
    bool sided = false,
  }) async {
    await ExerciseRepository(database)
        .addCustom(name, group, type: type, isUnilateral: sided);
    return (await (database.select(database.exercises)
              ..where((e) => e.name.equals(name)))
            .getSingle())
        .id;
  }

  group('reading a file', () {
    test('groups rows into workouts and entries, accepts ISO text dates', () {
      final plan = readWorkbook(logWorkbook([
        _header,
        ['2026-05-04', 'Bench Press', 100.0, 5, null, null],
        ['2026-05-04', 'Bench Press', 100.0, 4, 8.5, null],
        ['2026-05-04', 'Squat', 140.0, 5, null, null],
        ['2026-05-04', 'Bench Press', 80.0, 10, null, null], // separate entry
        ['2026-05-06', 'Squat', 145.0, 5, null, null],
      ]));

      expect(plan.errors, isEmpty);
      expect(plan.workouts, hasLength(2));

      final first = plan.workouts.first;
      expect(first.entries.map((e) => e.exerciseName),
          ['Bench Press', 'Squat', 'Bench Press']);
      expect(first.entries[0].sets.map((s) => s.reps), [5, 4]);
      expect(first.entries[0].sets[1].rpe, 8.5);
      expect(first.entries[0].sets[0].weight, 100);
      expect(first.date, DateTime(2026, 5, 4, 12, 0));
      expect(plan.exercises.keys, containsAll(['bench press', 'squat']));
    });

    test('reports each problem with its row number', () {
      final plan = readWorkbook(logWorkbook([
        _header,
        ['2026-05-04', 'Bench Press', 100.0, 5, 11, null], // row 2: RPE
        ['2026-05-04', 'Bench Press', 100.0, 5, null, 'middle'], // row 3: side
        ['not a date', 'Bench Press', 100.0, 5, null, null], // row 4: date
        ['2026-05-04', null, 100.0, 5, null, null], // row 5: no name
        ['2026-05-04', 'Bench Press', 'heavy', 5, null, null], // row 6: weight
      ]));

      expect(plan.errors, hasLength(5));
      expect(plan.errors[0], allOf(contains('Row 2'), contains('RPE')));
      expect(plan.errors[1], allOf(contains('Row 3'), contains('Left or Right')));
      expect(plan.errors[2], allOf(contains('Row 4'), contains('date')));
      expect(plan.errors[3], allOf(contains('Row 5'), contains('name')));
      expect(plan.errors[4], allOf(contains('Row 6'), contains('Weight')));
    });

    test('rejects files without a Log sheet or required columns', () {
      final excel = Excel.createExcel();
      excel.rename('Sheet1', 'Other');
      expect(readWorkbook(excel.save()!).errors.single, contains('"Log" sheet'));

      final noDate = readWorkbook(logWorkbook([
        ['Exercise', 'Reps'],
        ['Squat', 5],
      ]));
      expect(noDate.errors.single, contains('"Date" column'));

      expect(readWorkbook([1, 2, 3]).errors, isNotEmpty);
    });

    test('several workouts on one day keep their order', () {
      final plan = readWorkbook(logWorkbook([
        ['Date', 'Workout', 'Exercise', 'Reps'],
        ['2026-05-04', 2, 'Squat', 5],
        ['2026-05-04', 1, 'Bench Press', 5],
      ]));

      expect(plan.workouts.map((w) => w.entries.single.exerciseName),
          ['Bench Press', 'Squat']);
      expect(plan.workouts[0].date.isBefore(plan.workouts[1].date), isTrue);
    });
  });

  group('importing', () {
    test('importDrafts creates missing exercises and numbers sets per side',
        () async {
      final entry = EntryDraft('Imported Row', note: 'felt good')
        ..sets.addAll(const [
          SetDraft(side: Side.left, weight: 30, reps: 8),
          SetDraft(side: Side.right, weight: 30, reps: 8),
          SetDraft(side: Side.left, weight: 32.5, reps: 6),
        ]);
      final workout = WorkoutDraft(DateTime(2026, 5, 4, 12))..entries.add(entry);

      await repo.importDrafts(
        newExercises: [
          ExerciseDraft(
              name: 'Imported Row', muscleGroup: 'Back', isUnilateral: true),
        ],
        workouts: [workout],
      );

      final exercise = await (db.select(db.exercises)
            ..where((e) => e.name.equals('Imported Row')))
          .getSingle();
      expect(exercise.isCustom, true);
      expect(exercise.isUnilateral, true);
      expect(exercise.muscleGroup, 'Back');

      final id = (await repo.watchSummaries().first).single.workout.id;
      final logged = (await repo.watchLoggedExercises(id).first).single;
      expect(logged.entry.note, 'felt good');
      expect(logged.sets.where((s) => s.sideEnum == Side.left).map((s) => s.setNumber),
          [1, 2]);
      expect(logged.sets.where((s) => s.sideEnum == Side.right).map((s) => s.setNumber),
          [1]);
    });

    test('an exported file imports into an empty app unchanged, and importing '
        'it again adds nothing', () async {
      // Build some data in a separate source database.
      final source = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(source.close);
      final sourceRepo = WorkoutRepository(source);

      final bench = await make(source, 'Test Bench');
      final row = await make(source, 'Test Row', group: 'Back', sided: true);
      final run =
          await make(source, 'Test Run', group: 'Cardio', type: TrackingType.cardio);
      final warmUp =
          await make(source, 'Test Warm-up', group: 'Core', type: TrackingType.note);

      final w1 = await sourceRepo.createWorkout(DateTime(2026, 5, 4, 18, 30));
      final b = await sourceRepo.addExercise(w1, bench);
      await sourceRepo.addSet(b, weight: 100, reps: 5, rpe: 8);
      await sourceRepo.addSet(b, weight: 102.5, reps: 3);
      await sourceRepo.updateExerciseNote(b, 'felt strong');
      final r = await sourceRepo.addExercise(w1, row);
      await sourceRepo.addSet(r, weight: 30, reps: 8, side: Side.left);
      await sourceRepo.addSet(r, weight: 30, reps: 8, side: Side.right);

      final w2 = await sourceRepo.createWorkout(DateTime(2026, 5, 6, 7, 0));
      final u = await sourceRepo.addExercise(w2, run);
      await sourceRepo.addSet(u, durationSeconds: 1800, distanceMeters: 5000);
      final m = await sourceRepo.addExercise(w2, warmUp);
      await sourceRepo.updateExerciseNote(m, 'mobility 10 min');

      final w3 = await sourceRepo.createWorkout(DateTime(2026, 5, 9, 9, 0));
      final b3 = await sourceRepo.addExercise(w3, bench);
      await sourceRepo.addSet(b3, weight: 105, reps: 5);

      // Export it, read it back, import it into the (empty) test database.
      final sourceData = await sourceRepo.loadExportData();
      final plan = readWorkbook(buildWorkbook(sourceData));
      expect(plan.errors, isEmpty);

      final preview = await service.buildPreview(plan);
      expect(preview.duplicateCount, 0);
      expect(preview.newWorkouts, hasLength(3));
      expect(preview.setCount, 6);
      expect(preview.newExercises.map((e) => e.name),
          containsAll(['Test Bench', 'Test Row', 'Test Run', 'Test Warm-up']));

      await service.apply(preview);

      // The imported data matches the source: same workouts, exercises, sets.
      final original = draftsFromExportData(sourceData).map((d) => d.fingerprint).toList()
        ..sort();
      final imported = draftsFromExportData(await repo.loadExportData())
          .map((d) => d.fingerprint)
          .toList()
        ..sort();
      expect(imported, original);

      // Exercise settings and notes came across.
      final exercises = {
        for (final e in await db.select(db.exercises).get()) e.name: e,
      };
      expect(exercises['Test Row']!.isUnilateral, true);
      expect(exercises['Test Run']!.type, TrackingType.cardio);
      expect(exercises['Test Warm-up']!.type, TrackingType.note);
      expect(exercises['Test Bench']!.muscleGroup, 'Chest');

      final notes = draftsFromExportData(await repo.loadExportData())
          .expand((d) => d.entries)
          .map((e) => e.note)
          .whereType<String>()
          .toList()
        ..sort();
      expect(notes, ['felt strong', 'mobility 10 min']);

      // Importing the same file again adds nothing.
      final again = await service.buildPreview(plan);
      expect(again.duplicateCount, 3);
      expect(again.newWorkouts, isEmpty);
      expect(again.newExercises, isEmpty);
      expect(again.isEmpty, isTrue);
    });

    test('a file edited by hand can add one new workout next to existing ones',
        () async {
      final bench = await make(db, 'Test Bench');
      final w = await repo.createWorkout(DateTime(2026, 5, 4, 10));
      final e = await repo.addExercise(w, bench);
      await repo.addSet(e, weight: 100, reps: 5);

      final plan = readWorkbook(logWorkbook([
        _header,
        ['2026-05-04', 'Test Bench', 100.0, 5, null, null], // already there
        ['2026-05-11', 'test bench', 105.0, 5, null, null], // new, other case
      ]));
      final preview = await service.buildPreview(plan);

      expect(preview.duplicateCount, 1);
      expect(preview.newWorkouts, hasLength(1));
      expect(preview.newExercises, isEmpty); // "test bench" matches by name
    });
  });

    test('reads set types and superset numbers', () {
    final plan = readWorkbook(logWorkbook([
      ['Date', 'Exercise', 'Weight (kg)', 'Reps', 'Set type', 'Superset'],
      ['2026-05-04', 'Bench Press', 60.0, 8, 'Warm-up', 1],
      ['2026-05-04', 'Bench Press', 100.0, 5, 'Normal', 1],
      ['2026-05-04', 'Row', 50.0, 10, 'Drop', 1],
      ['2026-05-04', 'Squat', 140.0, 5, null, null],
    ]));

    expect(plan.errors, isEmpty);
    final entries = plan.workouts.single.entries;
    expect(entries[0].sets.map((s) => s.kind), [SetKind.warmup, SetKind.normal]);
    expect(entries[1].sets.single.kind, SetKind.drop);
    expect(entries[2].sets.single.kind, SetKind.normal);
    expect(entries.map((e) => e.supersetGroup), [1, 1, null]);
  });

  test('rejects an unknown set type', () {
    final plan = readWorkbook(logWorkbook([
      ['Date', 'Exercise', 'Reps', 'Set type'],
      ['2026-05-04', 'Bench Press', 5, 'sideways'],
    ]));
    expect(plan.errors.single, allOf(contains('Row 2'), contains('set type')));
  });

  test('set types and supersets survive an export and import', () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(source.close);
    final sourceRepo = WorkoutRepository(source);

    final bench = await make(source, 'Test Bench');
    final squat = await make(source, 'Test Squat', group: 'Legs');
    final row = await make(source, 'Test Row', group: 'Back');

    final w = await sourceRepo.createWorkout(DateTime(2026, 5, 4));
    final a = await sourceRepo.addExercise(w, bench);
    await sourceRepo.addSet(a, weight: 60, reps: 8, kind: SetKind.warmup);
    await sourceRepo.addSet(a, weight: 100, reps: 5);
    final b = await sourceRepo.addExercise(w, squat, supersetWith: a);
    await sourceRepo.addSet(b, weight: 120, reps: 5, kind: SetKind.drop);
    final c = await sourceRepo.addExercise(w, row);
    await sourceRepo.addSet(c, weight: 50, reps: 10);

    final sourceData = await sourceRepo.loadExportData();
    final plan = readWorkbook(buildWorkbook(sourceData));
    expect(plan.errors, isEmpty);

    final preview = await service.buildPreview(plan);
    await service.apply(preview);

    expect(
      draftsFromExportData(await repo.loadExportData()).map((d) => d.fingerprint),
      draftsFromExportData(sourceData).map((d) => d.fingerprint),
    );

    final id = (await repo.watchSummaries().first).single.workout.id;
    final logged = await repo.watchLoggedExercises(id).first;
    expect(logged.map((l) => l.entry.supersetWithPrevious), [false, true, false]);
    expect(logged[0].sets.map((s) => s.kindEnum), [SetKind.warmup, SetKind.normal]);
    expect(logged[1].sets.single.kindEnum, SetKind.drop);

    // Importing it again adds nothing.
    expect((await service.buildPreview(plan)).duplicateCount, 1);
  });

  test('title, start and end time survive an export and import', () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(source.close);
    final sourceRepo = WorkoutRepository(source);

    final bench = await make(source, 'Test Bench');
    final w = await sourceRepo.createWorkout(DateTime(2026, 5, 4, 18, 30));
    await sourceRepo.updateWorkoutTitle(w, 'Push day');
    await sourceRepo.updateWorkoutEnd(w, DateTime(2026, 5, 4, 19, 45));
    final e = await sourceRepo.addExercise(w, bench);
    await sourceRepo.addSet(e, weight: 100, reps: 5);

    final plan = readWorkbook(buildWorkbook(await sourceRepo.loadExportData()));
    expect(plan.errors, isEmpty);
    await service.apply(await service.buildPreview(plan));

    final workout = (await repo.watchSummaries().first).single.workout;
    expect(workout.title, 'Push day');
    expect(workout.date, DateTime(2026, 5, 4, 18, 30));
    expect(workout.endedAt, DateTime(2026, 5, 4, 19, 45));
  });
}