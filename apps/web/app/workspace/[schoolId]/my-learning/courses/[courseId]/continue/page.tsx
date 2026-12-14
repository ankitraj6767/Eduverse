import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../lib/api';
import { memberLearningUrl } from '../../../../../../../lib/member-learning-contracts';
import {
  ownCourseContinuationQuery, ownCourseContinuationUrl, readOwnCourseContinuation,
} from '../../../../../../../lib/own-course-continuation';
import { ownPublishedLessonAnchor, ownPublishedLessonUrl } from '../../../../../../../lib/own-published-lesson';
import { HomeworkFrame } from '../../../../homework/frame';
import { RevalidatePrivatePage } from '../../../../my-report-cards/print-controls';

export const metadata: Metadata = {
  title: 'Continue my published course', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function OwnCourseContinuationPage({ params, searchParams }: {
  params: Promise<{ schoolId: string; courseId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, courseId } = await params;
  const query = ownCourseContinuationQuery(schoolId, courseId, await searchParams);
  if (!query) notFound();
  const { school, token } = await signedSchool(query.school);
  const choice = await academicView(readOwnCourseContinuation(token, school.id, query.course).catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }));
  const back = memberLearningUrl(school.id, { view: 'self', course: query.course, after: query.after });
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school portal" title="Continue my published course">
    <RevalidatePrivatePage />
    <p><a href={back}>Back to my course</a></p>
    <section className="panel" aria-labelledby="course-next">
      <h2 id="course-next">First lesson not marked complete</h2>
      {choice?.kind === 'lesson' ? <>
        <p>Lesson {choice.lesson.position}: {choice.lesson.title}</p>
        <p><a className="button secondary"
          href={ownPublishedLessonUrl(school.id, query.course, choice.lesson.id, query.after)}>Open this focused lesson</a></p>
        <p><a href={back + '#' + ownPublishedLessonAnchor(choice.lesson.position)}>Go to this lesson in my course</a></p>
      </> : choice?.kind === 'all' ? <p>Every currently published lesson in this course is marked complete.</p>
        : <p role="status">The next lesson could not be verified. No lesson is shown.</p>}
      <p>Checking or opening the lesson does not change recorded progress.</p>
      <a className="button secondary" href={ownCourseContinuationUrl(school.id, query.course, query.after)}>
        Check this course again
      </a>
    </section>
  </HomeworkFrame>;
}
