/// The case and history are independently read. Never combine an older
/// header with newer history, or disagree on the stage of one exact revision.
/// A bounded page may not contain the case's current revision at all.
bool admissionProgressIsCoherent({
  required int revision,
  required String currentStage,
  required String currentLabel,
  required Map<String, String> stageLabels,
  required Iterable<({int revision, String? from, String to})> page,
  int? priorCursorRevision,
}) {
  if (stageLabels[currentStage] != currentLabel ||
      (priorCursorRevision != null && priorCursorRevision > revision)) {
    return false;
  }
  for (final event in page) {
    final from = event.from;
    if (event.revision > revision ||
        (event.revision == revision && event.to != currentStage) ||
        !stageLabels.containsKey(event.to) ||
        (from != null && !stageLabels.containsKey(from))) {
      return false;
    }
  }
  return true;
}
