import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { linkedChildren } from '../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import {
  IncompleteMemberCertificateDetail, IncompleteMemberCertificatePage, memberCertificateCapability, proveCertificateOwner, readMemberCertificate, readMemberCertificates,
} from '../../../../lib/member-certificate-api';
import { MEMBER_CERTIFICATE_PAGE, certificateQuery, memberCertificateUrl, type CertificateSelection } from '../../../../lib/member-certificate-contracts';
import { openCertificateSelection, sealCertificateSelection } from '../../../../lib/member-certificate-ticket';
import { ownStudent } from '../../../../lib/student-homework-api';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { CertificateDownload } from './download';
import styles from './certificates.module.css';

export const metadata: Metadata = {
  title: 'My certificates', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';

function optional<T>(request: Promise<T>) {
  return request.catch((cause: unknown) => {
    if (cause instanceof ApiError && [403, 404].includes(cause.status)) return null;
    throw cause;
  });
}
export default async function MyCertificates({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = certificateQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const capability = await academicView(memberCertificateCapability(token, school.id));
  if (!capability.enabled) notFound();
  const { selection } = query.data;
  const view = selection ? await openCertificateSelection(key(), selection, token, school.id) : null;
  if (selection && !view) notFound();
  const [own, relationships] = !view ? await academicView(Promise.all([
    optional(ownStudent(token, school.id)), optional(linkedChildren(token, school.id, undefined, 1)),
  ])) : [null, null];
  if (!view && !own && !relationships?.length) notFound();

  const link = async (selected: CertificateSelection) => memberCertificateUrl(school.id, 'page',
    await sealCertificateSelection(key(), token, school.id, selected));
  const root = memberCertificateUrl(school.id);
  const chooser = relationships?.length || view?.kind === 'choose-child' ||
    ((view?.kind === 'list' || view?.kind === 'detail') && view.owner.mode === 'child')
    ? await link({ kind: 'choose-child' }) : null;
  const mine = own ? await link({ kind: 'list', owner: { mode: 'self' } }) : null;
  const children = view?.kind === 'choose-child'
    ? await academicView(linkedChildren(token, school.id, view.after, CHILD_PAGE_SIZE + 1)) : [];
  const childRecords = children.slice(0, CHILD_PAGE_SIZE);
  const childOptions = view?.kind === 'choose-child' ? await Promise.all(childRecords.map(async ({ studentId, displayName }) => ({
    displayName, url: await link({ kind: 'list', owner: { mode: 'child', child: studentId, childAfter: view.after } }),
  }))) : [];
  const childLast = childRecords.at(-1);
  const nextChild = childLast && children.length > childRecords.length
    ? await link({ kind: 'choose-child', after: childLast.studentId }) : null;

  const loaded = view?.kind === 'list' ? await academicView((async () => {
    await proveCertificateOwner(token, school.id, view.owner, true);
    const rows = await readMemberCertificates(token, school.id, view.owner, view.after);
    if (view.owner.mode === 'child') {
      // Reprove the same child link in the original chooser page before displaying the returned list.
      await proveCertificateOwner(token, school.id, view.owner, true);
    }
    return rows;
  })()).catch((cause: unknown) => {
    if (cause instanceof IncompleteMemberCertificatePage ||
        (cause instanceof ApiError && [429, 502, 503, 504].includes(cause.status)) ||
        (cause instanceof DOMException && cause.name === 'TimeoutError')) return null;
    throw cause;
  }) : [];
  const visible = loaded?.slice(0, MEMBER_CERTIFICATE_PAGE) ?? [];
  const last = visible.at(-1);
  const items = view?.kind === 'list' ? await Promise.all(visible.map(async ({ id, reference, issuedOn, academicYearLabel, classLabel, section }) => ({
    reference, issuedOn, academicYearLabel, classLabel, section,
    url: await link({ kind: 'detail', owner: view.owner, certificate: id,
      ...(view.after ? { returnAfter: view.after } : {}) }),
  }))) : [];
  const first = view?.kind === 'list' && loaded && view.after ? await link({ kind: 'list', owner: view.owner }) : null;
  const next = view?.kind === 'list' && loaded && last && loaded.length > visible.length ? await link({ ...view, after: last.id }) : null;
  // Exact detail uses its independent existing recovery, separate from the list.
  const detail = view?.kind === 'detail' ? await academicView((async () => {
    await proveCertificateOwner(token, school.id, view.owner, true);
    const record = await readMemberCertificate(token, school.id, view.owner, view.certificate);
    if (view.owner.mode === 'child') await proveCertificateOwner(token, school.id, view.owner, true);
    return record;
  })()).catch((cause: unknown) => {
    if (cause instanceof IncompleteMemberCertificateDetail ||
        (cause instanceof ApiError && [502, 503, 504].includes(cause.status)) ||
        (cause instanceof DOMException && cause.name === 'TimeoutError')) return null;
    throw cause;
  }) : null;
  // The same sealed detail selection carries this navigation hint only; exact reads and PDF still use owner + certificate.
  const list = view?.kind === 'detail' ? await link({ kind: 'list', owner: view.owner,
    ...(view.returnAfter ? { after: view.returnAfter } : {}) }) : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="My certificates">
    <RevalidatePrivatePage />
    <p className="lead">View certificates released by your school for you or an exactly linked child. There is no public lookup.</p>
    {!view && <section className="panel" aria-labelledby="certificate-owner">
      <h2 id="certificate-owner">Choose whose certificates to view</h2>
      <p className={styles.actions}>
        {mine && <a className="button" href={mine}>View my certificates</a>}
        {chooser && <a className="button secondary" href={chooser}>Choose a linked child</a>}
      </p>
    </section>}
    {view?.kind === 'choose-child' && <section className="panel" aria-labelledby="certificate-chooser">
      <h2 id="certificate-chooser">Choose a linked child</h2>
      <p><a href={root}>Back to certificate choices</a></p>
      {childOptions.length ? <ul className="academic-list">{childOptions.map(({ displayName, url }) =>
        <li key={url}><strong>{displayName}</strong><a className="button secondary" href={url}
          aria-label={'View certificates for ' + displayName}>View certificates</a></li>)}</ul>
        : <p>No linked children are available on this page.</p>}
      {(view.after || nextChild) && <nav className="pagination" aria-label="Linked child pages">
        {view.after && chooser && <a className="button secondary" href={chooser}>First page</a>}
        {nextChild && <a className="button secondary" href={nextChild}>Next page</a>}
      </nav>}
    </section>}
    {view?.kind === 'list' && <section className="panel" aria-labelledby="certificate-list">
      <h2 id="certificate-list">Released certificates</h2>
      <p><a href={view.owner.mode === 'child' && chooser ? chooser : root}>
        {view.owner.mode === 'child' ? 'Choose another linked child' : 'Back to certificate choices'}
      </a></p>
      {loaded === null && selection ? <>
        <p role="status">The released certificate list could not be verified. No certificate or download was opened.</p>
        <p><a href={memberCertificateUrl(school.id, 'page', selection)}>Retry this certificate page</a></p>
      </> : items.length ? <ul className="academic-list">{items.map(({ reference, issuedOn, academicYearLabel, classLabel, section, url }, index) =>
        <li key={url}><div><strong>Bonafide certificate</strong><p>Reference: {reference}</p>
          <p id={'certificate-snapshot-' + index}>Academic year: {academicYearLabel} · {classLabel} · Section {section}</p>
          <p>Issued <time dateTime={issuedOn}>{issuedOn}</time></p></div>
          <a className="button secondary" href={url} aria-label={'Open certificate ' + reference}
            aria-describedby={'certificate-snapshot-' + index}>Open certificate</a></li>)}</ul>
        : <p>No released certificates are available on this page.</p>}
      {(first || next) && <nav className="pagination" aria-label="Certificate pages">
        {first && <a className="button secondary" href={first}>First page</a>}
        {next && <a className="button secondary" href={next}>Next page</a>}
      </nav>}
    </section>}
    {view?.kind === 'detail' && !detail && list && selection && <section className="panel" aria-labelledby="certificate-unavailable">
      <h2 id="certificate-unavailable">Certificate details are temporarily unavailable</h2>
      <p role="status">The certificate could not be loaded. No certificate or download was opened.</p>
      <p className={styles.actions}>
        <a className="button secondary" href={memberCertificateUrl(school.id, 'page', selection)}>Retry this certificate</a>
        <a href={list}>Back to released certificates</a>
      </p>
    </section>}
    {detail && list && <section className="panel" aria-labelledby="certificate-detail">
      <h2 id="certificate-detail">Bonafide certificate</h2>
      <p><a href={list}>Back to released certificates</a></p>
      <dl className={styles.details}>
        <div><dt>Reference</dt><dd>{detail.reference}</dd></div>
        <div><dt>School</dt><dd>{detail.schoolLabel}</dd></div>
        <div><dt>Learner</dt><dd>{detail.studentLabel}</dd></div>
        <div><dt>Academic year</dt><dd>{detail.academicYearLabel}</dd></div>
        <div><dt>Class and section</dt><dd>{detail.classLabel} · {detail.section}</dd></div>
        <div><dt>Recorded on</dt><dd><time dateTime={detail.capturedOn}>{detail.capturedOn}</time></dd></div>
        <div><dt>Issued on</dt><dd><time dateTime={detail.issuedOn}>{detail.issuedOn}</time></dd></div>
      </dl>
      <p className="hint">Dates use the school’s local calendar. These details reflect the school’s released record.</p>
      {capability.pdfAvailable && selection ? <CertificateDownload url={memberCertificateUrl(school.id, 'pdf', selection)} /> :
        <p className="hint">PDF download is unavailable for this workspace.</p>}
    </section>}
  </HomeworkFrame>;
}
