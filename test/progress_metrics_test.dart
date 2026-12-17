import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/repositories/workout_repository.dart';
import 'package:rep_log/features/progress/progress_metrics.dart';

SetEntry _set({
  double? weight,
  int? reps,
  int? seconds,
  double? meters,
  String? side,
  String kind = 'normal',
  int number = 1,
}) =>
    SetEntry(
      id: number,
      workoutExerciseId: 1,
      setNumber: number,
      weight: weight,
      reps: reps,
      durationSeconds: seconds,
      distanceMeters: meters,
      side: side,
      kind: kind,
    );

ExerciseSession _session(DateTime date, List<SetEntry> sets) =>
    ExerciseSession(1, date)..sets.addAll(sets);

void main() {
  test('estimated 1RM uses Epley and skips sets without weight or reps', () {
    const m = ProgressMetric.estimatedOneRepMax;
    expect(m.ofSet(_set(weight: 100, reps: 5)), closeTo(116.67, 0.01));
    expect(m.ofSet(_set(weight: 100, reps: 1)), 100);
    expect(m.ofSet(_set(reps: 5)), isNull);
    expect(m.ofSet(_set(weight: 100)), isNull);
  });

  test('volume is summed per session, best-set metrics take the maximum', () {
    final sets = [_set(weight: 100, reps: 5), _set(weight: 80, reps: 10)];
    expect(ProgressMetric.volume.ofSession(sets), 1300);
    expect(ProgressMetric.heaviest.ofSession(sets), 100);
    expect(ProgressMetric.mostReps.ofSession(sets), 10);
    expect(ProgressMetric.totalReps.ofSession(sets), 15);
  });

  test('least assistance: lower is better and no weight means unassisted', () {
    const m = ProgressMetric.leastAssistance;
    expect(m.ofSession([_set(weight: 30, reps: 5), _set(weight: 20, reps: 5)]),
        20);
    expect(m.ofSet(_set(reps: 5)), 0);

    final sessions = [
      _session(DateTime(2026, 1, 1), [_set(weight: 30, reps: 5)]),
      _session(DateTime(2026, 2, 1), [_set(weight: 10, reps: 5)]),
    ];
    final best = personalBest(m, sessions)!;
    expect(best.value, 10);
    expect(best.date, DateTime(2026, 2, 1));
  });

  test('pace is seconds per km', () {
    expect(ProgressMetric.bestPace.ofSet(_set(seconds: 1800, meters: 5000)), 360);
    expect(ProgressMetric.bestPace.ofSet(_set(seconds: 1800)), isNull);
  });

  test('a personal best keeps the first date it was reached', () {
    final sessions = [
      _session(DateTime(2026, 1, 1), [_set(weight: 100, reps: 5)]),
      _session(DateTime(2026, 2, 1), [_set(weight: 100, reps: 5)]),
    ];
    final best = personalBest(ProgressMetric.heaviest, sessions)!;
    expect(best.value, 100);
    expect(best.date, DateTime(2026, 1, 1));
  });

  test('left and right are tracked separately', () {
    final sessions = [
      _session(DateTime(2026, 1, 1), [
        _set(weight: 20, reps: 8, side: 'left', number: 1),
        _set(weight: 25, reps: 8, side: 'right', number: 1),
      ]),
    ];
    final series = progressSeries(sided: true);
    expect(
        personalBest(ProgressMetric.heaviest, sessions,
                include: series[0].include)!
            .value,
        20);
    expect(
        personalBest(ProgressMetric.heaviest, sessions,
                include: series[1].include)!
            .value,
        25);
  });

  test('sessions without a value are skipped in chart points', () {
    final sessions = [
      _session(DateTime(2026, 1, 1), [_set(weight: 100, reps: 5)]),
      _session(DateTime(2026, 2, 1), [_set(seconds: 60)]),
      _session(DateTime(2026, 3, 1), [_set(weight: 110, reps: 5)]),
    ];
    final points = sessionPoints(
        ProgressMetric.heaviest, sessions, progressSeries(sided: false)[0].include);
    expect(points.map((p) => p.$1), [0, 2]);
  });

  test('warm-up sets never count towards bests or totals', () {
    final sets = [
      _set(weight: 200, reps: 5, kind: 'warmup'),
      _set(weight: 100, reps: 5),
    ];
    expect(ProgressMetric.heaviest.ofSession(sets), 100);
    expect(ProgressMetric.volume.ofSession(sets), 500);
    expect(ProgressMetric.totalReps.ofSession(sets), 5);

    final session = ExerciseSession(1, DateTime(2026, 1, 1))..sets.addAll(sets);
    expect(personalBest(ProgressMetric.heaviest, [session])!.value, 100);
  });
}