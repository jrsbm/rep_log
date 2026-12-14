import 'package:flutter_test/flutter_test.dart';
import 'package:rep_log/data/search_utils.dart'; // adjust package name

void main() {
  test('spaces, hyphens and joined spelling all find Push-Up', () {
    for (final q in ['push up', 'pushup', 'push-up', 'PUSH UP', ' push up ']) {
      expect(matchesExerciseQuery('Push-Up', q), true, reason: q);
    }
  });

  test('matches inside a word', () {
    expect(matchesExerciseQuery('Hyperextension', 'extension'), true);
  });

  test('word order does not matter', () {
    expect(matchesExerciseQuery('Bench Press', 'press bench'), true);
  });

  test('ignores apostrophes', () {
    expect(matchesExerciseQuery("Farmer's Walk", 'farmers walk'), true);
  });

  test('empty query matches everything', () {
    expect(matchesExerciseQuery('Squat', ''), true);
    expect(matchesExerciseQuery('Squat', '   '), true);
  });

  test('non-matching query is rejected', () {
    expect(matchesExerciseQuery('Squat', 'deadlift'), false);
  });
}