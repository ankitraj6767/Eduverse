import type { Metadata } from 'next';
import Link from 'next/link';
import { academicView } from '../../../../lib/academic-view';
import { staffLibraryBooks } from '../../../../lib/staff-library-api';
import { LIBRARY_BATCH, librarySearchParams, staffLibraryQuery } from '../../../../lib/staff-library-contracts';
import { HomeworkFrame } from '../homework/frame';
import styles from '../homework/homework.module.css';
import { libraryAccess } from './access';
import { LibraryBookMetadata } from './projection';

export const metadata: Metadata = {title: 'Staff library', robots: {index: false, follow: false}};
export const dynamic = 'force-dynamic';
export default async function StaffLibrary({params, searchParams}: {
  params: Promise<{schoolId: string}>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const {token, school, canManage, base} = await libraryAccess((await params).schoolId);
  const parsed = staffLibraryQuery.safeParse(await searchParams);
  const values = parsed.success ? await academicView(staffLibraryBooks(token, school.id, parsed.data)) : undefined;
  const rows = values?.slice(0, LIBRARY_BATCH);
  const last = rows?.at(-1);
  const hasMore = !!last && (values?.length ?? 0) > LIBRARY_BATCH;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Staff library" caption="School inventory">
    <p className="lead">Browse book drafts, published titles, and archived books. Accession codes are only visible in the physical-copy inventory. This does not lend, reserve, or assign books to people.</p>
    <p><Link className="button secondary" prefetch={false} href={base + '/inventory-summary'}>Open inventory summary</Link></p>
    {canManage && parsed.success && <p><Link className="button primary" prefetch={false} href={base + '/new'}>Create a book draft</Link></p>}
    <section className={'panel ' + styles.panel} aria-labelledby="catalogue-filter">
      <h2 id="catalogue-filter">Find a book</h2>
      <form action={base} method="get" className={styles.form} aria-label="Filter staff library">
        <label>Title, author, or ISBN starts with<input name="search" type="search" maxLength={80}
          defaultValue={parsed.success ? parsed.data.search : ''} /></label>
        <div><button className="button secondary" type="submit">Search books</button></div>
      </form>
      {!parsed.success && <p role="alert">Use up to 80 characters of plain text to search the catalogue. Apply filters again to return to the first page.</p>}
    </section>
    {rows && parsed.success && <section className={'panel attendance-roster ' + styles.panel} aria-labelledby="staff-books">
      <h2 id="staff-books">Book records</h2>
      {rows.length ? <ul className={styles.items}>{rows.map((book) => <li className={styles.item} key={book.id}>
        <h3><Link className="text-link" prefetch={false} href={base + '/' + book.id}>{book.title}</Link></h3>
        <LibraryBookMetadata book={book} />
      </li>)}</ul> : <p>No books match this search.</p>}
      {(parsed.data.after || hasMore) && <nav className="pagination" aria-label="Staff book pages">
        {parsed.data.after && <Link className="button secondary" prefetch={false}
          href={base + '?' + librarySearchParams({...parsed.data, after: undefined})}>First page</Link>}
        {hasMore && <Link className="button secondary" prefetch={false}
          href={base + '?' + librarySearchParams({...parsed.data, after: last!.id})}>Next page</Link>}
      </nav>}
    </section>}
  </HomeworkFrame>;
}
