import 'package:excel/excel.dart';

import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../../data/repositories/workout_repository.dart';
import '../common/format.dart';
import '../progress/progress_metrics.dart';
import '../statistics/statistics_calculator.dart' show primaryMetric;

final _headerStyle = CellStyle(bold: true);
final _dateStyle =
    CellStyle(numberFormat: CustomDateTimeNumFormat(formatCode: 'yyyy-mm-dd'));

const _logHeaders = [
  'Date', 'Workout', 'Exercise', 'Muscle group', 'Type', 'Side', 'Set',
  'Weight (kg)', 'Reps', 'Time (s)', 'Distance (m)', 'RPE', 'Volume (kg)',
  'Note', 'Set type', 'Superset', 'Title', 'Start', 'End',
];
const _logWidths = <double>[
  12, 9, 24, 14, 22, 8, 6, 12, 8, 10, 13, 6, 12, 40, 10, 9, 24, 8, 8,
];

const _summaryHeaders = [
  'Exercise', 'Muscle group', 'Type', 'Side', 'Sessions', 'Sets',
  'Last session', 'Best measure', 'Best', 'Best set', 'Best on',
];
const _summaryWidths = <double>[24, 14, 22, 8, 10, 8, 13, 16, 14, 22, 12];

const _exerciseHeaders = [
  'Name', 'Muscle group', 'Type', 'Single-sided', 'Custom', 'Notes',
];
const _exerciseWidths = <double>[24, 14, 22, 13, 9, 40];

/// Builds the .xlsx file. Top-level so it can run in an isolate.
List<int> buildWorkbook(ExportData data) {
  final excel = Excel.createExcel();
  excel.rename('Sheet1', 'Log');
  _writeLog(excel['Log'], data);
  _writeSummary(excel['Summary'], data);
  _writeExercises(excel['Exercises'], data);
  excel.setDefaultSheet('Log');

  final bytes = excel.save();
  if (bytes == null) throw StateError('Could not create the Excel file');
  return bytes;
}

// ---------------------------------------------------------------- helpers

CellValue? _text(String? s) => s == null || s.isEmpty ? null : TextCellValue(s);
CellValue? _int(int? v) => v == null ? null : IntCellValue(v);
CellValue? _num(double? v) => v == null ? null : DoubleCellValue(v);
CellValue _date(DateTime d) =>
    DateCellValue(year: d.year, month: d.month, day: d.day);

String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

void _put(Sheet sheet, int row, int col, CellValue? value, {CellStyle? style}) {
  if (value == null) return;
  sheet.updateCell(
    CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row),
    value,
    cellStyle: style,
  );
}

void _writeRow(Sheet sheet, int row, List<CellValue?> values,
    {Map<int, CellStyle> styles = const {}}) {
  for (var c = 0; c < values.length; c++) {
    _put(sheet, row, c, values[c], style: styles[c]);
  }
}

void _writeHeader(Sheet sheet, List<String> titles, List<double> widths) {
  for (var c = 0; c < titles.length; c++) {
    _put(sheet, 0, c, TextCellValue(titles[c]), style: _headerStyle);
    sheet.setColumnWidth(c, widths[c]);
  }
}

int _bySetThenSide(SetEntry a, SetEntry b) {
  final bySet = a.setNumber.compareTo(b.setNumber);
  if (bySet != 0) return bySet;
  final bySide = (a.side ?? '').compareTo(b.side ?? '');
  return bySide != 0 ? bySide : a.id.compareTo(b.id);
}

// -------------------------------------------------------------------- Log

void _writeLog(Sheet sheet, ExportData data) {
  _writeHeader(sheet, _logHeaders, _logWidths);

  final exercises = {for (final e in data.exercises) e.id: e};
  final entriesByWorkout = <int, List<WorkoutExercise>>{};
  for (final e in data.entries) {
    entriesByWorkout.putIfAbsent(e.workoutId, () => []).add(e);
  }
  final setsByEntry = <int, List<SetEntry>>{};
  for (final s in data.sets) {
    setsByEntry.putIfAbsent(s.workoutExerciseId, () => []).add(s);
  }

  var row = 1;
  for (var i = 0; i < data.workouts.length; i++) {
    final workout = data.workouts[i];
    final entries = entriesByWorkout[workout.id] ?? const <WorkoutExercise>[];
    final end = workout.endedAt;
    final workoutCells = <CellValue?>[
      _text(workout.title),
      TextCellValue(_hhmm(workout.date)),
      end == null ? null : TextCellValue(_hhmm(end)),
    ];

    // Number the supersets of this workout 1, 2, 3...
    final groupOf = <int, int>{};
    var nextGroup = 1;
    for (var k = 1; k < entries.length; k++) {
      if (!entries[k].supersetWithPrevious) continue;
      final group = groupOf[entries[k - 1].id] ?? nextGroup++;
      groupOf[entries[k - 1].id] = group;
      groupOf[entries[k].id] = group;
    }

    for (final entry in entries) {
      final exercise = exercises[entry.exerciseId];
      if (exercise == null) continue;
      final type = exercise.type;
      final superset = _int(groupOf[entry.id]);
      final sets = [...(setsByEntry[entry.id] ?? const <SetEntry>[])]
        ..sort(_bySetThenSide);

      final prefix = <CellValue?>[
        _date(workout.date),
        IntCellValue(i + 1),
        TextCellValue(exercise.name),
        TextCellValue(exercise.muscleGroup),
        TextCellValue(type.label),
      ];

      if (sets.isEmpty) {
        // Note-only exercises, or exercises without sets: keep one row.
        _writeRow(
          sheet,
          row++,
          [
            ...prefix,
            ...List<CellValue?>.filled(8, null),
            _text(entry.note),
            null,
            superset,
            ...workoutCells,
          ],
          styles: {0: _dateStyle},
        );
        continue;
      }

      for (var k = 0; k < sets.length; k++) {
        final s = sets[k];
        final volume =
            type == TrackingType.assistedReps ? null : ProgressMetric.volume.ofSet(s);
        _writeRow(
          sheet,
          row++,
          [
            ...prefix,
            _text(s.sideEnum?.label),
            IntCellValue(s.setNumber),
            _num(s.weight),
            _int(s.reps),
            _int(s.durationSeconds),
            _num(s.distanceMeters),
            _num(s.rpe),
            _num(volume),
            _text(k == 0 ? entry.note : null),
            TextCellValue(s.kindEnum.label),
            superset,
            ...workoutCells,
          ],
          styles: {0: _dateStyle},
        );
      }
    }
  }
}

// ---------------------------------------------------------------- Summary

/// Sessions per exercise, built from the raw export data.
List<ExerciseHistory> _histories(ExportData data) {
  final workouts = {for (final w in data.workouts) w.id: w};
  final entries = {for (final e in data.entries) e.id: e};
  final exercises = {for (final e in data.exercises) e.id: e};

  final byExercise = <int, ExerciseHistory>{};
  final sessions = <(int, int), ExerciseSession>{};

  for (final s in data.sets) {
    final entry = entries[s.workoutExerciseId];
    if (entry == null) continue;
    final workout = workouts[entry.workoutId];
    final exercise = exercises[entry.exerciseId];
    if (workout == null || exercise == null) continue;

    final history =
        byExercise.putIfAbsent(exercise.id, () => ExerciseHistory(exercise));
    final session = sessions.putIfAbsent((exercise.id, workout.id), () {
      final created = ExerciseSession(workout.id, workout.date);
      history.sessions.add(created);
      return created;
    });
    session.sets.add(s);
  }

  final result = byExercise.values.toList();
  for (final h in result) {
    h.sessions.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.workoutId.compareTo(b.workoutId);
    });
  }
  result.sort((a, b) {
    final byGroup = a.exercise.muscleGroup.compareTo(b.exercise.muscleGroup);
    return byGroup != 0 ? byGroup : a.exercise.name.compareTo(b.exercise.name);
  });
  return result;
}

void _writeSummary(Sheet sheet, ExportData data) {
  _writeHeader(sheet, _summaryHeaders, _summaryWidths);

  var row = 1;
  for (final history in _histories(data)) {
    final exercise = history.exercise;
    final type = exercise.type;
    final metric = primaryMetric(type);
    final sides =
        exercise.isUnilateral ? <Side?>[Side.left, Side.right] : <Side?>[null];

    for (final side in sides) {
      bool include(SetEntry s) =>
          !s.isWarmup && (side == null || s.side == side.name);

      final sessions =
          history.sessions.where((s) => s.sets.any(include)).toList();
      if (sessions.isEmpty) continue;
      final setCount =
          sessions.fold<int>(0, (a, s) => a + s.sets.where(include).length);

      CellValue? bestMeasure;
      CellValue? bestValue;
      CellValue? bestSet;
      CellValue? bestDate;
      if (metric != null) {
        final best = personalBest(metric, history.sessions, include: include);
        if (best != null) {
          bestMeasure = TextCellValue(metric.label);
          bestValue = TextCellValue(metric.format(best.value));
          final set = best.set;
          if (set != null) bestSet = TextCellValue(formatSet(set, type));
          bestDate = _date(best.date);
        }
      }

      _writeRow(
        sheet,
        row++,
        [
          TextCellValue(exercise.name),
          TextCellValue(exercise.muscleGroup),
          TextCellValue(type.label),
          _text(side?.label),
          IntCellValue(sessions.length),
          IntCellValue(setCount),
          _date(sessions.last.date),
          bestMeasure,
          bestValue,
          bestSet,
          bestDate,
        ],
        styles: {6: _dateStyle, 10: _dateStyle},
      );
    }
  }
}

// -------------------------------------------------------------- Exercises

void _writeExercises(Sheet sheet, ExportData data) {
  _writeHeader(sheet, _exerciseHeaders, _exerciseWidths);

  final sorted = [...data.exercises]..sort((a, b) {
      final byGroup = a.muscleGroup.compareTo(b.muscleGroup);
      return byGroup != 0 ? byGroup : a.name.compareTo(b.name);
    });

  var row = 1;
  for (final e in sorted) {
    _writeRow(sheet, row++, [
      TextCellValue(e.name),
      TextCellValue(e.muscleGroup),
      TextCellValue(e.type.label),
      TextCellValue(e.isUnilateral ? 'Yes' : 'No'),
      TextCellValue(e.isCustom ? 'Yes' : 'No'),
      _text(e.notes),
    ]);
  }
}