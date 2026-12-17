import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { z } from 'zod';
import { academicView, signedSchool } from '../../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../../lib/api';
import { memberLearningEnabled, readOwnPublishedLesson } from '../../../../../../../../lib/member-learning-api';
import { memberLearningUrl } from '../../../../../../../../lib/member-learning-contracts';
import { ownPublishedLessonAnchor, ownPublishedLessonCompletionUrl, ownPublishedLessonUrl } from '../../../../../../../../lib/own-published-lesson';
import { ownStudent } from '../../../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../../../homework/frame';
import { RevalidatePrivatePage } from '../../../../../my-report-cards/print-controls';
import styles from '../../../../learning.module.css';

export const metadata: Metadata = {
  title: 'Focused lesson reader', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const lessonScope = z.strictObject({ schoolId: id, courseId: id, lessonId: id });
const query = z.strictObject({ after: id.optional() });

export default async function FocusedOwnLesson({ params, searchParams }: {
  params: Promise<{ schoolId: string; courseId: string; lessonId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const scope = lessonScope.safeParse(await params);
  const input = query.safeParse(await searchParams);
  if (!scope.success || !input.success) notFound();
  const { schoolId, courseId, lessonId } = scope.data;
  const after = input.data.after && input.data.after < courseId ? input.data.after : undefined;
  const { school, token } = await signedSchool(schoolId);
  if (!await academicView(memberLearningEnabled(token, school.id))) notFound();
  await academicView(ownStudent(token, school.id));
  const lesson = await academicView(readOwnPublishedLesson(token, school.id, courseId, lessonId).catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return undefined;
  }));
  if (lesson === null) notFound();

  const back = memberLearningUrl(school.id, { view: 'self', after, course: courseId }) +
    (lesson ? '#' + ownPublishedLessonAnchor(lesson.lesson.position) : '');
  const toLesson = (selected: string) => ownPublishedLessonUrl(school.id, courseId, selected, after);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Focused lesson reader">
    <RevalidatePrivatePage />
    <p><a href={back}>Back to my course</a></p>
    {lesson ? <article className="panel" aria-labelledby="focused-lesson-title">
      <p className="eyebrow">{lesson.subjectLabel} · {lesson.courseTitle}</p>
      <h2 id="focused-lesson-title">{lesson.lesson.title}</h2>
      <p className="hint">Lesson {lesson.lesson.position}</p>
      <p className={styles.plain}>{lesson.lesson.body}</p>
      {(lesson.previous || lesson.next) && <nav className={styles.actions} aria-label="Published lessons in this course">
        {lesson.previous && <a className="button secondary" href={toLesson(lesson.previous)}>Previous lesson</a>}
        {lesson.next && <a className="button secondary" href={toLesson(lesson.next)}>Next lesson</a>}
      </nav>}
      <p className="hint">Reading this page does not change lesson completion.</p>
      <p><a className="button secondary" href={ownPublishedLessonCompletionUrl(school.id, courseId, lessonId, after)}>
        Review completion for this lesson
      </a></p>
    </article> : <section className="panel" aria-labelledby="focused-lesson-unavailable">
      <h2 id="focused-lesson-unavailable">Lesson unavailable</h2>
      <p role="status">The published lesson could not be verified. No lesson content is shown.</p>
      <a className="button secondary" href={toLesson(lessonId)}>Check this lesson again</a>
    </section>}
  </HomeworkFrame>;
}
