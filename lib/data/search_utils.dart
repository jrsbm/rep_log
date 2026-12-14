final _nonAlphanumeric = RegExp(r'[^\p{L}\p{N}]', unicode: true);
final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// "Push-Up" -> "pushup", "Farmer's Walk" -> "farmerswalk"
String collapse(String s) => s.toLowerCase().replaceAll(_nonAlphanumeric, '');

/// "push up" -> ["push", "up"]
List<String> searchTokens(String query) => query
    .toLowerCase()
    .split(_separators)
    .where((t) => t.isNotEmpty)
    .toList();

/// True if every word in [query] appears somewhere in [name],
/// ignoring case, spaces, hyphens and other punctuation.
bool matchesExerciseQuery(String name, String query) {
  final tokens = searchTokens(query);
  if (tokens.isEmpty) return true;
  final haystack = collapse(name);
  return tokens.every(haystack.contains);
}