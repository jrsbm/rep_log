import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/providers.dart';
import '../../data/repositories/workout_repository.dart';
import 'workbook_builder.dart';

class ExportService {
  ExportService(this._repo);
  final WorkoutRepository _repo;

  static const mimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// Writes the export to a temporary file. Null if there is nothing to export.
  Future<File?> exportToFile({DateTime? now}) async {
    final data = await _repo.loadExportData();
    if (data.workouts.isEmpty) return null;

    // Building a big workbook can take a moment, so do it off the UI thread.
    final bytes = await compute(buildWorkbook, data);

    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyy-MM-dd').format(now ?? DateTime.now());
    final file = File(p.join(dir.path, 'replog-export-$stamp.xlsx'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

final exportServiceProvider = Provider<ExportService>(
  (ref) => ExportService(ref.watch(workoutRepositoryProvider)),
);