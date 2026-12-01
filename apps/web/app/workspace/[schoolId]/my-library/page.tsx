import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { memberLibraryAvailable, memberLibraryCatalog } from '../../../../lib/member-library-api';
import { getMemberLibraryReservationCapability } from '../../../../lib/member-library-reservation-api';
import { libraryReservationUrl } from '../../../../lib/member-library-reservation-contracts';
import { sealLibraryReservation } from '../../../../lib/member-library-reservation-ticket';
import { key } from '../../../../lib/auth';
import { memberLibrarySelection, memberLibraryUrl, MEMBER_LIBRARY_PAGE } from '../../../../lib/member-library-contracts';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { LibraryLoanHistoryEntry } from './loans/entry';
import styles from './library.module.css';

export const metadata: Metadata = { title: 'School library catalog', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

export default async function MemberLibrary({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberLibraryAvailable(token, school.id))) notFound();
  const selection = memberLibrarySelection(await searchParams);
  const query = selection.kind === 'query' ? selection.query : null;
  const results = query ? await academicView(memberLibraryCatalog(token, school.id, query)) : [];
  const books = results.slice(0, MEMBER_LIBRARY_PAGE);
  const next = query && results.length > books.length ? books.at(-1)?.cursor : undefined;
  const reservationCapability = await getMemberLibraryReservationCapability(token, school.id).catch(() => null);
  const reservationEntries = query && reservationCapability?.enabled ? await Promise.all(books.map(async (book) =>
    book.activeCopies > 0 ? libraryReservationUrl(school.id, await sealLibraryReservation(key(), token, school.id,
      { kind: 'reserve', book: book.cursor, search: query.search, after: query.after })) : null)) : [];
  const root = memberLibraryUrl(school.id);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName} title="School library catalog">
    <RevalidatePrivatePage />
    <p className="lead">Find titles published by your school library. This catalog does not show whether a copy can be borrowed right now.</p>
    {(reservationCapability?.enabled || reservationCapability?.canReadLinkedChildren) &&
      <p><a className="button secondary" href={libraryReservationUrl(school.id)}>Library reservations</a></p>}
    <LibraryLoanHistoryEntry schoolId={school.id} token={token} />
    <section className="panel" aria-labelledby="library-search">
      <h2 id="library-search">Find a book</h2>
      <form className={styles.search} action={root} method="get" role="search" aria-label="Search school catalog">
        <label htmlFor="library-query">Title, author, or ISBN</label>
        <input id="library-query" name="search" type="search" required maxLength={80} defaultValue={query?.search} />
        <button className="button" type="submit">Search catalog</button>
        <a className="button secondary" href={memberLibraryUrl(school.id, { search: '' })}>Browse all books</a>
      </form>
      <p className="hint">Search the start of a title, author name, or ISBN. Enter ISBN digits without spaces or hyphens.</p>
      {selection.kind === 'invalid' && <p className="alert" role="alert">The search or page link is invalid. Enter a title, author, or ISBN to search, or choose Browse all books.</p>}
    </section>
    {query && <section className="panel" aria-labelledby="library-results">
      <h2 id="library-results">{query.search ? 'Search results' : 'Published books'}</h2>
      {query.search && <p className={styles.query}>Matches for “{query.search}”</p>}
      {books.length ? <ul className={styles.books} role="list">
        {books.map((book,index) => <li className={styles.book} key={book.cursor}>
          <h3>{book.title}</h3>
          <dl>
            {book.author && <div><dt>Author</dt><dd>{book.author}</dd></div>}
            {book.isbn && <div><dt>ISBN</dt><dd>{book.isbn}</dd></div>}
            <div><dt>Active copies</dt><dd>{book.activeCopies.toLocaleString('en-US')}</dd></div>
          </dl>
          {reservationEntries[index] && <a className="button secondary" href={reservationEntries[index]!}
            aria-label={'Review reservation for ' + book.title}>Review reservation</a>}
        </li>)}
      </ul> : <p>{query.after ? 'No more books on this page.' : query.search ? 'No published books match this search.' : 'No books have been published for this school.'}</p>}
      {(query.after || next) && <nav className="pagination" aria-label="Library catalog pages">
        {query.after && <a className="button secondary" href={memberLibraryUrl(school.id, { search: query.search })}>First catalog page</a>}
        {next && <a className="button secondary" href={memberLibraryUrl(school.id, { search: query.search, after: next })}>Next catalog page</a>}
      </nav>}
    </section>}
  </HomeworkFrame>;
}
