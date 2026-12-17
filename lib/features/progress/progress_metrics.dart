import 'dart:math';

import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../../data/repositories/workout_repository.dart';
import '../common/format.dart';

enum ProgressMetric {
  estimatedOneRepMax('Est. 1RM'),
  heaviest('Heaviest'),
  volume('Volume', isSessionTotal: true),
  mostReps('Most reps'),
  totalReps('Total reps', isSessionTotal: true),
  leastAssistance('Least assistance', lowerIsBetter: true),
  longestTime('Longest time'),
  farthest('Farthest'),
  bestPace('Best pace', lowerIsBetter: true);

  const ProgressMetric(
    this.label, {
    this.lowerIsBetter = false,
    this.isSessionTotal = false,
  });

  final String label;
  final bool lowerIsBetter;

  /// True if the value is summed over the whole session instead of taking
  /// the best single set.
  final bool isSessionTotal;

  static List<ProgressMetric> forType(TrackingType type) => switch (type) {
        TrackingType.weightReps => [estimatedOneRepMax, heaviest, volume],
        TrackingType.bodyweightReps => [mostReps, totalReps],
        TrackingType.assistedReps => [leastAssistance, mostReps],
        TrackingType.weightTime => [longestTime, heaviest],
        TrackingType.weightDistance => [farthest, heaviest],
        TrackingType.cardio => [farthest, longestTime, bestPace],
        TrackingType.note => [],
      };

  /// The value of a single set, or null if the set doesn't count.
  double? ofSet(SetEntry s) {
    if (s.isWarmup) return null;
    final weight = s.weight;
    final reps = s.reps;
    switch (this) {
      case ProgressMetric.estimatedOneRepMax:
        if (weight == null || reps == null || weight <= 0 || reps < 1) {
          return null;
        }
        return reps == 1 ? weight : weight * (1 + reps / 30); // Epley
      case ProgressMetric.heaviest:
        return weight != null && weight > 0 ? weight : null;
      case ProgressMetric.volume:
        if (weight == null || reps == null || weight <= 0 || reps < 1) {
          return null;
        }
        return weight * reps;
      case ProgressMetric.mostReps:
      case ProgressMetric.totalReps:
        return reps != null && reps >= 1 ? reps.toDouble() : null;
      case ProgressMetric.leastAssistance:
        // No assistance logged means unassisted (0).
        return reps == null ? null : (weight ?? 0);
      case ProgressMetric.longestTime:
        final t = s.durationSeconds;
        return t != null && t > 0 ? t.toDouble() : null;
      case ProgressMetric.farthest:
        final d = s.distanceMeters;
        return d != null && d > 0 ? d : null;
      case ProgressMetric.bestPace:
        final t = s.durationSeconds;
        final d = s.distanceMeters;
        if (t == null || d == null || t <= 0 || d <= 0) return null;
        return t / (d / 1000); // seconds per km
    }
  }

  /// The value for a group of sets (one session), or null if none count.
  double? ofSession(Iterable<SetEntry> sets) {
    final values = [for (final s in sets) ofSet(s)].whereType<double>().toList();
    if (values.isEmpty) return null;
    if (isSessionTotal) return values.fold<double>(0, (a, b) => a + b);
    return lowerIsBetter ? values.reduce(min) : values.reduce(max);
  }

  bool isBetter(double a, double b) => lowerIsBetter ? a < b : a > b;

  bool get _isWeight =>
      this == estimatedOneRepMax ||
      this == heaviest ||
      this == volume ||
      this == leastAssistance;

  /// Compact label for chart axes (no unit for weights).
  String axisLabel(double v) {
    if (_isWeight) return fmtNum((v * 10).round() / 10);
    if (this == mostReps || this == totalReps) return '${v.round()}';
    if (this == farthest) return formatDistance(v);
    return formatDuration(v.round()); // time and pace
  }

  String format(double v) {
    final label = axisLabel(v);
    if (_isWeight) return '$label kg';
    if (this == bestPace) return '$label /km';
    return label;
  }
}

/// A line on the chart: all sets, or just the left or right sets.
class ProgressSeries {
  ProgressSeries(this.label, this.include);
  final String? label;
  final bool Function(SetEntry) include;
}

List<ProgressSeries> progressSeries({required bool sided}) => sided
    ? [
        ProgressSeries('Left', (s) => s.side == Side.left.name),
        ProgressSeries('Right', (s) => s.side == Side.right.name),
      ]
    : [ProgressSeries(null, (_) => true)];

/// (session index, value) for each session where the metric has a value.
List<(int, double)> sessionPoints(
  ProgressMetric metric,
  List<ExerciseSession> sessions,
  bool Function(SetEntry) include,
) {
  return [
    for (var i = 0; i < sessions.length; i++)
      if (metric.ofSession(sessions[i].sets.where(include)) case final v?) (i, v),
  ];
}

class PersonalBest {
  PersonalBest(this.value, this.date, this.set);
  final double value;
  final DateTime date;

  /// The set that achieved it (null for session totals like volume).
  final SetEntry? set;
}

/// The best value ever reached, and when it was first reached.
PersonalBest? personalBest(
  ProgressMetric metric,
  List<ExerciseSession> sessions, {
  bool Function(SetEntry)? include,
}) {
  PersonalBest? best;
  for (final session in sessions) {
    final sets =
        include == null ? session.sets : session.sets.where(include).toList();
    if (metric.isSessionTotal) {
      final v = metric.ofSession(sets);
      if (v != null && (best == null || metric.isBetter(v, best.value))) {
        best = PersonalBest(v, session.date, null);
      }
    } else {
      for (final s in sets) {
        final v = metric.ofSet(s);
        if (v != null && (best == null || metric.isBetter(v, best.value))) {
          best = PersonalBest(v, session.date, s);
        }
      }
    }
  }
  return best;
}