type Lesson = { id: string; position: number; title: string; body: string };
type Course = { id: string; title: string; subjectLabel: string };

export function selectOwnPublishedLesson(scope: { course: string; lesson: string },
    state: { course: Course; lessons: readonly Lesson[] }) {
  if (state.course.id !== scope.course ||
      state.lessons.filter(({ id }) => id === scope.lesson).length !== 1) return null;
  const index = state.lessons.findIndex(({ id }) => id === scope.lesson);
  const { id, position, title, body } = state.lessons[index];
  // Only the selected body crosses the server-render boundary. Adjacent lessons are links,
  // not metadata, previews, output/cache state, or inferred completion.
  return {
    courseTitle: state.course.title, subjectLabel: state.course.subjectLabel, lesson: { id, position, title, body },
    previous: state.lessons[index - 1]?.id, next: state.lessons[index + 1]?.id,
  };
}

/** A local fragment on the freshly authorized course page, never an API selector. */
export function ownPublishedLessonAnchor(position: number) {
  return 'course-lesson-' + position;
}

export function ownPublishedLessonUrl(school: string, course: string, lesson: string, after?: string) {
  const root = '/workspace/' + school + '/my-learning/courses/' + course + '/lessons/' + lesson;
  return after && after < course ? root + '?' + new URLSearchParams({ after }) : root;
}

export function ownPublishedLessonCompletionUrl(school: string, course: string, lesson: string, after?: string) {
  return ownPublishedLessonUrl(school, course, lesson) + '/completion' +
    (after && after < course ? '?' + new URLSearchParams({ after }) : '');
}
