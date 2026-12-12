typedef HomeworkAnswerStamp = ({
  int revision,
  String answer,
  DateTime submittedAt,
});

final class HomeworkFeedbackSubmissionInconsistent implements Exception {
  const HomeworkFeedbackSubmissionInconsistent();
}

/// Bound a released feedback read to the submission already on screen.
/// A feedback response, present or absent, is not current until the same
/// exact submission is freshly rechecked. It may have changed or become
/// unavailable while feedback was loading. No other assignment is read.
Future<({A? changedAnswer, F? feedback})?>
readBoundHomeworkFeedback<A extends Object, F extends Object>({
  required A shown,
  required HomeworkAnswerStamp Function(A) stamp,
  required Future<A> Function() readAnswer,
  required Future<F?> Function(A) readFeedback,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent()) return null;
  final baseline = stamp(shown);
  bool newerThanShown(A candidate) {
    final observation = stamp(candidate);
    if (observation.revision < baseline.revision ||
        (observation.revision == baseline.revision &&
            (observation.answer != baseline.answer ||
                !observation.submittedAt.isAtSameMomentAs(
                  baseline.submittedAt,
                )))) {
      throw const HomeworkFeedbackSubmissionInconsistent();
    }
    return observation.revision > baseline.revision;
  }

  final before = await readAnswer();
  if (!isCurrent()) return null;
  if (newerThanShown(before)) return (changedAnswer: before, feedback: null);

  final feedback = await readFeedback(before);
  if (!isCurrent()) return null;

  final after = await readAnswer();
  if (!isCurrent()) return null;
  return newerThanShown(after)
      ? (changedAnswer: after, feedback: null)
      : (changedAnswer: null, feedback: feedback);
}
