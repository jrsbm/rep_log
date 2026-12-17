import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/repositories/workout_repository.dart';
import 'package:rep_log/features/statistics/statistics_calculator.dart';

WorkoutSummary _summary(
  DateTime date, {
  int sets = 0,
  double volume = 0,
  int reps = 0,
  List<String> names = const ['Squat'],
}) {
  final s = WorkoutSummary(Workout(id: date.millisecondsSinceEpoch, date: date));
  s.exerciseNames.addAll(names);
  s.setCount = sets;
  s.volume = volume;
  s.repCount = reps;
  return s;
}

Exercise _exercise({bool sided = false}) => Exercise(
      id: 1,
      name: 'Bench Press',
      muscleGroup: 'Chest',
      isCustom: false,
      trackingType: 'weightReps',
      isUnilateral: sided,
    );

SetEntry _set(double weight, int reps, {String? side}) => SetEntry(
      id: 1,
      workoutExerciseId: 1,
      setNumber: 1,
      weight: weight,
      reps: reps,
      side: side,
      kind: 'normal',
    );

ExerciseSession _session(int id, DateTime date, List<SetEntry> sets) =>
    ExerciseSession(id, date)..sets.addAll(sets);

void main() {
  // Wednesday 16 December 2026; its week starts on Monday 14 December.
  final now = DateTime(2026, 12, 16);

  test('weekly buckets start on Monday and include empty weeks', () {
    final buckets = buildBuckets(
      [
        _summary(DateTime(2026, 12, 15), sets: 10, volume: 1000, reps: 50),
        _summary(DateTime(2026, 12, 8), sets: 5, reps: 25),
        _summary(DateTime(2026, 12, 7), sets: 5, reps: 25), // Monday
        _summary(DateTime(2026, 11, 29), sets: 99), // before the range
        _summary(DateTime(2026, 12, 9), names: const []), // empty workout
      ],
      StatsPeriod.week,
      count: 3,
      now: now,
    );

    expect(buckets.map((b) => b.start),
        [DateTime(2026, 11, 30), DateTime(2026, 12, 7), DateTime(2026, 12, 14)]);
    expect(buckets.map((b) => b.workouts), [0, 2, 1]);
    expect(buckets.map((b) => b.sets), [0, 10, 10]);
    expect(buckets.last.volume, 1000);
    expect(buckets.last.reps, 50);
  });

  test('monthly buckets', () {
    final buckets = buildBuckets(
      [
        _summary(DateTime(2026, 12, 1)),
        _summary(DateTime(2026, 11, 30)),
        _summary(DateTime(2026, 10, 5)),
        _summary(DateTime(2026, 10, 6)),
      ],
      StatsPeriod.month,
      count: 3,
      now: now,
    );

    expect(buckets.map((b) => b.start),
        [DateTime(2026, 10), DateTime(2026, 11), DateTime(2026, 12)]);
    expect(buckets.map((b) => b.workouts), [2, 1, 1]);
  });

  test('the first session is a baseline, later improvements are PRs', () {
    final history = ExerciseHistory(_exercise())
      ..sessions.addAll([
        _session(1, DateTime(2026, 1, 1), [_set(100, 5)]),
        _session(2, DateTime(2026, 2, 1), [_set(100, 5)]), // same, no PR
        _session(3, DateTime(2026, 3, 1), [_set(105, 5)]),
      ]);

    final events = findPrEvents([history]);

    expect(events, hasLength(1));
    expect(events.single.date, DateTime(2026, 3, 1));
    expect(events.single.value, closeTo(122.5, 0.01));
    expect(events.single.previous, closeTo(116.67, 0.01));
  });

  test('left and right are tracked separately', () {
    final history = ExerciseHistory(_exercise(sided: true))
      ..sessions.addAll([
        _session(1, DateTime(2026, 1, 1),
            [_set(20, 8, side: 'left'), _set(25, 8, side: 'right')]),
        _session(2, DateTime(2026, 2, 1),
            [_set(22.5, 8, side: 'left'), _set(20, 8, side: 'right')]),
      ]);

    final events = findPrEvents([history]);

    expect(events, hasLength(1)); // only the left side improved
    expect(events.single.side?.name, 'left');
  });

  test('events are sorted so the most recent PR is last', () {
    final early = ExerciseHistory(_exercise())
      ..sessions.addAll([
        _session(1, DateTime(2026, 1, 1), [_set(100, 5)]),
        _session(2, DateTime(2026, 2, 1), [_set(110, 5)]),
      ]);
    final late = ExerciseHistory(_exercise())
      ..sessions.addAll([
        _session(3, DateTime(2026, 2, 5), [_set(60, 5)]),
        _session(4, DateTime(2026, 4, 1), [_set(70, 5)]),
      ]);

    final events = findPrEvents([late, early]);

    expect(events.map((e) => e.date),
        [DateTime(2026, 2, 1), DateTime(2026, 4, 1)]);
  });
}