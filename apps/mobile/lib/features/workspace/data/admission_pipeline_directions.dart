/// Direct configured destinations for a stage in an already validated
/// workflow. Use stage identity, not display labels, and preserve the
/// workflow's stage order independently of edge ordering.
List<T> configuredAdmissionDestinations<T>(
  List<T> stages,
  List<(T, T)> transitions,
  T stage,
) {
  if (!stages.contains(stage)) return List<T>.empty();
  final direct = <T>{
    for (final (from, to) in transitions)
      if (from == stage) to,
  };
  return List.unmodifiable(stages.where(direct.contains));
}
