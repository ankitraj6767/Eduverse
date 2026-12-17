import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { z } from 'zod';
import { academicView, signedSchool } from '../../../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../../../lib/api';
import { memberLearningEnabled } from '../../../../../../../../../lib/member-learning-api';
import { ownCourseContinuationUrl, readOwnLessonCompletionReview } from '../../../../../../../../../lib/own-course-continuation';
import { ownPublishedLessonCompletionUrl, ownPublishedLessonUrl } from '../../../../../../../../../lib/own-published-lesson';
import { ownStudent } from '../../../../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../../../../homework/frame';
import { RevalidatePrivatePage } from '../../../../../../my-report-cards/print-controls';
import { CourseCompletion, LessonCompletion } from '../../../../../completion-view';

export const metadata: Metadata = {
  title: 'Review my lesson completion', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const lessonScope = z.strictObject({ schoolId: id, courseId: id, lessonId: id });
const query = z.strictObject({ after: id.optional() });

export default async function OwnLessonCompletionReview({ params, searchParams }: {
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
  const state = await academicView(readOwnLessonCompletionReview(token, school.id, courseId, lessonId).catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }));

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Review my lesson completion">
    <RevalidatePrivatePage />
    <p><a href={ownPublishedLessonUrl(school.id, courseId, lessonId, after)}>Back to the focused lesson</a></p>
    <section className="panel" aria-labelledby="lesson-completion">
      <h2 id="lesson-completion">{state?.title ?? 'Lesson completion unavailable'}</h2>
      {state ? <>
        <p>This changes only your own completion record for this lesson, and only when you choose Mark complete.</p>
        <CourseCompletion key={school.id + '/' + courseId + '/' + lessonId}
          initial={{ lessonCount: 1, completed: state.completed ? [state.completed] : [] }}
          compact editable schoolId={school.id} courseId={courseId} lessonTargets={[lessonId]}>
          <LessonCompletion id={lessonId} title={state.title} />
        </CourseCompletion>
        <p><a href={ownCourseContinuationUrl(school.id, courseId, after)}>Check first lesson not marked complete</a></p>
      </> : <>
        <p role="status">The current lesson and its completion status could not be verified. Nothing was changed.</p>
        <p><a href={ownPublishedLessonCompletionUrl(school.id, courseId, lessonId, after)}>Check completion again</a></p>
      </>}
    </section>
  </HomeworkFrame>;
}
