import '../../data/database.dart';
import '../../data/exercise_types.dart';

/// 100.0 -> "100", 82.5 -> "82.5"
String fmtNum(double v) {
  final r = double.parse(v.toStringAsFixed(2));
  return r == r.roundToDouble() ? r.toInt().toString() : '$r';
}

/// "90" -> 90 s, "1:30" -> 90 s, "1:02:30" -> 3750 s. Null if invalid/empty.
int? parseDuration(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length > 3) return null;
  var total = 0;
  for (final part in parts) {
    final n = int.tryParse(part.trim());
    if (n == null || n < 0) return null;
    total = total * 60 + n;
  }
  return total;
}

String formatDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

String formatDistance(double meters) =>
    meters >= 1000 ? '${fmtNum(meters / 1000)} km' : '${fmtNum(meters)} m';

/// "60 kg × 8", "BW × 12", "+10 kg × 8", "1:30", "30:00 · 5 km" ...
/// Built from whatever values the set has, so changing an exercise's type
/// never hides logged data.
String formatSet(SetEntry s, TrackingType type) {
  final weight = s.weight == null
      ? null
      : switch (type) {
          TrackingType.bodyweightReps =>
            s.weight == 0 ? 'BW' : '+${fmtNum(s.weight!)} kg',
          TrackingType.assistedReps => '${fmtNum(s.weight!)} kg assist',
          _ => '${fmtNum(s.weight!)} kg',
        };

  final measure = [
    if (s.reps != null) '${s.reps}',
    if (s.durationSeconds != null) formatDuration(s.durationSeconds!),
    if (s.distanceMeters != null) formatDistance(s.distanceMeters!),
  ].join(' · ');

  final String result;
  if (weight == null) {
    result = type == TrackingType.bodyweightReps && measure.isNotEmpty
        ? 'BW × $measure'
        : measure;
  } else {
    result = measure.isEmpty ? weight : '$weight × $measure';
  }
  return result.isEmpty ? '—' : result;
}

/// Same as [formatSet], prefixed with L/R for sided sets and marked
/// "(warm-up)" or "(drop)" where relevant.
String formatSetWithSide(SetEntry s, TrackingType type) {
  final side = s.sideEnum?.short;
  final kind = s.kindEnum;
  final base = formatSet(s, type);
  final withSide = side == null ? base : '$side $base';
  return kind == SetKind.normal
      ? withSide
      : '$withSide (${kind.label.toLowerCase()})';
}

List<String> _labelsForKinds(List<SetKind> kinds) {
  var number = 0;
  var drops = 0;
  final labels = <String>[];
  for (final kind in kinds) {
    switch (kind) {
      case SetKind.warmup:
        drops = 0;
        labels.add('Warm up');
      case SetKind.normal:
        number++;
        drops = 0;
        labels.add('$number');
      case SetKind.drop:
        drops++;
        final base = number == 0 ? 'D' : '${number}D';
        labels.add(drops == 1 ? base : '$base$drops');
    }
  }
  return labels;
}

/// Labels for the sets of one exercise (and one side), in order.
/// Warm-ups are not numbered; normal sets are 1, 2, 3...; a drop set is the
/// previous number plus D (3, then 3D). Keys are the set ids.
Map<int, String> setLabels(List<SetEntry> sets) {
  final labels = _labelsForKinds([for (final s in sets) s.kindEnum]);
  return {for (var i = 0; i < sets.length; i++) sets[i].id: labels[i]};
}

/// The label a new set of [kind] would get after [sets].
String nextSetLabel(List<SetEntry> sets, SetKind kind) =>
    _labelsForKinds([for (final s in sets) s.kindEnum, kind]).last;