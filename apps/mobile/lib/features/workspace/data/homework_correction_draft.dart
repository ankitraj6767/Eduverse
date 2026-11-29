enum HomeworkSubmitFailureKind {
  invalidInput,
  signInRequired,
  denied,
  conflict,
  deadline,
  unconfirmed,
}

/// Restore exact text for manual correction only after a definite input
/// rejection of this active attempt. This is not permission to resend it.
String? homeworkCorrectionDraft({
  required HomeworkSubmitFailureKind failure,
  required bool currentAttempt,
  required String attemptedText,
}) => currentAttempt && failure == HomeworkSubmitFailureKind.invalidInput
    ? attemptedText
    : null;
