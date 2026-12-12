part of 'school_directory.dart';

class StudentHomeworkFeedback {
  const StudentHomeworkFeedback._({
    required this.score,
    required this.maxScore,
    required this.comment,
    required this.gradedAt,
  });

  final int score;
  final int maxScore;
  final String comment;
  final DateTime gradedAt;

  static StudentHomeworkFeedback _parse(
    Map<String, Object?> body,
    StudentHomeworkAnswer answer,
  ) {
    final revision = _homeworkRevision(body['submissionRevision']);
    _homeworkRevision(body['revision']);
    final score = body['score'];
    final max = body['maxScore'];
    final comment = body['comment'];
    if (body['published'] != true ||
        revision != answer.revision ||
        score is! int ||
        max is! int ||
        max < 1 ||
        max > 1000 ||
        score < 0 ||
        score > max ||
        comment is! String ||
        comment.length > 2000) {
      throw _invalid;
    }
    return StudentHomeworkFeedback._(
      score: score,
      maxScore: max,
      comment: comment,
      gradedAt: _directoryInstant(body, 'gradedAt'),
    );
  }
}

extension StudentHomeworkFeedbackDirectory on SchoolDirectory {
  Future<StudentHomeworkFeedback?> myHomeworkFeedback(
    SchoolMembership school,
    MyStudentAccess student,
    StudentHomework task,
    StudentHomeworkAnswer answer, {
    CancelToken? cancel,
  }) async {
    final path = _ownHomeworkPath(school, student, task);
    if (answer._scope != task._scope ||
        answer._assignmentId != task.assignment._homeworkId) {
      throw _forbidden;
    }
    return _read<StudentHomeworkFeedback?>(
      '$path/feedback',
      cancel: cancel,
      requireCompleteResponse: true,
      onNotFound: () => null,
      parse: (body) {
        if (body is! Map<String, Object?>) throw _invalid;
        return StudentHomeworkFeedback._parse(body, answer);
      },
    );
  }
}
