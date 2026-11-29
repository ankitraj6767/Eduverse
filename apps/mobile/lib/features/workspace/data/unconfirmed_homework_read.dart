/// An ambiguous write is never permission to send again. An existing exact
/// GET may confirm only that a recorded answer is readable, not which attempt
/// produced it. No answer, payload, or receipt identity crosses this check.
Future<bool> verifyUnconfirmedHomeworkPresence({
  required bool Function() isCurrent,
  required Future<void> Function() readExactAnswer,
}) async {
  if (!isCurrent()) return false;
  await readExactAnswer();
  return isCurrent();
}
