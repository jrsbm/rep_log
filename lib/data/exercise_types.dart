import 'database.dart';

/// What gets logged for each set of an exercise.
enum TrackingType {
  weightReps('Weight × reps'),
  bodyweightReps('Bodyweight × reps'),
  assistedReps('Assisted × reps'),
  weightTime('Weight × time'),
  weightDistance('Weight × distance'),
  cardio('Cardio (time / distance)'),
  note('Note only');

  const TrackingType(this.label);
  final String label;

  bool get hasSets => this != note;
  bool get usesWeight => this != cardio && this != note;
  bool get weightRequired => this == weightReps;
  bool get usesReps =>
      this == weightReps || this == bodyweightReps || this == assistedReps;
  bool get usesTime => this == weightTime || this == cardio;
  bool get timeRequired => this == weightTime;
  bool get usesDistance => this == weightDistance || this == cardio;
  bool get distanceRequired => this == weightDistance;
  bool get usesRpe => this != cardio && this != note;

  /// Cardio distance is entered in km, carries in meters. Stored as meters.
  bool get distanceInKm => this == cardio;
  double get distanceUnitMeters => distanceInKm ? 1000 : 1;
  String get distanceLabel => distanceInKm ? 'Distance (km)' : 'Distance (m)';

  String get weightLabel => switch (this) {
        TrackingType.weightReps => 'Weight (kg)',
        TrackingType.bodyweightReps => 'Extra weight (kg, optional)',
        TrackingType.assistedReps => 'Assistance (kg, optional)',
        _ => 'Weight (kg, optional)',
      };

  static TrackingType fromName(String name) => TrackingType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => TrackingType.weightReps,
      );
}

enum Side {
  left('Left', 'L'),
  right('Right', 'R');

  const Side(this.label, this.short);
  final String label;
  final String short;
}

enum SetKind {
  normal('Normal'),
  warmup('Warm-up'),
  drop('Drop');

  const SetKind(this.label);
  final String label;

  static SetKind fromName(String name) => SetKind.values.firstWhere(
        (k) => k.name == name,
        orElse: () => SetKind.normal,
      );
}

extension ExerciseTypeX on Exercise {
  TrackingType get type => TrackingType.fromName(trackingType);
}

extension SetEntrySideX on SetEntry {
  Side? get sideEnum => side == null ? null : Side.values.asNameMap()[side];
}

extension SetEntryKindX on SetEntry {
  SetKind get kindEnum => SetKind.fromName(kind);
  bool get isWarmup => kindEnum == SetKind.warmup;
}