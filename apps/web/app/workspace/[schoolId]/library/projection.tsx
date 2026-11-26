import type { StaffLibraryBook } from '../../../../lib/staff-library-contracts';

const states = {DRAFT:'Private draft', PUBLISHED:'Published', ARCHIVED:'Archived permanently'};
export function LibraryBookMetadata({book}: {book: StaffLibraryBook}) {
  return <>
    {book.author && <p>{book.author}</p>}
    {book.isbn && <p><strong>ISBN-13:</strong> {book.isbn}</p>}
    <p><strong>Status:</strong> {states[book.state]}</p>
    <p><strong>Active physical copies:</strong> {book.activeCopies}</p>
  </>;
}
