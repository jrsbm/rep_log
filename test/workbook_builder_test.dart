import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/exercise_types.dart';
import 'package:rep_log/data/repositories/exercise_repository.dart';
import 'package:rep_log/data/repositories/workout_repository.dart';
import 'package:rep_log/features/export/workbook_builder.dart';

void main() {
  late AppDatabase db;
  late WorkoutRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = WorkoutRepository(db);
  });
  tearDown(() => db.close());

  /// Creates an exercise with its own name, so the tests don't depend on
  /// what is in the seed list, and returns its id.
  Future<int> make(
    String name, {
    String group = 'Chest',
    TrackingType type = TrackingType.weightReps,
    bool sided = false,
  }) async {
    await ExerciseRepository(db)
        .addCustom(name, group, type: type, isUnilateral: sided);
    return (await (db.select(db.exercises)..where((e) => e.name.equals(name)))
            .getSingle())
        .id;
  }

  Future<Excel> export() async =>
      Excel.decodeBytes(buildWorkbook(await repo.loadExportData()));

  /// The value of a cell, or null if the cell is empty or outside the sheet.
  CellValue? valueAt(Sheet sheet, int row, int col) {
    if (row >= sheet.rows.length) return null;
    final cells = sheet.rows[row];
    return col < cells.length ? cells[col]?.value : null;
  }

  String text(Sheet sheet, int row, int col) =>
      valueAt(sheet, row, col)?.toString() ?? '';

  /// Excel doesn't distinguish 8 from 8.0, so numbers may come back as either.
  num? number(Sheet sheet, int row, int col) => switch (valueAt(sheet, row, col)) {
        IntCellValue(:final value) => value,
        DoubleCellValue(:final value) => value,
        _ => null,
      };

  test('has three sheets and one Log row per set', () async {
    final bench = await make('Test Bench');
    final w = await repo.createWorkout(DateTime(2026, 5, 4));
    final we = await repo.addExercise(w, bench);
    await repo.addSet(we, weight: 100, reps: 5, rpe: 8);
    await repo.addSet(we, weight: 100, reps: 4);
    await repo.updateExerciseNote(we, 'felt strong');

    final excel = await export();

    expect(excel.tables.keys, containsAll(['Log', 'Summary', 'Exercises']));
    final log = excel['Log'];
    expect(log.maxRows, 3); // header + 2 sets

    expect(text(log, 0, 0), contains('Date'));
    expect(text(log, 1, 2), contains('Test Bench'));
    expect(text(log, 1, 4), contains('Weight × reps'));
    expect(number(log, 1, 7), 100); // weight
    expect(number(log, 1, 8), 5); // reps
    expect(number(log, 2, 8), 4);
    expect(number(log, 1, 11), 8); // RPE
    expect(number(log, 2, 11), isNull); // no RPE on the second set
    expect(number(log, 1, 12), 500); // volume

    // The date is a real Excel date, and the note sits on the first row only.
    final date = valueAt(log, 1, 0);
    expect(date, isA<DateCellValue>());
    final d = date as DateCellValue;
    expect([d.year, d.month, d.day], [2026, 5, 4]);
    expect(text(log, 1, 13), contains('felt strong'));
    expect(valueAt(log, 2, 13), isNull);
  });

  test('left and right sets get a Side and are numbered per side', () async {
    final row = await make('Test Row', group: 'Back', sided: true);
    final w = await repo.createWorkout(DateTime(2026, 5, 4));
    final we = await repo.addExercise(w, row);
    await repo.addSet(we, weight: 30, reps: 8, side: Side.left);
    await repo.addSet(we, weight: 30, reps: 8, side: Side.right);

    final log = (await export())['Log'];

    expect(log.maxRows, 3);
    expect(text(log, 1, 5), contains('Left'));
    expect(text(log, 2, 5), contains('Right'));
    expect(number(log, 1, 6), 1);
    expect(number(log, 2, 6), 1);
  });

  test('timed and distance sets keep their values', () async {
    final run = await make('Test Run', group: 'Cardio', type: TrackingType.cardio);
    final w = await repo.createWorkout(DateTime(2026, 5, 4));
    final we = await repo.addExercise(w, run);
    await repo.addSet(we, durationSeconds: 1800, distanceMeters: 5000);

    final log = (await export())['Log'];

    expect(number(log, 1, 7), isNull); // no weight
    expect(number(log, 1, 9), 1800); // time in seconds
    expect(number(log, 1, 10), 5000); // distance in meters
  });

  test('a note-only exercise still gets a row with its note', () async {
    final warmUp =
        await make('Test Warm-up', group: 'Core', type: TrackingType.note);
    final w = await repo.createWorkout(DateTime(2026, 5, 4));
    final we = await repo.addExercise(w, warmUp);
    await repo.updateExerciseNote(we, 'mobility 10 min');

    final log = (await export())['Log'];

    expect(log.maxRows, 2);
    expect(text(log, 1, 2), contains('Test Warm-up'));
    expect(text(log, 1, 4), contains('Note only'));
    expect(number(log, 1, 6), isNull); // no set number
    expect(text(log, 1, 13), contains('mobility 10 min'));
  });

  test('assisted sets have no volume', () async {
    final dip = await make('Test Assisted Dip', type: TrackingType.assistedReps);
    final w = await repo.createWorkout(DateTime(2026, 5, 4));
    final we = await repo.addExercise(w, dip);
    await repo.addSet(we, weight: 30, reps: 5);

    final log = (await export())['Log'];

    expect(number(log, 1, 7), 30); // the assistance is still exported
    expect(number(log, 1, 12), isNull); // but it is not counted as volume
  });

  test('Summary has the best result per exercise', () async {
    final bench = await make('Test Bench');
    final w1 = await repo.createWorkout(DateTime(2026, 5, 4));
    final we1 = await repo.addExercise(w1, bench);
    await repo.addSet(we1, weight: 100, reps: 5);
    final w2 = await repo.createWorkout(DateTime(2026, 5, 11));
    final we2 = await repo.addExercise(w2, bench);
    await repo.addSet(we2, weight: 105, reps: 5);

    final summary = (await export())['Summary'];

    expect(summary.maxRows, 2); // header + one exercise
    expect(text(summary, 1, 0), contains('Test Bench'));
    expect(number(summary, 1, 4), 2); // sessions
    expect(number(summary, 1, 5), 2); // sets
    expect(text(summary, 1, 7), contains('Est. 1RM'));
    expect(text(summary, 1, 8), contains('122.5'));
  });

  test('Exercises lists the whole library', () async {
    await make('Test Bench');
    final count = (await db.select(db.exercises).get()).length;

    final sheet = (await export())['Exercises'];

    expect(sheet.maxRows, count + 1);
  });

  test('exports the set type and numbers superset groups per workout', () async {
    final bench = await make('Test Bench');
    final squat = await make('Test Squat', group: 'Legs');
    final row = await make('Test Row', group: 'Back');

    final w = await repo.createWorkout(DateTime(2026, 5, 4));
    final a = await repo.addExercise(w, bench);
    await repo.addSet(a, weight: 60, reps: 8, kind: SetKind.warmup);
    await repo.addSet(a, weight: 100, reps: 5);
    final b = await repo.addExercise(w, squat, supersetWith: a);
    await repo.addSet(b, weight: 120, reps: 5, kind: SetKind.drop);
    final c = await repo.addExercise(w, row);
    await repo.addSet(c, weight: 50, reps: 10);

    final log = (await export())['Log'];

    expect(text(log, 1, 14), contains('Warm-up'));
    expect(text(log, 2, 14), contains('Normal'));
    expect(text(log, 3, 14), contains('Drop'));
    expect(number(log, 1, 15), 1); // bench and squat form superset 1
    expect(number(log, 2, 15), 1);
    expect(number(log, 3, 15), 1);
    expect(number(log, 4, 15), isNull); // the row is on its own
    expect(number(log, 1, 12), isNull); // a warm-up has no volume
    expect(number(log, 2, 12), 500);
  });
}