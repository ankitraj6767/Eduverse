part of 'workspace_screen.dart';

class _LearningEntryView extends StatelessWidget {
  const _LearningEntryView({
    required this.school,
    required this.runtime,
    required this.open,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(LearningAccess, {required bool guardian}) open;

  @override
  Widget build(BuildContext context) => _WorkspacePager<LearningAccess, Never>(
    load: (_, cancel) =>
        runtime.directory.learningAccess(school, cancel: cancel),
    signOut: runtime.session.signOut,
    errorTitle: 'Learning access could not be verified',
    content: (access, _, _, _) => _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading(
          'Learning courses',
          '${school.displayName} · Published lessons',
        ),
        1 => Card(
          child: ListTile(
            title: const Text('My learning courses'),
            subtitle: const Text(
              'See courses in your current school placement.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(access, guardian: false),
          ),
        ),
        _ => Card(
          child: ListTile(
            title: const Text('Linked learning courses'),
            subtitle: const Text('Choose a child linked to your account.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(access, guardian: true),
          ),
        ),
      },
    ),
  );
}

class _LearningChildrenView extends StatelessWidget {
  const _LearningChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LearningAccess access;
  final ValueChanged<LearningChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<LearningChildrenPage, LearningChildCursor>(
        load: (after, cancel) => runtime.directory.learningChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked learning access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Learning courses',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh linked children',
              );
            }
            if (index == data.children.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.children.isEmpty
                    ? (page == 1
                          ? 'No active children are linked to this account.'
                          : 'No more linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('View published courses'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _LearningCoursesView extends StatelessWidget {
  const _LearningCoursesView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LearningAccess access;
  final LearningChild? child;
  final ValueChanged<PublishedLearningCourse> select;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<LearningCoursesPage, LearningCourseCursor>(
    load: (after, cancel) => runtime.directory.learningCourses(
      school,
      access,
      child: child,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Learning courses could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.courses.length + 3,
      item: (_, index) {
        if (index == 0) {
          final name = data.verifiedChildName;
          return _Heading(
            'Published courses',
            name == null
                ? '${school.displayName} · Your courses'
                : '${school.displayName} · $name',
          );
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh courses',
          );
        }
        if (index == data.courses.length + 2) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.courses.isEmpty
                ? (page == 1
                      ? 'No published courses are available in the current placement.'
                      : 'No more published courses were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final course = data.courses[index - 2];
        return Card(
          child: ListTile(
            title: Text(course.title),
            subtitle: Text(course.subjectLabel),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => select(course),
          ),
        );
      },
    ),
  );
}

class _LearningCourseDetailView extends StatelessWidget {
  const _LearningCourseDetailView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    required this.course,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LearningAccess access;
  final LearningChild? child;
  final PublishedLearningCourse course;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<LearningCourseDetail, Never>(
        load: (_, cancel) => runtime.directory.learningCourseDetail(
          school,
          access,
          course,
          child: child,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Course lessons could not be loaded',
        content: (data, page, first, _) => _List(
          count: data.lessons.length + 3,
          item: (_, index) {
            if (index == 0) {
              final name = data.verifiedChildName;
              return _Heading(
                data.course.title,
                name == null
                    ? data.course.subjectLabel
                    : '${data.course.subjectLabel} · $name',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh course',
              );
            }
            if (index == 2) {
              return Padding(
                padding: const EdgeInsets.all(10),
                child: Text(data.course.summary),
              );
            }
            final lesson = data.lessons[index - 3];
            return Card(
              child: ExpansionTile(
                title: Text('Lesson ${lesson.position}: ${lesson.title}'),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(lesson.body),
                  ),
                ],
              ),
            );
          },
        ),
      );
}
