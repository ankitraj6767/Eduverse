part of 'school_directory.dart';

class LearningProgress {
  const LearningProgress._(this.lessonCount, this._completed);

  final int lessonCount;
  final Map<PublishedLearningLesson, DateTime> _completed;

  int get completedCount => _completed.length;
  DateTime? completedOn(PublishedLearningLesson lesson) => _completed[lesson];
}

enum LearningCompletionIssue {
  denied,
  signedOut,
  preflightUnavailable,
  unconfirmed,
}

class LearningCompletionFailure implements Exception {
  const LearningCompletionFailure(this.issue);

  final LearningCompletionIssue issue;
}

extension MemberLearningProgressDirectory on SchoolDirectory {
  Future<LearningProgress> learningProgress(
    SchoolMembership school,
    LearningAccess access,
    LearningCourseDetail detail, {
    LearningChild? child,
    CancelToken? cancel,
  }) async {
    final scope = _learningScope(school);
    final course = detail.course;
    if (access._scope != scope ||
        course._scope != scope ||
        course._child != child?._id ||
        (child != null && child._scope != scope)) {
      throw _forbidden;
    }
    await _verifyLearningAudience(school, scope, child, cancel);
    final result = await _getObject(
      '${_learningPath(school, child)}/${course._courseId}/progress',
      cancel: cancel,
      parse: (row) {
        final count = row['lessonCount'];
        final wire = row['completed'];
        if (count is! int ||
            count != detail.lessons.length ||
            wire is! List ||
            wire.length > count) {
          throw _invalid;
        }
        final lessons = {
          for (final lesson in detail.lessons) lesson._id: lesson,
        };
        final completed = <PublishedLearningLesson, DateTime>{};
        var lastPosition = 0;
        for (final item in wire) {
          if (item is! Map<String, Object?>) throw _invalid;
          final lesson = lessons[_id(item, 'lessonId')];
          if (lesson == null || lesson.position <= lastPosition) throw _invalid;
          completed[lesson] = _date(item, 'completedOn');
          lastPosition = lesson.position;
        }
        return LearningProgress._(count, Map.unmodifiable(completed));
      },
    );
    if (scope != _learningScope(school)) throw _forbidden;
    return result;
  }

  Future<void> completeLearningLesson(
    SchoolMembership school,
    LearningAccess access,
    LearningCourseDetail detail,
    PublishedLearningLesson lesson, {
    required CancelToken cancel,
  }) async {
    final scope = _learningScope(school);
    final course = detail.course;
    const denied = LearningCompletionFailure(LearningCompletionIssue.denied);
    const signedOut = LearningCompletionFailure(
      LearningCompletionIssue.signedOut,
    );
    const unavailable = LearningCompletionFailure(
      LearningCompletionIssue.preflightUnavailable,
    );
    const unconfirmed = LearningCompletionFailure(
      LearningCompletionIssue.unconfirmed,
    );
    if (access._scope != scope ||
        course._scope != scope ||
        course._child != null ||
        !detail.lessons.contains(lesson)) {
      throw denied;
    }
    final AccessLease lease;
    try {
      await _verifyLearningAudience(school, scope, null, cancel);
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden => denied,
        DirectoryFailureKind.signInRequired => signedOut,
        _ => unavailable,
      };
    } catch (_) {
      throw unavailable;
    }
    bool stillCurrent() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _learningScope(school);
    if (!stillCurrent()) throw signedOut;
    try {
      final response = await _dio.put<Object?>(
        '${_learningPath(school, null)}/${course._courseId}/lessons/${lesson._id}/completion',
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!stillCurrent()) throw signedOut;
      final body = response.data;
      if (body is! Map<String, Object?> ||
          _id(body, 'lessonId') != lesson._id) {
        throw unconfirmed;
      }
      _date(body, 'completedOn');
    } on DioException catch (error) {
      if (!stillCurrent()) throw signedOut;
      throw switch (error.response?.statusCode) {
        401 => signedOut,
        403 || 404 => denied,
        _ => unconfirmed,
      };
    } on LearningCompletionFailure {
      rethrow;
    } catch (_) {
      if (!stillCurrent()) throw signedOut;
      throw unconfirmed;
    }
  }
}
