import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { signedSchool } from '../../../../../lib/academic-view';
import { key } from '../../../../../lib/auth';
import {
  canCheckOwnSchoolClosure, openOwnSchoolClosure, ownSchoolClosureQuery,
  readVerifiedOwnSchoolClosure, schoolClosureUrl,
} from '../../../../../lib/member-school-closure';
import { personalCalendarUrl } from '../../../../../lib/my-calendar-contracts';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';

export const metadata: Metadata = {
  title: 'Published closure check', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function OwnSchoolClosurePage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = ownSchoolClosureQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const selected = await openOwnSchoolClosure(key(), token, school.id, query.data.selection);
  if (!selected || !await canCheckOwnSchoolClosure(token, school.id)) notFound();
  const record = await readVerifiedOwnSchoolClosure(token, school.id, selected);
  if (record && !await canCheckOwnSchoolClosure(token, school.id)) notFound();

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school portal" title="Published closure check">
    <RevalidatePrivatePage />
    <section className="panel" aria-labelledby="closure-result">
      <h2 id="closure-result">{record ? 'School-wide closure verified' : 'Closure record could not be verified'}</h2>
      {record ? <>
        <p><time dateTime={record.startsOn}>{record.startsOn}</time>{record.startsOn !== record.endsOn && <>
          {' through '}<time dateTime={record.endsOn}>{record.endsOn}</time></>}</p>
        <p className="hint">These are the school’s published dates. This check does not verify campus opening or anyone’s attendance.</p>
      </> : <>
        <p role="status">An unavailable record does not tell you whether the school is open.</p>
        <p><a className="button secondary" href={schoolClosureUrl(school.id, query.data.selection)}>Retry this closure</a></p>
      </>}
      <p><a href={personalCalendarUrl(school.id, selected.range)}>Back to school calendar</a></p>
    </section>
  </HomeworkFrame>;
}
