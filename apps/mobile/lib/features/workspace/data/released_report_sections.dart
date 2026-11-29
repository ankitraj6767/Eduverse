enum ReleasedReportSectionKind {
  exams('Exam results'),
  attendance('Attendance'),
  teacher('Teacher remarks'),
  principal('Principal remarks');

  const ReleasedReportSectionKind(this.readingLabel);
  final String readingLabel;
}

/// This projects section choices from the rendered, already-authorized
/// release only. It does not discover unreleased sections or other reports.
List<T> releasedReportSectionsForReading<T>(
  List<T> released,
  ReleasedReportSectionKind? selected,
  ReleasedReportSectionKind Function(T) kindOf,
) {
  if (selected == null) return released;
  return List.unmodifiable(
    released.where((section) => kindOf(section) == selected),
  );
}
