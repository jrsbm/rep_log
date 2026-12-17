import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../../data/import_models.dart';
import '../../data/providers.dart';
import '../../data/repositories/workout_repository.dart';
import 'workbook_reader.dart';

/// What importing a file would do, shown before anything is written.
class ImportPreview {
  ImportPreview({
    required this.plan,
    required this.newWorkouts,
    required this.duplicateCount,
    required this.newExercises,
    required this.warnings,
  });

  final ImportPlan plan;
  final List<WorkoutDraft> newWorkouts;
  final int duplicateCount;
  final List<ExerciseDraft> newExercises;
  final List<String> warnings;

  bool get hasErrors => plan.errors.isNotEmpty;
  bool get isEmpty => newWorkouts.isEmpty && newExercises.isEmpty;

  int get setCount => newWorkouts.fold(
      0, (a, w) => a + w.entries.fold(0, (b, e) => b + e.sets.length));
}

/// The database contents as drafts, so they can be compared with a file.
List<WorkoutDraft> draftsFromExportData(ExportData data) {
  final exercises = {for (final e in data.exercises) e.id: e};
  final entriesByWorkout = <int, List<WorkoutExercise>>{};
  for (final e in data.entries) {
    entriesByWorkout.putIfAbsent(e.workoutId, () => []).add(e);
  }
  final setsByEntry = <int, List<SetEntry>>{};
  for (final s in data.sets) {
    setsByEntry.putIfAbsent(s.workoutExerciseId, () => []).add(s);
  }

  final result = <WorkoutDraft>[];
  for (final w in data.workouts) {
    final draft = WorkoutDraft(DateTime(w.date.year, w.date.month, w.date.day));
    var nextGroup = 1;

    for (final entry in entriesByWorkout[w.id] ?? const <WorkoutExercise>[]) {
      final exercise = exercises[entry.exerciseId];
      if (exercise == null) continue;

      final entryDraft = EntryDraft(exercise.name, note: entry.note);
      for (final s in setsByEntry[entry.id] ?? const <SetEntry>[]) {
        entryDraft.sets.add(SetDraft(
          side: s.sideEnum,
          kind: s.kindEnum,
          weight: s.weight,
          reps: s.reps,
          durationSeconds: s.durationSeconds,
          distanceMeters: s.distanceMeters,
          rpe: s.rpe,
        ));
      }

      // Number the supersets 1, 2, 3 like the export does.
      if (entry.supersetWithPrevious && draft.entries.isNotEmpty) {
        final before = draft.entries.last;
        before.supersetGroup ??= nextGroup++;
        entryDraft.supersetGroup = before.supersetGroup;
      }
      draft.entries.add(entryDraft);
    }
    result.add(draft);
  }
  return result;
}

class ImportService {
  ImportService(this._repo);
  final WorkoutRepository _repo;

  /// Lets the user pick a file and reads it. Null if they cancel.
  Future<ImportPreview?> pickAndPreview() async {
    final file = await openFile(acceptedTypeGroups: [
      XTypeGroup(
        label: 'Excel workbook',
        extensions: const ['xlsx'],
        mimeTypes: const [
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ],
      ),
    ]);
    if (file == null) return null;

    final bytes = await file.readAsBytes();
    // Reading a big workbook can take a moment, so do it off the UI thread.
    final plan = await compute<List<int>, ImportPlan>(readWorkbook, bytes);
    return buildPreview(plan);
  }

  /// Compares a plan with what is already in the app.
  Future<ImportPreview> buildPreview(ImportPlan plan) async {
    final existing = await _repo.loadExportData();

    final known = {
      for (final d in draftsFromExportData(existing)) d.fingerprint,
    };
    final newWorkouts = <WorkoutDraft>[];
    var duplicates = 0;
    for (final w in plan.workouts) {
      if (known.contains(w.fingerprint)) {
        duplicates++;
      } else {
        newWorkouts.add(w);
      }
    }

    final byName = {
      for (final e in existing.exercises) e.name.toLowerCase(): e,
    };
    final newExercises = [
      for (final e in plan.exercises.values)
        if (!byName.containsKey(e.name.toLowerCase())) e,
    ];

    final warnings = [...plan.warnings];
    for (final d in plan.exercises.values) {
      final e = byName[d.name.toLowerCase()];
      if (e != null && e.type != d.type) {
        warnings.add('"${e.name}" is "${d.type.label}" in the file but '
            '"${e.type.label}" in the app. The app\'s setting is kept.');
      }
    }

    return ImportPreview(
      plan: plan,
      newWorkouts: newWorkouts,
      duplicateCount: duplicates,
      newExercises: newExercises,
      warnings: warnings,
    );
  }

  Future<void> apply(ImportPreview preview) => _repo.importDrafts(
        newExercises: preview.newExercises,
        workouts: preview.newWorkouts,
      );
}

final importServiceProvider = Provider<ImportService>(
  (ref) => ImportService(ref.watch(workoutRepositoryProvider)),
);