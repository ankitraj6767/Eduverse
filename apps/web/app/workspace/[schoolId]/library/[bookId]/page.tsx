import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { staffLibraryReservationCapability } from '../../../../../lib/staff-library-reservation-api';
import { RESERVATIONS_STAFF_GRANTS, reservationStaffGrants, staffReservationPath } from '../../../../../lib/staff-library-reservation-contracts';
import { staffLibraryBookById, staffLibraryCopyPage } from '../../../../../lib/staff-library-api';
import { LIBRARY_LOANS_MANAGE, LIBRARY_LOANS_READ } from '../../../../../lib/library-circulation-contracts';
import { createStaffCopyLoanHref } from '../../../../../lib/staff-copy-loan-handoff';
import { LIBRARY_BATCH, copyLibraryQuery } from '../../../../../lib/staff-library-contracts';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import { libraryAccess } from '../access';
import { LibraryBookMetadata } from '../projection';
import {currentReplacementReview} from '../../../../../lib/library-draft-replacement-api';
import {replacementPath,sameTitle} from '../../../../../lib/library-draft-replacement-contracts';
import { AddCopyForm, LibraryBookStateForm, LibraryCopyLookupForm, RetireCopyForm } from './forms';

export const metadata: Metadata = {title: 'Staff library book', robots: {index: false, follow: false}};
export default async function StaffLibraryBookPage({params, searchParams}: {
  params: Promise<{schoolId: string; bookId: string}>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const route = await params;
  const id = schoolIdSchema.safeParse(route.bookId);
  const view = copyLibraryQuery.safeParse(await searchParams);
  if (!id.success || !view.success) notFound();
  const {token, school, canManage, base} = await libraryAccess(route.schoolId);
  const book = await academicView(staffLibraryBookById(token, school.id, id.data));
  const staffReservationsUrl = book.state === 'PUBLISHED' && RESERVATIONS_STAFF_GRANTS.some((grant) => school.permissions.includes(grant))
    ? await staffLibraryReservationCapability(token, school.id).then((caps) => {
      const grants=reservationStaffGrants(school.permissions,caps);
      return grants.canRead||grants.canManage
        ? staffReservationPath(school.id,book.id,undefined,grants.canRead?view.data.after:undefined) : null;
    }).catch(() => null)
    : null;
  const records = await academicView(staffLibraryCopyPage(token, school.id, book.id, view.data.after)).catch((cause: unknown) => {
    // The book was independently verified. A transient inventory error
    // cannot confirm that the copy page is empty or ready for management.
    if ((cause instanceof ApiError && [502, 503, 504].includes(cause.status)) ||
        (cause instanceof DOMException && cause.name === 'TimeoutError')) return null;
    throw cause;
  });
  const copies = records?.rows.slice(0, LIBRARY_BATCH) ?? [];
  const last = copies.at(-1);
  const hasMore = !!last && (records?.rows.length ?? 0) > LIBRARY_BATCH;
  const canLocateLoans = records?.verified && [LIBRARY_LOANS_READ, LIBRARY_LOANS_MANAGE].some(grant=>school.permissions.includes(grant));
  const loanLinks = canLocateLoans ? await Promise.all(copies.map(copy=>
    createStaffCopyLoanHref(token, school.id, book.id, copy.id, view.data.after))) : [];
  const replacementScope={school:school.id,book:book.id};
  const replacement=canManage&&book.state==='DRAFT'&&book.revision===0
    ?await currentReplacementReview(token,replacementScope).catch(()=>null):null;
  const replacementUrl=replacement&&replacement.member.id===school.id&&replacement.member.slug===school.slug&&
    replacement.member.displayName===school.displayName&&sameTitle(replacement.review.original,book)
    ?replacementPath(replacementScope):null;
  const canChangeBook = records !== null && canManage && book.state !== 'ARCHIVED';
  const detail = base + '/' + book.id;
  const url = detail + (view.data.after ? '?' + new URLSearchParams({after:view.data.after}) : '');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={book.title} caption="Staff library">
    <Link className="text-link" href={base} prefetch={false}>Back to staff library</Link>
    <div className={'academic-layout attendance-roster ' + styles.layout}>
      <section className={'panel ' + styles.panel} aria-labelledby="book-details">
        <h2 id="book-details">Book record</h2>
        <LibraryBookMetadata book={book} />
        {staffReservationsUrl && <p><a className="button secondary" href={staffReservationsUrl}>Open exact book reservations</a></p>}
        {replacementUrl&&<p><Link className="button secondary" href={replacementUrl} prefetch={false}>Review exact draft replacement</Link></p>}
        {canChangeBook && <LibraryBookStateForm school={school.id} book={book} url={url}/>}
        {book.state === 'ARCHIVED' && <p className="hint">This book cannot be republished or receive new copies. Existing accession records remain in the staff inventory.</p>}
      </section>
      {canChangeBook && <section className={'panel ' + styles.panel} aria-labelledby="add-book-copy">
        <h2 id="add-book-copy">Add physical copy</h2>
        <p className="hint">Assign a unique inventory code to the physical item, not a person.</p>
        <AddCopyForm school={school.id} book={book.id} url={url} />
      </section>}
    </div>
    <section className={'panel attendance-roster ' + styles.panel} aria-labelledby="book-copies">
      <h2 id="book-copies">Physical copies</h2>
      <p className="hint">Accession codes and retirement history are staff-only. Retiring a copy preserves its record.</p>
      <LibraryCopyLookupForm key={school.id+':'+book.id} school={school.id} book={book.id}/>
      {canManage && records && !records.verified && <>
        <p role="status">Permanent retirement is unavailable until this exact copy page can be verified.</p>
        <a className="button secondary" href={url}>Recheck this copy page</a>
      </>}
      {records === null ? <>
        <p role="status">Physical copies could not be checked. The verified book record is shown above.</p>
        <a className="button secondary" href={url}>Reload this copy page</a>
      </> : copies.length ? <ul className={styles.items}>{copies.map((copy,index) => <li className={styles.item} key={copy.id}>
        <h3>{copy.accessionCode}</h3>
        <p>{copy.status === 'ACTIVE' ? 'Active' : 'Retired permanently'}</p>
        {loanLinks[index] && <p><Link href={loanLinks[index]} prefetch={false}
          aria-label={'Check recorded loan for '+copy.accessionCode}>Check recorded loan</Link></p>}
        {canManage && records?.verified && copy.status === 'ACTIVE' && <RetireCopyForm school={school.id} book={book.id}
          copy={copy} after={view.data.after} url={url}/>}
      </li>)}</ul> : <p>No physical copies on this page.</p>}
      {records !== null && (view.data.after || hasMore) && <nav className="pagination" aria-label="Physical copy pages">
        {view.data.after && <Link className="button secondary" href={detail} prefetch={false}>First page</Link>}
        {hasMore && <Link className="button secondary" href={detail + '?' + new URLSearchParams({after:last!.id})} prefetch={false}>Next page</Link>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
