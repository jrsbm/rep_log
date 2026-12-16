import 'exercise_types.dart';

String _n(double? v) => v == null ? '' : v.toStringAsFixed(3);

class SetDraft {
  const SetDraft({
    this.side,
    this.weight,
    this.reps,
    this.durationSeconds,
    this.distanceMeters,
    this.rpe,
  });
  final Side? side;
  final double? weight;
  final int? reps;
  final int? durationSeconds;
  final double? distanceMeters;
  final double? rpe;

  String get key => '${side?.name ?? ''}/${_n(weight)}/${reps ?? ''}/'
      '${durationSeconds ?? ''}/${_n(distanceMeters)}/${_n(rpe)}';
}

class EntryDraft {
  EntryDraft(this.exerciseName, {this.note});
  final String exerciseName;
  String? note;
  final List<SetDraft> sets = [];

  /// Order of sets within an exercise doesn't matter for comparing.
  String get key {
    final keys = sets.map((s) => s.key).toList()..sort();
    return '${exerciseName.toLowerCase()}:${keys.join(',')}';
  }
}

class WorkoutDraft {
  WorkoutDraft(this.date);
  DateTime date;
  final List<EntryDraft> entries = [];

  /// Identifies a workout by day, exercises and sets (not by time of day).
  String get fingerprint =>
      '${date.year}-${date.month}-${date.day}|${entries.map((e) => e.key).join(';')}';
}

class ExerciseDraft {
  ExerciseDraft({
    required this.name,
    required this.muscleGroup,
    this.type = TrackingType.weightReps,
    this.isUnilateral = false,
    this.notes,
  });
  final String name;
  String muscleGroup;
  TrackingType type;
  bool isUnilateral;
  String? notes;
}

/// What a file contains, before anything is written to the database.
class ImportPlan {
  final List<WorkoutDraft> workouts = [];

  /// Exercise info from the file, by lowercase name.
  final Map<String, ExerciseDraft> exercises = {};
  final List<String> errors = [];
  final List<String> warnings = [];
}