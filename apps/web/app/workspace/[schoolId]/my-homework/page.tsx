import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ZodError } from 'zod';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { schoolIdSchema } from '../../../../lib/contracts';
import { linkedChildren } from '../../../../lib/guardian-api';
import { familyHomework, InvalidFamilyHomeworkPage } from '../../../../lib/homework-api';
import { HOMEWORK_PAGE } from '../../../../lib/homework-contracts';
import { HomeworkFrame, HomeworkPager } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import styles from '../homework/homework.module.css';

export const metadata: Metadata = { title: 'My homework', robots: { index: false, follow: false } };

export default async function FamilyHomeworkPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string | string[] }>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const cursor = schoolIdSchema.optional().safeParse((await searchParams).after);
  if (!cursor.success) notFound();
  const after = cursor.data;
  let records = await academicView(familyHomework(token, school.id, after)).catch((error: unknown) => {
    if (error instanceof InvalidFamilyHomeworkPage ||
        (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  });
  // An empty response may also mean the last guardian link was revoked before this read.
  // Confirm the current link only for an otherwise valid empty page; never expose the proof row.
  if (records?.length === 0) {
    const linked = await academicView(linkedChildren(token, school.id, undefined, 1,
      { requireCompleteResponse: true })).catch((error: unknown) => {
      if (error instanceof ZodError || error instanceof SyntaxError ||
          (error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    });
    if (linked === null) records = null;
    else if (linked.length === 0) notFound();
  }
  const visible = records?.slice(0, HOMEWORK_PAGE) ?? [];
  const last = visible.at(-1);
  const indexed = visible.length > 1;
  const base = '/workspace/' + school.id + '/my-homework';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Family portal" title="My homework">
    <RevalidatePrivatePage />
    <p className="lead">Published homework for linked classes. Work cannot be submitted here.</p>
    <section className={'panel ' + styles.panel} aria-labelledby="linked-homework">
      <h2 id="linked-homework">Published assignments</h2>
      {records === null ? <>
        <p role="alert">Could not verify this page of published assignments. No assignments were shown.</p>
        <p><a className="button secondary" href={after ? base + '?' + new URLSearchParams({ after }) : base}>Reload this homework page</a></p>
      </> : visible.length ? <>
        {indexed && <nav aria-label="Assignments on this page">
          <details>
            <summary>Find an assignment on this page</summary>
            <ol>{visible.map((row, index) => <li key={row.id}>
              <a href={'#published-assignment-' + (index + 1)}>
                Assignment {index + 1}: {row.title} · {row.classLabel} · Section {row.section} · {row.subjectLabel} · Due {row.dueOn}
              </a>
            </li>)}</ol>
          </details>
        </nav>}
        <ul className={styles.items}>{visible.map((row, index) => <li key={row.id} className={styles.item}>
          <h3 id={indexed ? 'published-assignment-' + (index + 1) : undefined} tabIndex={indexed ? -1 : undefined}>{row.title}</h3>
          <p className="hint">{row.classLabel} · Section {row.section} · {row.subjectLabel}</p>
          <p>Due <time dateTime={row.dueOn}>{row.dueOn}</time></p>
          <p className={styles.instructions}>{row.instructions}</p>
        </li>)}</ul>
      </> : <p className="hint">No published homework is available for your linked classes on this page.</p>}
      {records && <HomeworkPager first={after && base} next={records.length > HOMEWORK_PAGE && last ?
        base + '?' + new URLSearchParams({ after: last.id }) : undefined} />}
    </section>
  </HomeworkFrame>;
}
