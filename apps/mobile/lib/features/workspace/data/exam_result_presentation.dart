typedef ExamReleasePresentation<T extends Object> = ({T result, String title});

/// A missing exact result does not distinguish no release from denied
/// access. Do not carry earlier schedule text into that state.
ExamReleasePresentation<T>? bindExactExamRelease<T extends Object>(
  T? result,
  String Function() title,
) {
  if (result == null) return null;
  return (result: result, title: title());
}
