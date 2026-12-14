import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../lib/academic-view';
import { ApiError, response } from '../../../../../../../lib/api';
import { memberLearningUrl } from '../../../../../../../lib/member-learning-contracts';
import { pointsText, releasedExamResultSchema } from '../../../../../../../lib/personal-exam-result-contracts';
import {
  ownCourseExamPageInput, ownCourseExamPrivateJson, ownCoursePublishedExamsApiPath, ownCoursePublishedExamsUrl,
  parseOwnCoursePublishedExams, samePublishedCourseExam, verifiedOwnCoursePublishedExams, type PublishedClassSubjectExam,
} from '../../../../../../../lib/own-course-published-exams';
import { HomeworkFrame } from '../../../../homework/frame';
import { RevalidatePrivatePage } from '../../../../my-report-cards/print-controls';

export const metadata: Metadata = {
  title: 'Published exams for this class and subject', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

function PublishedExamTime({ exam }: { exam: PublishedClassSubjectExam }) {
  return <p><time dateTime={exam.examOn}>{exam.examOn}</time>{' · '}
    <time dateTime={exam.startsAt}>{exam.startsAt}</time> to <time dateTime={exam.endsAt}>{exam.endsAt}</time></p>;
}

export default async function OwnCoursePublishedExamsPage({ params, searchParams }: {
  params: Promise<{ schoolId: string; courseId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, courseId } = await params;
  const query = ownCourseExamPageInput(courseId, await searchParams);
  if (!query) notFound();
  const { school, token } = await signedSchool(schoolId);
  if (query.checkResult && query.exam) return ownScheduledExamResult(school, token, query.courseId, query.exam, query.after);
  const read = async () => verifiedOwnCoursePublishedExams(
    await response(ownCoursePublishedExamsApiPath(school.id, query.courseId), token), query.courseId);
  const schedule = await academicView(read().catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }));
  const back = memberLearningUrl(school.id, { view: 'self', course: query.courseId, after: query.after });
  const listUrl = ownCoursePublishedExamsUrl(school.id, query.courseId, query.after);
  const checkAgain = ownCoursePublishedExamsUrl(school.id, query.courseId, query.after, query.exam);
  const selected = query.exam ? schedule?.exams.find((exam) => exam.id === query.exam) : undefined;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school portal" title="Published exams for this class and subject">
    <RevalidatePrivatePage />
    <p><a href={back}>Back to my course</a></p>
    {query.exam ? <section className="panel" aria-labelledby="selected-published-exam">
      <h2 id="selected-published-exam">Selected exam schedule check</h2>
      <p><a href={listUrl}>Back to this course’s published exams</a></p>
      {!schedule ? <p role="status">The selected exam could not be verified. No exam details are shown.</p>
        : selected ? <>
          <h3>{selected.title}</h3>
          <p>{selected.subjectLabel}</p>
          <PublishedExamTime exam={selected} />
          <p>This exam is shown in the current published schedule. Times are local to the school.</p>
          <p><a className="button secondary"
            href={ownCoursePublishedExamsUrl(school.id, query.courseId, query.after, selected.id, true)}>
            Check my released result for this exam
          </a></p>
        </> : <>
          <p role="status">{schedule.truncated
            ? 'This exact exam is not shown among the first 30 published exams returned for this course.'
            : 'This exact exam is not shown in the current published schedule for this course.'}</p>
          <p>Not finding this exam does not confirm cancellation.</p>
        </>}
      <a className="button secondary" href={checkAgain}>Check this exact exam again</a>
    </section> : schedule ? <section className="panel" aria-labelledby="published-course-exam-heading">
      <h2 id="published-course-exam-heading">Published schedule</h2>
      <p>From <time dateTime={schedule.fromSchoolDay}>{schedule.fromSchoolDay}</time> through the end of this academic year. Times are local to the school.</p>
      {schedule.truncated && <p role="status">Showing the first 30 published exams for this class and subject. More were recorded in this date range.</p>}
      {schedule.exams.length ? <ul className="academic-list">{schedule.exams.map((exam) => <li key={exam.id}>
        <h3>{exam.title}</h3>
        <p>{exam.subjectLabel}</p>
        <PublishedExamTime exam={exam} />
        <p><a className="text-link" referrerPolicy="no-referrer"
          href={ownCoursePublishedExamsUrl(school.id, query.courseId, query.after, exam.id)}
          aria-label={'Check this published exam: ' + exam.title}>Check this published exam</a></p>
      </li>)}</ul> : <p>No published exams are listed for this class and subject in this date range.</p>}
    </section> : <section className="panel" aria-labelledby="published-course-exam-unavailable">
      <h2 id="published-course-exam-unavailable">Published schedule unavailable</h2>
      <p role="status">The schedule could not be verified. No exams are shown.</p>
      <a className="button secondary" href={checkAgain}>Check this schedule again</a>
    </section>}
  </HomeworkFrame>;
}

type Released = ReturnType<typeof releasedExamResultSchema.parse>;
type CourseResult = { kind: 'released'; exam: PublishedClassSubjectExam; result: Released } |
  { kind: 'not-available' } | { kind: 'outside' };

async function ownScheduledExamResult(school: { id: string; displayName: string }, token: string,
    course: string, exam: string, after?: string) {
  const schedulePath = ownCoursePublishedExamsApiPath(school.id, course);
  const readSchedule = async () => parseOwnCoursePublishedExams(
    await ownCourseExamPrivateJson(await response(schedulePath, token), 64 * 1024), course);
  const observation = await academicView((async (): Promise<CourseResult | null> => {
    const first = await readSchedule();
    if (!first) return null;
    const selected = first.exams.find(({ id }) => id === exam);
    if (!selected) return { kind: 'outside' };
    const resultPath = '/api/v1/schools/' + school.id + '/my-exams/' + selected.id + '/result';
    const result = await (async () => {
      try {
        const raw = await ownCourseExamPrivateJson(await response(resultPath, token), 8 * 1024);
        if (!raw || typeof raw !== 'object' || Object.keys(raw).length !== 5 ||
            !['version', 'status', 'points', 'maximumPoints', 'gradeLabel'].every((key) => Object.hasOwn(raw, key)))
          throw Error('Incomplete released exam result');
        const evidence = releasedExamResultSchema.parse(raw);
        if ((evidence.status !== 'SCORED' && evidence.gradeLabel != null) ||
            (evidence.gradeLabel && /\p{Cc}/u.test(evidence.gradeLabel))) throw Error('Invalid released exam result');
        return evidence;
      } catch (cause) {
        if (cause instanceof ApiError && cause.status === 404) return null;
        throw cause;
      }
    })();
    // Both reads use the same signed actor. The native self account is permanently
    // single-student for that school/subject; no profile label substitutes for it.
    const fresh = await readSchedule();
    const same = fresh?.exams.find(({ id }) => id === exam);
    if (!fresh || fresh.fromSchoolDay !== first.fromSchoolDay || !same || !samePublishedCourseExam(selected, same)) return null;
    return result ? { kind: 'released', exam: same, result } : { kind: 'not-available' };
  })().catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }));
  const back = ownCoursePublishedExamsUrl(school.id, course, after, exam);
  const retry = ownCoursePublishedExamsUrl(school.id, course, after, exam, true);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Check my released exam result">
    <RevalidatePrivatePage />
    <p><a href={back}>Back to the selected exam schedule</a></p>
    <section className="panel" aria-labelledby="course-exam-result">
      <h2 id="course-exam-result">Released result for this course exam</h2>
      {observation?.kind === 'released' ? <>
        <p>{observation.exam.title} · {observation.exam.subjectLabel}</p>
        <PublishedExamTime exam={observation.exam} />
        <dl>
          <dt>Released version</dt><dd>{observation.result.version}</dd>
          <dt>Status</dt><dd>{observation.result.status === 'SCORED' ? 'Scored' :
            observation.result.status === 'ABSENT' ? 'Absent' : 'Exempt'}</dd>
          {observation.result.points !== null && <><dt>Points</dt>
            <dd>{pointsText(observation.result.points)} out of {pointsText(observation.result.maximumPoints)}</dd></>}
          {observation.result.gradeLabel && <><dt>Grade</dt><dd>{observation.result.gradeLabel}</dd></>}
        </dl>
      </> : observation?.kind === 'not-available' ? <p role="status">No released result was available when checked.</p>
        : observation?.kind === 'outside' ? <p role="status">This exam was not verified in the current course schedule. No result was read.</p>
        : <p role="status">The released result could not be verified. No result is shown.</p>}
      <p>This check is limited to exams shown in this course’s current schedule. Use the Exam calendar for older releases.</p>
      <p><a href={retry}>Check this exact result again</a></p>
    </section>
  </HomeworkFrame>;
}
