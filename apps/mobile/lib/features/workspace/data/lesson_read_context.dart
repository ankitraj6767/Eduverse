typedef AssignedLessonContext = ({String zone, bool closed});

final class AssignedLessonContextChanged implements Exception {
  const AssignedLessonContextChanged();
}

/// Return the plan only when both verified read contexts agree. A historical
/// plan on a steadily closed day is still available; it need not use the
/// presently configured school time zone. All callbacks are read-only.
Future<({AssignedLessonContext context, T plan})> readStableAssignedLesson<T>({
  required Future<AssignedLessonContext> Function() readContext,
  required Future<T> Function() readPlan,
  required void Function() ensureCurrent,
}) async {
  final before = await readContext();
  ensureCurrent();
  final plan = await readPlan();
  ensureCurrent();
  final after = await readContext();
  ensureCurrent();
  if (before != after) throw const AssignedLessonContextChanged();
  return (context: after, plan: plan);
}
