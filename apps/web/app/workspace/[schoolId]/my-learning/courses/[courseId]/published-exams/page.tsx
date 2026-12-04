import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../lib/academic-view';
import { ApiError, response } from '../../../../../../../lib/api';
import { memberLearningUrl } from '../../../../../../../lib/member-learning-contracts';
import {
  ownCourseExamPageInput, ownCoursePublishedExamsApiPath, ownCoursePublishedExamsUrl, verifiedOwnCoursePublishedExams,
} from '../../../../../../../lib/own-course-published-exams';
import { HomeworkFrame } from '../../../../homework/frame';
import { RevalidatePrivatePage } from '../../../../my-report-cards/print-controls';

export const metadata: Metadata = {
  title: 'Published exams for this class and subject', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function OwnCoursePublishedExamsPage({ params, searchParams }: {
  params: Promise<{ schoolId: string; courseId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, courseId } = await params;
  const query = ownCourseExamPageInput(courseId, await searchParams);
  if (!query) notFound();
  const { school, token } = await signedSchool(schoolId);
  const read = async () => verifiedOwnCoursePublishedExams(
    await response(ownCoursePublishedExamsApiPath(school.id, query.courseId), token), query.courseId);
  const schedule = await academicView(read().catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }));
  const back = memberLearningUrl(school.id, { view: 'self', course: query.courseId, after: query.after });
  const checkAgain = ownCoursePublishedExamsUrl(school.id, query.courseId, query.after);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school portal" title="Published exams for this class and subject">
    <RevalidatePrivatePage />
    <p><a href={back}>Back to my course</a></p>
    {schedule ? <section className="panel" aria-labelledby="published-course-exam-heading">
      <h2 id="published-course-exam-heading">Published schedule</h2>
      <p>From <time dateTime={schedule.fromSchoolDay}>{schedule.fromSchoolDay}</time> through the end of this academic year. Times are local to the school.</p>
      {schedule.truncated && <p role="status">Showing the first 30 published exams for this class and subject. More were recorded in this date range.</p>}
      {schedule.exams.length ? <ul className="academic-list">{schedule.exams.map((exam) => <li key={exam.id}>
        <h3>{exam.title}</h3>
        <p>{exam.subjectLabel}</p>
        <p><time dateTime={exam.examOn}>{exam.examOn}</time>{' · '}
          <time dateTime={exam.startsAt}>{exam.startsAt}</time> to <time dateTime={exam.endsAt}>{exam.endsAt}</time></p>
      </li>)}</ul> : <p>No published exams are listed for this class and subject in this date range.</p>}
    </section> : <section className="panel" aria-labelledby="published-course-exam-unavailable">
      <h2 id="published-course-exam-unavailable">Published schedule unavailable</h2>
      <p role="status">The schedule could not be verified. No exams are shown.</p>
      <a className="button secondary" href={checkAgain}>Check this schedule again</a>
    </section>}
  </HomeworkFrame>;
}
