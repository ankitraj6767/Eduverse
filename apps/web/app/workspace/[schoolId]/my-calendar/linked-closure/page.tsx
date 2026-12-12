import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { key } from '../../../../../lib/auth';
import { linkedClosureQuery, linkedClosureUrl, openLinkedClosure, readExactLinkedClosure, readLinkedClosureChildren,
  stillPublishedLinkedClosure } from '../../../../../lib/linked-school-closure';
import { personalCalendarUrl } from '../../../../../lib/my-calendar-contracts';
import { HomeworkFrame } from '../../homework/frame';
import { RetainedClosureGuard } from './retained-closure-guard';

export const metadata: Metadata = {
  title: 'Linked child closure check', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

function readProof<T>(read: Promise<T>) {
  return academicView(read.catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 401) throw error;
    // No request details, closure state, or child label are disclosed on an inconclusive read.
    return null;
  }));
}

export default async function LinkedClosurePage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = linkedClosureQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const selected = await openLinkedClosure(key(), token, school.id, query.data.selection);
  if (!selected) notFound();

  const back = personalCalendarUrl(school.id, selected.origin.range);
  const valid = await readProof(stillPublishedLinkedClosure(token, school.id, selected.origin));
  const children = valid ? await readProof(readLinkedClosureChildren(token, school.id, selected.after)) : null;
  const childEligible = selected.kind === 'child' && children?.rows.some((child) => child.studentId === selected.child);
  const record = selected.kind === 'child' && childEligible
    ? await readProof(readExactLinkedClosure(token, school.id, selected.child, selected.origin)) : null;
  const finalChild = selected.kind === 'child' && record
    ? (await readProof(readLinkedClosureChildren(token, school.id, selected.after)))?.rows
      .some((child) => child.studentId === selected.child) : false;
  const verified = record && finalChild ? record : null;
  const picker = selected.kind === 'children' && children?.rows.length ? children : null;
  const links = picker ? await Promise.all(picker.rows.map(async (row, index) => ({
    name: row.displayName, index,
    href: await linkedClosureUrl(key(), token, school.id, {
      kind: 'child', origin: selected.origin, child: row.studentId, after: selected.after,
    }),
  }))) : [];
  const next = picker?.next ? await linkedClosureUrl(key(), token, school.id, {
    kind: 'children', origin: selected.origin, after: picker.next,
  }) : null;
  const chooseAgain = selected.kind === 'child' && valid ? await linkedClosureUrl(key(), token, school.id, {
    kind: 'children', origin: selected.origin, after: selected.after,
  }) : null;

  return <><RetainedClosureGuard /><HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school portal" title="Linked child closure check">
    <section className="panel" aria-labelledby="linked-closure-result">
      {picker ? <>
        <h2 id="linked-closure-result">Choose a linked child</h2>
        <p>This is a read-only check of the published closure you selected.</p>
        <ul>{links.map(({ href, name, index }) => <li key={href}>
          <a href={href} aria-label={'Check selected closure for ' + name + ', option ' + (index + 1)}>{name}</a>
        </li>)}</ul>
        {next && <p><a href={next}>Next linked children</a></p>}
      </> : verified ? <>
        <h2 id="linked-closure-result">Closure recorded for the selected child</h2>
        <p><time dateTime={verified.startsOn}>{verified.startsOn}</time>{verified.startsOn !== verified.endsOn &&
          <> through <time dateTime={verified.endsOn}>{verified.endsOn}</time></>}</p>
        <p className="hint">These are the published dates. This check does not verify campus opening or anyone’s attendance.</p>
      </> : <>
        <h2 id="linked-closure-result">Closure could not be verified for a linked child</h2>
        <p role="status">This does not tell you whether the school is open.</p>
        <p><a href={'?'+new URLSearchParams({ selection: query.data.selection })}>Retry this closure check</a></p>
      </>}
      {chooseAgain && <p><a href={chooseAgain}>Choose a linked child again</a></p>}
      <p><a href={back}>Back to this calendar page</a></p>
    </section>
  </HomeworkFrame></>;
}
