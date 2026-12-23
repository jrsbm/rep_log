import 'package:excel/excel.dart';

import '../../data/exercise_types.dart';
import '../../data/import_models.dart';

/// Reads an .xlsx file exported by RepLog (or edited by hand) into a plan.
/// Top-level so it can run in an isolate.
ImportPlan readWorkbook(List<int> bytes) {
  final plan = ImportPlan();

  final Excel excel;
  try {
    excel = Excel.decodeBytes(bytes);
  } catch (_) {
    plan.errors.add('This is not a valid .xlsx file.');
    return plan;
  }

  final log = excel.tables['Log'];
  if (log == null) {
    plan.errors.add(
        'The file has no "Log" sheet. Import works with files exported by RepLog.');
    return plan;
  }

  _readLog(log, plan);
  final exercises = excel.tables['Exercises'];
  if (exercises != null) _readExercises(exercises, plan);

  if (plan.errors.isEmpty && plan.workouts.isEmpty && plan.exercises.isEmpty) {
    plan.warnings.add('The file contains no workouts.');
  }
  return plan;
}

// ---------------------------------------------------------- cell helpers

String _plain(TextCellValue v) {
  final dynamic raw = v.value;
  return raw is String ? raw : raw.toString();
}

/// Trimmed text of a cell, or null if it is empty.
String? _text(CellValue? v) {
  final s = switch (v) {
    null => null,
    TextCellValue t => _plain(t),
    IntCellValue(:final value) => '$value',
    DoubleCellValue(:final value) => '$value',
    BoolCellValue(:final value) => '$value',
    _ => v.toString(),
  };
  final trimmed = s?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// A number from a cell. Null if empty; throws FormatException if the cell
/// holds something that is not a number.
double? _number(CellValue? v) {
  switch (v) {
    case null:
      return null;
    case IntCellValue(:final value):
      return value.toDouble();
    case DoubleCellValue(:final value):
      return value;
    default:
      final text = _text(v);
      if (text == null) return null;
      final parsed = double.tryParse(text.replaceAll(',', '.'));
      if (parsed == null) throw FormatException(text);
      return parsed;
  }
}

/// Real Excel dates, "2026-05-04" text, or Excel's day numbers.
DateTime? _date(CellValue? v) {
  switch (v) {
    case DateCellValue(:final year, :final month, :final day):
      return DateTime(year, month, day);
    case DateTimeCellValue(:final year, :final month, :final day):
      return DateTime(year, month, day);
    case IntCellValue(:final value):
      return _fromSerial(value.toDouble());
    case DoubleCellValue(:final value):
      return _fromSerial(value);
    case TextCellValue():
      final parsed = DateTime.tryParse(_text(v) ?? '');
      return parsed == null
          ? null
          : DateTime(parsed.year, parsed.month, parsed.day);
    default:
      return null;
  }
}

DateTime? _fromSerial(double serial) {
  if (serial < 1 || serial > 80000) return null;
  return DateTime(1899, 12, 30 + serial.floor());
}

TrackingType? _parseType(String text) {
  final t = text.trim().toLowerCase();
  for (final type in TrackingType.values) {
    if (type.label.toLowerCase() == t || type.name.toLowerCase() == t) {
      return type;
    }
  }
  return null;
}

SetKind? _parseKind(String text) => switch (text.trim().toLowerCase()) {
      'normal' || 'n' || 'working' => SetKind.normal,
      'warm-up' || 'warmup' || 'warm up' || 'w' => SetKind.warmup,
      'drop' || 'drop set' || 'd' => SetKind.drop,
      _ => null,
    };

bool _yes(String? s) =>
    s != null && const ['yes', 'y', 'true', '1'].contains(s.toLowerCase());

Map<String, int> _columns(List<Data?> header) {
  final columns = <String, int>{};
  for (var c = 0; c < header.length; c++) {
    final name = _text(header[c]?.value)?.toLowerCase();
    if (name != null) columns[name] = c;
  }
  return columns;
}

/// "18:30" -> 1110 minutes since midnight. Null if it isn't a time.
int? _minutesOfDay(String? text) {
  if (text == null) return null;
  final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(text);
  if (match == null) return null;
  final hours = int.parse(match.group(1)!);
  final minutes = int.parse(match.group(2)!);
  return hours < 24 && minutes < 60 ? hours * 60 + minutes : null;
}

// ------------------------------------------------------------------- Log

class _PendingWorkout {
  _PendingWorkout(this.draft, this.number, this.order);
  final WorkoutDraft draft;
  final int number;
  final int order;
}

void _readLog(Sheet sheet, ImportPlan plan) {
  final rows = sheet.rows;
  if (rows.isEmpty) return;

  final columns = _columns(rows.first);
  for (final required in const ['Date', 'Exercise']) {
    if (!columns.containsKey(required.toLowerCase())) {
      plan.errors.add('The Log sheet has no "$required" column.');
    }
  }
  if (plan.errors.isNotEmpty) return;

  int col(String name) => columns[name] ?? -1;
  final cDate = col('date');
  final cWorkout = col('workout');
  final cExercise = col('exercise');
  final cGroup = col('muscle group');
  final cType = col('type');
  final cSide = col('side');
  final cWeight = col('weight (kg)');
  final cReps = col('reps');
  final cTime = col('time (s)');
  final cDistance = col('distance (m)');
  final cRpe = col('rpe');
  final cNote = col('note');
  final cKind = col('set type');
  final cSuperset = col('superset');
  final cTitle = col('title');
  final cStart = col('start');
  final cEnd = col('end');

  final pending = <String, _PendingWorkout>{};
  var order = 0;

  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    final line = r + 1; // the row number as Excel shows it
    CellValue? at(int c) => c < 0 || c >= row.length ? null : row[c]?.value;

    final name = _text(at(cExercise));
    final dateCell = at(cDate);
    if (name == null && dateCell == null) continue; // blank row

    if (name == null) {
      plan.errors.add('Row $line: the exercise name is missing.');
      continue;
    }
    final date = _date(dateCell);
    if (date == null || date.year < 1990 || date.year > 2100) {
      plan.errors.add(
          'Row $line: "${_text(dateCell) ?? 'empty'}" is not a valid date.');
      continue;
    }

    var rowOk = true;
    void fail(String message) {
      plan.errors.add('Row $line: $message');
      rowOk = false;
    }

    double? readNumber(int c, String label) {
      try {
        return _number(at(c));
      } on FormatException catch (e) {
        fail('$label "${e.message}" is not a number.');
        return null;
      }
    }

    final weight = readNumber(cWeight, 'Weight');
    if (weight != null && weight < 0) fail('the weight cannot be negative.');

    int? reps;
    final repsRaw = readNumber(cReps, 'Reps');
    if (repsRaw != null) {
      if (repsRaw < 1 || repsRaw != repsRaw.roundToDouble()) {
        fail('reps must be a whole number of 1 or more.');
      } else {
        reps = repsRaw.round();
      }
    }

    int? seconds;
    final timeRaw = readNumber(cTime, 'Time');
    if (timeRaw != null) {
      if (timeRaw <= 0) {
        fail('the time must be more than 0 seconds.');
      } else {
        seconds = timeRaw.round();
      }
    }

    final distance = readNumber(cDistance, 'Distance');
    if (distance != null && distance <= 0) {
      fail('the distance must be more than 0 meters.');
    }

    final rpe = readNumber(cRpe, 'RPE');
    if (rpe != null && (rpe < 1 || rpe > 10)) {
      fail('RPE must be between 1 and 10.');
    }

    final workoutNumber = readNumber(cWorkout, 'Workout')?.round();

    Side? side;
    final sideText = _text(at(cSide))?.toLowerCase();
    if (sideText != null) {
      side = switch (sideText) {
        'left' || 'l' => Side.left,
        'right' || 'r' => Side.right,
        _ => null,
      };
      if (side == null) fail('the side must be Left or Right, not "$sideText".');
    }

    var kind = SetKind.normal;
    final kindText = _text(at(cKind));
    if (kindText != null) {
      final parsed = _parseKind(kindText);
      if (parsed == null) {
        fail('the set type must be Normal, Warm-up or Drop, not "$kindText".');
      } else {
        kind = parsed;
      }
    }
    final supersetNumber = readNumber(cSuperset, 'Superset')?.round();

    if (!rowOk) continue;

    // Exercise info for creating it if it doesn't exist yet.
    final typeText = _text(at(cType));
    TrackingType? type;
    if (typeText != null) {
      type = _parseType(typeText);
      if (type == null) {
        plan.warnings.add('Row $line: unknown type "$typeText", using Weight × reps.');
      }
    }
    final key = name.toLowerCase();
    final exercise = plan.exercises.putIfAbsent(
      key,
      () => ExerciseDraft(
        name: name,
        muscleGroup: _text(at(cGroup)) ?? 'Other',
        type: type ?? TrackingType.weightReps,
      ),
    );
    if (side != null) exercise.isUnilateral = true;

    // Rows of one date and workout number form one workout.
    final workoutKey = '${date.year}-${date.month}-${date.day}#${workoutNumber ?? 0}';
    final workout = pending.putIfAbsent(
      workoutKey,
      () => _PendingWorkout(WorkoutDraft(date), workoutNumber ?? 0, order++),
    );

    // Consecutive rows of the same exercise form one entry.
    final draft = workout.draft;
    draft.title ??= _text(at(cTitle));
    draft.startMinutes ??= _minutesOfDay(_text(at(cStart)));
    draft.endMinutes ??= _minutesOfDay(_text(at(cEnd)));
    EntryDraft entry;
    if (draft.entries.isNotEmpty &&
        draft.entries.last.exerciseName.toLowerCase() == key) {
      entry = draft.entries.last;
    } else {
      entry = EntryDraft(name);
      draft.entries.add(entry);
    }

    final note = _text(at(cNote));
    if (note != null && entry.note == null) entry.note = note;
    if (supersetNumber != null) entry.supersetGroup ??= supersetNumber;

    if (weight != null || reps != null || seconds != null || distance != null) {
      entry.sets.add(SetDraft(
        side: side,
        kind: kind,
        weight: weight,
        reps: reps,
        durationSeconds: seconds,
        distanceMeters: distance,
        rpe: rpe,
      ));
    }
  }

  final sorted = pending.values.toList()
    ..sort((a, b) {
      final byDate = a.draft.date.compareTo(b.draft.date);
      if (byDate != 0) return byDate;
      final byNumber = a.number.compareTo(b.number);
      return byNumber != 0 ? byNumber : a.order.compareTo(b.order);
    });

  // The file only has dates, so place workouts at 12:00, one minute apart
  // when there are several on the same day, to keep their order.
  final perDay = <String, int>{};
  for (final p in sorted) {
    final d = p.draft.date;
    final day = '${d.year}-${d.month}-${d.day}';
    final k = perDay[day] ?? 0;
    perDay[day] = k + 1;

    final start = p.draft.startMinutes;
    p.draft.date = start != null
        ? DateTime(d.year, d.month, d.day, start ~/ 60, start % 60)
        : DateTime(d.year, d.month, d.day, 12, k);

    final end = p.draft.endMinutes;
    if (end != null) {
      final endedAt = DateTime(d.year, d.month, d.day, end ~/ 60, end % 60);
      if (endedAt.isAfter(p.draft.date)) p.draft.endedAt = endedAt;
    }
    plan.workouts.add(p.draft);
  }
}

// ------------------------------------------------------------- Exercises

void _readExercises(Sheet sheet, ImportPlan plan) {
  final rows = sheet.rows;
  if (rows.isEmpty) return;

  final columns = _columns(rows.first);
  final cName = columns['name'] ?? -1;
  if (cName < 0) {
    plan.warnings.add('The Exercises sheet has no "Name" column, so it was ignored.');
    return;
  }
  int col(String name) => columns[name] ?? -1;
  final cGroup = col('muscle group');
  final cType = col('type');
  final cSided = col('single-sided');
  final cNotes = col('notes');

  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    CellValue? at(int c) => c < 0 || c >= row.length ? null : row[c]?.value;

    final name = _text(at(cName));
    if (name == null) continue;

    final group = _text(at(cGroup));
    final typeText = _text(at(cType));
    final type = typeText == null ? null : _parseType(typeText);
    if (typeText != null && type == null) {
      plan.warnings.add(
          'Exercises sheet, row ${r + 1}: unknown type "$typeText", using Weight × reps.');
    }

    final draft = plan.exercises.putIfAbsent(
      name.toLowerCase(),
      () => ExerciseDraft(name: name, muscleGroup: group ?? 'Other'),
    );
    if (group != null) draft.muscleGroup = group;
    if (type != null) draft.type = type;
    if (_yes(_text(at(cSided)))) draft.isUnilateral = true;
    final notes = _text(at(cNotes));
    if (notes != null) draft.notes = notes;
  }
}