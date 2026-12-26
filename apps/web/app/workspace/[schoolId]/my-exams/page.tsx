import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { linkedChildren } from '../../../../lib/guardian-api';
import { personalExams } from '../../../../lib/personal-exam-api';
import { PERSONAL_EXAM_PAGE, groupExamsOnPage, personalExamCalendarHeadingId, personalExamQuery } from '../../../../lib/personal-exam-contracts';
import { personalExamResultUrl } from '../../../../lib/personal-exam-result-contracts';
import { ownStudent } from '../../../../lib/student-homework-api';
import { HomeworkFrame } from '../homework/frame';
import styles from '../homework/homework.module.css';

export const metadata: Metadata = { title: 'Exam calendar', robots: { index: false, follow: false } };

type ExamRoleProof = 'verified' | 'absent' | 'unavailable' | 'unverified';

async function examRoleProof(read: Promise<boolean>): Promise<ExamRoleProof> {
  try { return await read ? 'verified' : 'absent'; }
  catch (cause) {
    if (cause instanceof ApiError && [403, 404].includes(cause.status)) return 'absent';
    if ((cause instanceof ApiError && [502, 503, 504].includes(cause.status)) ||
      (cause instanceof DOMException && cause.name === 'TimeoutError')) return 'unavailable';
    return 'unverified';
  }
}

export default async function ExamCalendar({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string | string[] }>;
}) {
  const query = personalExamQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { after } = query.data;
  const { school, token } = await signedSchool((await params).schoolId);
  const base = '/workspace/' + school.id + '/my-exams';
  const [own, linked] = await Promise.all([
    examRoleProof(ownStudent(token, school.id).then(() => true)),
    examRoleProof(linkedChildren(token, school.id, undefined, 1).then((rows) => rows.length > 0)),
  ]);
  const isStudent = own === 'verified', hasChildren = linked === 'verified';
  if (!isStudent && !hasChildren) {
    // A temporary role check does not establish visibility for any session.
    if (![own, linked].includes('unavailable') || [own, linked].includes('unverified')) notFound();
    const retry = base + (after ? '?' + new URLSearchParams({ after }) : '');
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Published schedule" title="Exam calendar">
      <section className={'panel ' + styles.panel} aria-labelledby="exam-calendar-unavailable">
        <h2 id="exam-calendar-unavailable">Exam calendar temporarily unavailable</h2>
        <p role="status">We couldn’t check who can view this calendar right now. No sessions were shown.</p>
        <a className="button secondary" href={retry}>Check this exam calendar again</a>
      </section>
    </HomeworkFrame>;
  }
  const records = await academicView(personalExams(token, school.id, after));
  const visible = records.slice(0, PERSONAL_EXAM_PAGE);
  const groups = groupExamsOnPage(visible);
  // Build action names from the rendered page only. Keep a unique title's
  // existing name; repeated titles need visible schedule context, and only
  // identical visible context needs an ordinal to distinguish the actions.
  const spoken = (value: string) => value.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase();
  const ordered = groups.flatMap(([, sessions]) => sessions);
  const titleCounts = new Map<string, number>();
  const contextCounts = new Map<string, number>();
  const context = (item: typeof visible[number]) =>
    `${item.title}, ${item.subjectLabel}, ${item.classLabel}, Section ${item.section}, ${item.examOn}, ${item.startsAt} to ${item.endsAt}`;
  for (const item of ordered) {
    const titleKey = spoken(item.title);
    const contextKey = spoken(context(item));
    titleCounts.set(titleKey, (titleCounts.get(titleKey) ?? 0) + 1);
    contextCounts.set(contextKey, (contextCounts.get(contextKey) ?? 0) + 1);
  }
  const repeatedDescription = (item: typeof visible[number]) =>
    (titleCounts.get(spoken(item.title)) ?? 0) > 1 ? context(item) : item.title;
  let actionNames = new Map(ordered.map((item, index) => {
    const description = repeatedDescription(item);
    const repeated = (titleCounts.get(spoken(item.title)) ?? 0) > 1;
    const ordinal = repeated && (contextCounts.get(spoken(description)) ?? 0) > 1
      ? `, exam ${index + 1} on this page` : '';
    return [item.id, description + ordinal] as const;
  }));
  // Titles are school-authored text and may themselves equal a generated
  // context or ordinal suffix. Check all final names after normalization.
  // If any collide, give every visible entry a unique ordinal prefix.
  if (new Set([...actionNames.values()].map(spoken)).size !== ordered.length) {
    actionNames = new Map(ordered.map((item, index) =>
      [item.id, `Exam ${index + 1} on this page: ${repeatedDescription(item)}`] as const));
  }
  const last = visible.at(-1);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Published schedule" title="Exam calendar">
    <p className="lead">Only published exams for classes linked to this account are shown. All times are in the school’s local time.</p>
    <section className={'panel ' + styles.panel} aria-labelledby="published-exams-label">
      <h2 id="published-exams-label">Published exam sessions</h2>
      {groups.length ? groups.map(([date, sessions]) => <section key={date} aria-label={'Exams on ' + date}>
        <h3><time dateTime={date}>{date}</time></h3>
        <ul className={styles.items}>{sessions.map((item) => <li key={item.id} className={styles.item}>
          <h4 id={personalExamCalendarHeadingId(item.id)} tabIndex={-1}>{item.title}</h4>
          <p>{item.subjectLabel} · {item.classLabel} · Section {item.section}</p>
          <p><time dateTime={item.startsAt}>{item.startsAt}</time> to <time dateTime={item.endsAt}>{item.endsAt}</time></p>
          {item.room && <p>Room: {item.room}</p>}
          {/* Native navigation avoids speculative Next.js fetches and stale client-router results. */}
          <div className={styles.inlineActions}>
            {isStudent && <a className="button secondary"
              aria-label={'View my result for ' + actionNames.get(item.id)}
              href={personalExamResultUrl(school.id, item.id, { view: 'self', after })}>View my result</a>}
            {hasChildren && <a className="button secondary"
              aria-label={'Choose a child’s result for ' + actionNames.get(item.id)}
              href={personalExamResultUrl(school.id, item.id, { view: 'family', after })}>Choose a child’s result</a>}
          </div>
        </li>)}</ul>
      </section>) : <p className="hint">No published exam sessions are available for your linked classes on this page.</p>}
      {(after || (last && records.length > PERSONAL_EXAM_PAGE)) && <nav className="pagination" aria-label="Exam calendar pages">
        {after && <Link className="button secondary" href={base} prefetch={false}>First page</Link>}
        {last && records.length > PERSONAL_EXAM_PAGE && <Link className="button secondary"
          href={base + '?' + new URLSearchParams({ after: last.id })} prefetch={false}>Next page</Link>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
