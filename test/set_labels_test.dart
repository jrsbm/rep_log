import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/database.dart'; // adjust package name
import 'package:rep_log/data/exercise_types.dart';
import 'package:rep_log/features/common/format.dart';
import 'package:rep_log/features/workout/set_suggestion.dart';

var _nextId = 1;

SetEntry _set(SetKind kind, {double? weight, int? reps}) => SetEntry(
      id: _nextId++,
      workoutExerciseId: 1,
      setNumber: 1,
      weight: weight,
      reps: reps,
      kind: kind.name,
    );

List<String> _labels(List<SetKind> kinds) {
  final sets = [for (final k in kinds) _set(k)];
  final labels = setLabels(sets);
  return [for (final s in sets) labels[s.id]!];
}

void main() {
  group('set labels', () {
    test('warm-ups are not numbered; numbering starts at the first normal set', () {
      expect(
        _labels([SetKind.warmup, SetKind.warmup, SetKind.normal, SetKind.normal]),
        ['Warm up', 'Warm up', '1', '2'],
      );
    });

    test('a drop set is the previous number plus D', () {
      expect(
        _labels([
          SetKind.normal, SetKind.normal, SetKind.normal,
          SetKind.drop, SetKind.drop, SetKind.normal,
        ]),
        ['1', '2', '3', '3D', '3D2', '4'],
      );
    });

    test('a drop set with no normal set before it is just D', () {
      expect(_labels([SetKind.warmup, SetKind.drop]), ['Warm up', 'D']);
    });

    test('nextSetLabel says what a new set would be called', () {
      final sets = [_set(SetKind.warmup), _set(SetKind.normal)];
      expect(nextSetLabel(sets, SetKind.normal), '2');
      expect(nextSetLabel(sets, SetKind.warmup), 'Warm up');
      expect(nextSetLabel(sets, SetKind.drop), '1D');
    });
  });

  group('set suggestions', () {
    test('suggests the same set as last time', () {
      final previous = [
        _set(SetKind.normal, weight: 10, reps: 10),
        _set(SetKind.normal, weight: 20, reps: 10),
      ];

      final first =
          suggestSet(kind: SetKind.normal, current: [], previous: previous);
      expect(first!.weight, 10);

      // Whatever you did in set 1 today, set 2 follows last time's set 2.
      final today = [_set(SetKind.normal, weight: 12, reps: 8)];
      final second =
          suggestSet(kind: SetKind.normal, current: today, previous: previous);
      expect(second!.weight, 20);
      expect(second.reps, 10);
    });

    test('warm-ups do not shift the numbering of the normal sets', () {
      final previous = [
        _set(SetKind.warmup, weight: 40, reps: 5),
        _set(SetKind.normal, weight: 100, reps: 5),
        _set(SetKind.normal, weight: 110, reps: 5),
      ];

      // No warm-up today: the first normal set follows last time's set 1.
      expect(
        suggestSet(kind: SetKind.normal, current: [], previous: previous)!.weight,
        100,
      );
      // A warm-up follows last time's warm-up.
      expect(
        suggestSet(kind: SetKind.warmup, current: [], previous: previous)!.weight,
        40,
      );
    });

    test('with more sets than last time it copies the latest set', () {
      final previous = [_set(SetKind.normal, weight: 10, reps: 10)];
      final today = [
        _set(SetKind.normal, weight: 12, reps: 10),
      ];
      final suggestion =
          suggestSet(kind: SetKind.normal, current: today, previous: previous);
      expect(suggestion!.weight, 12);
    });

    test('the other side\'s set with the same number comes first', () {
      final lefts = [
        _set(SetKind.normal, weight: 30, reps: 8),
        _set(SetKind.normal, weight: 32.5, reps: 8),
      ];
      final rights = [_set(SetKind.normal, weight: 30, reps: 7)];
      final previousRights = [
        _set(SetKind.normal, weight: 28, reps: 8),
        _set(SetKind.normal, weight: 28, reps: 8),
      ];

      // Adding R2 after L2 is done: same as L2, not R1 and not last time.
      final suggestion = suggestSet(
        kind: SetKind.normal,
        current: rights,
        otherSideCurrent: lefts,
        previous: previousRights,
      );
      expect(suggestion!.weight, 32.5);
    });

    test('without a set on the other side it uses last time', () {
      final previousRights = [_set(SetKind.normal, weight: 28, reps: 8)];
      final suggestion = suggestSet(
        kind: SetKind.normal,
        current: [],
        otherSideCurrent: [],
        previous: previousRights,
      );
      expect(suggestion!.weight, 28);
    });

    test('nothing logged anywhere means no suggestion', () {
      expect(suggestSet(kind: SetKind.normal, current: []), isNull);
    });
  });
}