import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../common/format.dart';

/// The set whose values to suggest for a new set of [kind].
///
/// All lists are for the same exercise, oldest set first:
/// - [current]: sets already logged today on the same side
/// - [otherSideCurrent]: sets logged today on the other side (sided exercises)
/// - [previous]: the same side during the last session of this exercise
/// - [previousOtherSide]: the other side during that session
SetEntry? suggestSet({
  required SetKind kind,
  required List<SetEntry> current,
  List<SetEntry> otherSideCurrent = const [],
  List<SetEntry> previous = const [],
  List<SetEntry> previousOtherSide = const [],
}) {
  // What the new set would be called: "2", "Warm up", "3D"...
  final label = nextSetLabel(current, kind);

  SetEntry? withLabel(List<SetEntry> sets) {
    final labels = setLabels(sets);
    for (final s in sets) {
      if (labels[s.id] == label) return s;
    }
    return null;
  }

  // The latest set of the same kind, or else the latest working set.
  SetEntry? latest(List<SetEntry> sets) {
    final sameKind = sets.where((s) => s.kindEnum == kind).toList();
    if (sameKind.isNotEmpty) return sameKind.last;
    final working = sets.where((s) => !s.isWarmup).toList();
    return working.isEmpty ? null : working.last;
  }

  return withLabel(otherSideCurrent) ?? // R2 after L2 is done: same as L2
      withLabel(previous) ?? // the same set last time
      latest(current) ??
      latest(previous) ??
      latest(otherSideCurrent) ??
      latest(previousOtherSide);
}