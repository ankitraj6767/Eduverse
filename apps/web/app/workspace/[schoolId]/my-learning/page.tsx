import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { linkedChildren } from '../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import {
  IncompleteMemberCourseListRead, IncompleteMemberCourseRead, memberLearningEnabled, optionalLearningRelation, readMemberLearningCourse, readMemberLearningCourses,
} from '../../../../lib/member-learning-api';
import { MEMBER_LEARNING_PAGE, memberLearningQuery, memberLearningUrl, type MemberLearningQuery } from '../../../../lib/member-learning-contracts';
import { ownStudent } from '../../../../lib/student-homework-api';
import { ownPublishedLessonAnchor, ownPublishedLessonUrl } from '../../../../lib/own-published-lesson';
import { canCheckOwnCourseExams, ownCoursePublishedExamsUrl } from '../../../../lib/own-course-published-exams';
import { ownCourseContinuationUrl } from '../../../../lib/own-course-continuation';
import { readLearningProgress } from '../../../../lib/member-learning-progress-api';
import { matchesLearningProgress } from '../../../../lib/member-learning-progress-contracts';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { CourseCompletion, LessonCompletion } from './completion-view';
import { MemberQuizEntry } from './quizzes/entry';
import styles from './learning.module.css';

export const metadata: Metadata = { title: 'School learning', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

function Pages({ first, next, label }: { first?: string; next?: string; label: string }) {
  return first || next ? <nav className="pagination" aria-label={label}>
    {first && <a className="button secondary" href={first}>First page</a>}
    {next && <a className="button secondary" href={next}>Next page</a>}
  </nav> : null;
}

export default async function MemberLearning({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const input = memberLearningQuery.safeParse(await searchParams);
  if (!input.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberLearningEnabled(token, school.id))) notFound();
  const { view, child, childAfter, after, course } = input.data;
  const [own, links] = await academicView(Promise.all([
    view !== 'children' ? optionalLearningRelation(ownStudent(token, school.id)) : null,
    view !== 'self' ? optionalLearningRelation(linkedChildren(token, school.id, childAfter,
      view === 'children' ? CHILD_PAGE_SIZE + 1 : 1,
      child && course ? { requireCompleteResponse: true } : undefined)) : null,
  ]));
  if ((!view && !own && !links?.length) || (view === 'self' && !own) || (view === 'children' && links === null)) notFound();
  const children = links?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const lastChild = children.at(-1);
  const selected = child ? children.find((row) => row.studentId === child) : undefined;
  if (child && !selected) notFound();
  const canRead = view === 'self' || Boolean(selected);
  const rows = canRead && !course ? await academicView(readMemberLearningCourses(token, school.id, { child, after }).catch((cause: unknown) => {
    if (cause instanceof IncompleteMemberCourseListRead) return null;
    throw cause;
  })) : [];
  const detail = canRead && course ? await academicView(readMemberLearningCourse(token, school.id, course, child).catch((cause: unknown) => {
    if (cause instanceof IncompleteMemberCourseRead) return null;
    if (selected && ((cause instanceof ApiError && [429, 502, 503, 504].includes(cause.status)) ||
        (cause instanceof DOMException && ['TimeoutError', 'AbortError'].includes(cause.name)) ||
        (cause instanceof TypeError && cause.message === 'fetch failed' && cause.cause instanceof Error))) return null;
    throw cause;
  })) : null;
  const progress = detail ? await academicView(readLearningProgress(token, school.id, detail.course.id, child).catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  })) : null;
  const verifiedProgress = detail && progress && matchesLearningProgress(progress, detail.lessons) ? progress : null;
  const lessons = detail?.lessons.map((item) => ({ ...item, anchor: ownPublishedLessonAnchor(item.position) })) ?? [];
  const visible = rows?.slice(0, MEMBER_LEARNING_PAGE) ?? [];
  const last = visible.at(-1);
  const route = (choice: MemberLearningQuery = {}) => memberLearningUrl(school.id, choice);
  // Guardian courses are listed after an exclusive ID cursor. An equal or
  // later cursor cannot be the origin page of this verified exact course.
  const courseReturnAfter = selected && course && after && after >= course ? undefined : after;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="School learning">
    <RevalidatePrivatePage />
    <p className="lead">Read published course materials for the learner’s current class. Students can mark their own lessons complete. Linked guardians can view completion but cannot change it.</p>
    {!view && <section className="panel" aria-labelledby="learning-owner">
      <h2 id="learning-owner">Choose whose courses to view</h2>
      <p className={styles.actions}>
        {own && <a className="button" href={route({ view: 'self' })}>View my courses</a>}
        {!!links?.length && <a className="button secondary" href={route({ view: 'children' })}>Choose a linked child</a>}
      </p>
    </section>}
    {view === 'children' && !selected && <section className="panel" aria-labelledby="learning-picker">
      <h2 id="learning-picker">Choose a linked child</h2>
      <p><a href={route()}>Back to learning choices</a></p>
      {children.length ? <ul className="academic-list">{children.map((row) => <li key={row.studentId}>
        <strong>{row.displayName}</strong>
        <a className="button secondary" href={route({ view, child: row.studentId, childAfter })}
          aria-label={'View courses for ' + row.displayName}>View courses</a>
      </li>)}</ul> : <p>No linked children are available on this page.</p>}
      <Pages label="Linked child pages" first={childAfter && route({ view })}
        next={links && links.length > CHILD_PAGE_SIZE && lastChild ? route({ view, childAfter: lastChild.studentId }) : undefined} />
    </section>}
    {canRead && !course && <section className="panel" aria-labelledby="learning-courses">
      <h2 id="learning-courses">{selected ? 'Courses for ' + selected.displayName : 'My courses'}</h2>
      <p><a href={view === 'children' ? route({ view, childAfter }) : route()}>
        {view === 'children' ? 'Choose another linked child' : 'Back to learning choices'}
      </a></p>
      {rows === null ? <>
        <h3>Published courses unavailable</h3>
        <p role="status">We couldn’t check this course list. No course availability is shown.</p>
        <p><a className="button secondary" href={route({ view, child, childAfter, after })}>Retry this course list</a></p>
      </> : <>
        {visible.length ? <ul className={styles.courses} role="list">{visible.map((row) => <li className={styles.course} key={row.id}>
          <p className="eyebrow">{row.subjectLabel}</p><h3>{row.title}</h3><p className={styles.plain}>{row.summary}</p>
          <a className="button secondary" href={route({ view, child, childAfter, after, course: row.id })}
            aria-label={'Read course ' + row.title}>Read course</a>
        </li>)}</ul> : <p>{after ? 'No more courses are available on this page.' : 'No published courses are available for the current class placement.'}</p>}
        <Pages label="Course pages" first={after && route({ view, child, childAfter })}
          next={rows.length > MEMBER_LEARNING_PAGE && last ? route({ view, child, childAfter, after: last.id }) : undefined} />
      </>}
    </section>}
    {canRead && course && !detail && <section className="panel" aria-labelledby="linked-course-unavailable">
      <h2 id="linked-course-unavailable">Published course unavailable</h2>
      <p role="status">We couldn’t check this course. No course material or completion is shown.</p>
      <p><a className="button secondary" href={route(input.data)}>Retry this course</a></p>
      <p><a href={route({ view, child, childAfter, after: courseReturnAfter })}>Back to courses</a></p>
    </section>}
    {detail && <section className="panel" aria-labelledby="learning-detail">
      <p><a href={route({ view, child, childAfter, after: courseReturnAfter })}>Back to courses</a></p>
      <p className="eyebrow">{detail.course.subjectLabel}</p>
      <h2 id="learning-detail">{detail.course.title}</h2>
      <p className={styles.plain}>{detail.course.summary}</p>
      {canCheckOwnCourseExams(view, Boolean(own), course, detail.course.id) && <p>
        <a className="button secondary" href={ownCoursePublishedExamsUrl(school.id, detail.course.id, after)}>
          Check published exams for this class and subject
        </a>
      </p>}
      <MemberQuizEntry school={school.id} token={token} course={detail.course.id} child={selected?.studentId} childAfter={childAfter} />
      <h3>Lessons</h3>
      {lessons.length ? <CourseCompletion key={school.id + ':' + detail.course.id + ':' + (child ?? 'self')}
        initial={verifiedProgress} editable={view === 'self'} schoolId={school.id} courseId={detail.course.id}
        lessonTargets={view === 'self' ? lessons.map(({ id }) => id) : []}
        continuationHref={view === 'self' && own && course === detail.course.id
          ? ownCourseContinuationUrl(school.id, detail.course.id, after) : undefined}>
        <ol className={styles.lessons} aria-label="Ordered lessons">
          {lessons.map((item) => <li value={item.position} key={item.id}>
            <h4 id={view === 'self' ? item.anchor : undefined} tabIndex={view === 'self' ? -1 : undefined}>{item.title}</h4>
            {view === 'self' && <p><a className="text-link" href={ownPublishedLessonUrl(school.id, detail.course.id, item.id, after)}
              aria-label={'Open focused lesson ' + item.position + ': ' + item.title}>Open focused lesson</a></p>}
            <p className={styles.plain}>{item.body}</p><LessonCompletion id={item.id} title={item.title} />
          </li>)}
        </ol>
      </CourseCompletion> : <p>No lessons are available for this course.</p>}
    </section>}
  </HomeworkFrame>;
}
