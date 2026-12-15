import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../../data/repositories/workout_repository.dart';
import '../progress/progress_metrics.dart';

enum StatsPeriod { week, month }

/// Totals for one week or month.
class StatsBucket {
  StatsBucket(this.start);
  final DateTime start;
  int workouts = 0;
  double volume = 0;
  int sets = 0;
  int reps = 0;
}

DateTime _bucketStart(DateTime d, StatsPeriod period) =>
    period == StatsPeriod.week
        ? DateTime(d.year, d.month, d.day - (d.weekday - 1)) // Monday
        : DateTime(d.year, d.month);

/// The last [count] weeks or months, oldest first, ending with the current
/// one. Periods without workouts are included with zeros.
List<StatsBucket> buildBuckets(
  List<WorkoutSummary> summaries,
  StatsPeriod period, {
  int count = 12,
  DateTime? now,
}) {
  final current = _bucketStart(now ?? DateTime.now(), period);
  final buckets = [
    for (var i = count - 1; i >= 0; i--)
      StatsBucket(period == StatsPeriod.week
          ? DateTime(current.year, current.month, current.day - 7 * i)
          : DateTime(current.year, current.month - i)),
  ];
  final byStart = {for (final b in buckets) b.start: b};

  for (final s in summaries) {
    if (s.exerciseNames.isEmpty) continue; // empty workouts don't count
    final bucket = byStart[_bucketStart(s.workout.date, period)];
    if (bucket == null) continue;
    bucket.workouts++;
    bucket.volume += s.volume;
    bucket.sets += s.setCount;
    bucket.reps += s.repCount;
  }
  return buckets;
}

/// The measure used for PRs: the first metric offered for the exercise type.
ProgressMetric? primaryMetric(TrackingType type) {
  final metrics = ProgressMetric.forType(type);
  return metrics.isEmpty ? null : metrics.first;
}

/// A session in which an exercise's primary measure beat all earlier sessions.
class PrEvent {
  PrEvent({
    required this.exercise,
    required this.side,
    required this.metric,
    required this.value,
    required this.previous,
    required this.set,
    required this.date,
    required this.workoutId,
  });

  final Exercise exercise;
  final Side? side;
  final ProgressMetric metric;
  final double value;
  final double previous;
  final SetEntry set;
  final DateTime date;
  final int workoutId;
}

/// All PRs, oldest first. The first session of an exercise (per side) is
/// only a baseline, never a PR.
List<PrEvent> findPrEvents(List<ExerciseHistory> histories) {
  final events = <PrEvent>[];

  for (final history in histories) {
    final metric = primaryMetric(history.exercise.type);
    if (metric == null) continue;

    final sides =
        history.exercise.isUnilateral ? <Side?>[Side.left, Side.right] : <Side?>[null];

    for (final side in sides) {
      bool include(SetEntry s) => side == null || s.side == side.name;
      double? bestBefore;

      for (final session in history.sessions) {
        SetEntry? bestSet;
        double? bestValue;
        for (final s in session.sets.where(include)) {
          final v = metric.ofSet(s);
          if (v == null) continue;
          if (bestValue == null || metric.isBetter(v, bestValue)) {
            bestValue = v;
            bestSet = s;
          }
        }
        if (bestValue == null || bestSet == null) continue;

        if (bestBefore == null) {
          bestBefore = bestValue; // baseline
        } else if (metric.isBetter(bestValue, bestBefore)) {
          events.add(PrEvent(
            exercise: history.exercise,
            side: side,
            metric: metric,
            value: bestValue,
            previous: bestBefore,
            set: bestSet,
            date: session.date,
            workoutId: session.workoutId,
          ));
          bestBefore = bestValue;
        }
      }
    }
  }

  events.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.workoutId.compareTo(b.workoutId);
  });
  return events;
}