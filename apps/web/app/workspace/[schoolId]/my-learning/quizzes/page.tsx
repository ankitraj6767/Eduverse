import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { key } from '../../../../../lib/auth';
import { linkedChildren } from '../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../lib/guardian-contracts';
import { memberLearningEnabled } from '../../../../../lib/member-learning-api';
import { memberLearningUrl } from '../../../../../lib/member-learning-contracts';
import { readMemberQuizList, readMemberQuizPaper, readMemberQuizScore } from '../../../../../lib/member-quiz-api';
import { MEMBER_QUIZ_PAGE, exactQuizAnswers, memberQuizQuery, memberQuizUrl, type MemberQuizSelection } from '../../../../../lib/member-quiz-contracts';
import { openMemberQuiz, quizFingerprint, sealMemberQuiz } from '../../../../../lib/member-quiz-ticket';
import { ownStudent } from '../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import { ConfirmQuiz, QuizAnswers } from './answer-form';
import styles from './quizzes.module.css';

export const metadata: Metadata = {
  title: 'Course quizzes', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';

export default async function MemberQuizzes({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = memberQuizQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberLearningEnabled(token, school.id))) notFound();
  const { selection, edit } = query.data;
  const scope = await openMemberQuiz(key(), selection, token, school.id);
  if (!scope || (edit && scope.kind !== 'student-review')) notFound();
  const guardian = scope.kind === 'guardian-list' || scope.kind === 'guardian-score';
  const selected = guardian ? (await academicView(linkedChildren(token, school.id, scope.childAfter, CHILD_PAGE_SIZE + 1)))
    .slice(0, CHILD_PAGE_SIZE).find((row) => row.studentId === scope.child) : undefined;
  if (guardian && !selected) notFound();
  if (!guardian) await academicView(ownStudent(token, school.id));

  const seal = async (input: MemberQuizSelection) => memberQuizUrl(school.id, await sealMemberQuiz(key(), token, school.id, input));
  const base = guardian ? { kind: 'guardian-list' as const, course: scope.course, child: scope.child, childAfter: scope.childAfter }
    : { kind: 'student-list' as const, course: scope.course };
  // A guardian score opened from a later page can return to that list. It does
  // not use the list cursor to select a learner or read the exact score.
  const listHref = await seal(scope.kind === 'guardian-score' && scope.after && scope.after < scope.quiz
    ? { kind: 'guardian-list', course: scope.course, child: scope.child, childAfter: scope.childAfter, after: scope.after }
    : base);
  const listing = scope.kind === 'guardian-list' || scope.kind === 'student-list';
  const rows = listing ? await academicView(readMemberQuizList(token, school.id, scope.course, scope.after, selected?.studentId)) : [];
  const visible = rows.slice(0, MEMBER_QUIZ_PAGE);
  const last = visible.at(-1);
  const next = listing && last && rows.length > visible.length ? await seal({ ...base, after: last.id }) : undefined;
  const links = listing ? await Promise.all(visible.map(async (item) => ({
    title: item.title, href: scope.kind === 'guardian-list'
      ? await seal({ ...scope, kind: 'guardian-score', quiz: item.id, title: item.title })
      : await seal({ kind: 'student-paper', course: scope.course, quiz: item.id }),
  }))) : [];
  const prior = !listing ? await academicView(readMemberQuizScore(token, school.id, scope.course, scope.quiz, selected?.studentId)) : null;
  if (guardian && prior?.kind === 'missing') notFound();
  const paper = !guardian && !listing && prior?.kind === 'missing'
    ? await academicView(readMemberQuizPaper(token, school.id, scope.course, scope.quiz)) : null;
  if (scope.kind === 'student-review' && paper &&
      (!exactQuizAnswers(paper, scope.picks) || quizFingerprint(paper) !== scope.fingerprint)) notFound();
  // Editing starts from the same exact review and its freshly checked paper, but the resulting form
  // can only prepare another explicit review. It cannot submit the old attempt operation.
  const editReview = scope.kind === 'student-review' && edit === '1' ? scope : null;
  const paperHref = scope.kind === 'student-review' && !editReview ? memberQuizUrl(school.id, selection, true) : null;
  const initialPicks = editReview?.picks;
  const paperSelection = paper && editReview
    ? await sealMemberQuiz(key(), token, school.id, { kind: 'student-paper', course: editReview.course, quiz: editReview.quiz })
    : selection;

  // Only a successful course-scoped quiz read supplies the learner's return link.
  // The destination separately checks that this exact course is still available.
  const ownCourseVerified = !guardian && (listing || paper !== null || prior?.kind === 'saved');
  const courseBack = scope.kind === 'guardian-list' && selected
    ? memberLearningUrl(school.id, { view: 'children', child: selected.studentId, childAfter: scope.childAfter, course: scope.course })
    : ownCourseVerified ? memberLearningUrl(school.id, { view: 'self', course: scope.course }) : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal"
    title={guardian ? 'Course quiz scores' : 'Course quizzes'}>
    <RevalidatePrivatePage />
    <p><a href={courseBack ?? memberLearningUrl(school.id)}>{courseBack ? 'Back to this course' : 'Back to school learning'}</a></p>
    <p className="lead">{guardian ? 'View only published quiz scores for the selected linked child.' :
      'Choose one answer per question. Review all answers before one scored submission. There is no proctoring or external service.'}</p>
    {listing && <section className="panel" aria-labelledby="member-quiz-list">
      <h2 id="member-quiz-list">{selected ? 'Quiz scores for ' + selected.displayName : 'Published course quizzes'}</h2>
      {links.length ? <ul className="academic-list">{links.map(({ title, href }) => <li key={href}>
        <strong>{title}</strong><a className="button secondary" href={href} aria-label={(guardian ? 'View score for ' : 'Open quiz ') + title}>
          {guardian ? 'View score' : 'Open quiz'}</a>
      </li>)}</ul> : <p>{guardian ? 'No published quiz scores have been recorded on this page.' : 'No published quizzes are available on this page.'}</p>}
      {(scope.after || next) && <nav className="pagination" aria-label="Quiz pages">
        {scope.after && <a className="button secondary" href={listHref}>First page</a>}
        {next && <a className="button secondary" href={next}>Next page</a>}
      </nav>}
    </section>}
    {!listing && prior?.kind === 'saved' && <section className="panel" aria-labelledby="member-quiz-result">
      <h2 id="member-quiz-result">{scope.kind === 'guardian-score' ? scope.title : 'Saved quiz result'}</h2>
      <p>Score: {prior.score.score} out of {prior.score.total}.</p>
      <p><a href={listHref}>Back to quizzes</a></p>
    </section>}
    {prior?.kind === 'unavailable' && <section className="panel">
      <p role="status">The quiz result is unavailable right now. Reload to check before submitting anything.</p>
      <p><a href={listHref}>Back to quizzes</a></p>
    </section>}
    {paper && (scope.kind === 'student-paper' || editReview) && <section className="panel" aria-labelledby="member-quiz-paper">
      <h2 id="member-quiz-paper">{paper.quiz.title}</h2>
      <QuizAnswers key={selection} school={school.id} selection={paperSelection} initialPicks={initialPicks}
        items={paper.questions.map(({ position, prompt, choices }) => ({ position, prompt, choices }))} />
      <p><a href={listHref}>Back to quizzes</a></p>
    </section>}
    {paper && scope.kind === 'student-review' && paperHref && <section className="panel" aria-labelledby="member-quiz-review">
      <h2 id="member-quiz-review">Review exact answers</h2>
      <h3>{paper.quiz.title}</h3>
      <ol className={styles.review} aria-label="Reviewed quiz answers">
        {paper.questions.map(({ position, prompt, choices }, index) => <li key={position}>
          <h4 className={styles.plain}>{prompt}</h4><p className={styles.plain}>Selected: {choices[scope.picks[index]]}</p>
        </li>)}
      </ol>
      <ConfirmQuiz school={school.id} selection={selection} paperHref={paperHref} />
      <p><a href={listHref}>Back to quizzes</a></p>
    </section>}
  </HomeworkFrame>;
}
