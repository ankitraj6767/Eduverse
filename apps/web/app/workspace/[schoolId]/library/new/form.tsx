'use client';

import { useActionState } from 'react';
import Link from 'next/link';
import styles from '../../homework/homework.module.css';
import { newLibraryBook, type LibraryChange } from '../actions';

export function NewBookForm({school, base}: {school: string; base: string}) {
  const [result, save, pending] = useActionState<LibraryChange, FormData>(
    async (_previous, data) => newLibraryBook(school, data), {kind:'idle'});
  const locked = pending || result.kind === 'success' || result.kind === 'conflict';
  return <form action={save} onReset={(event) => event.preventDefault()} aria-label="Create a book draft" className={styles.form}>
    <fieldset className={styles.form} disabled={locked}>
      <label>Book title<input name="title" maxLength={180} required /></label>
      <label>Author (optional)<input name="author" maxLength={160} /></label>
      <label>ISBN (optional)<input name="isbn" maxLength={24} aria-describedby="book-isbn-help" /></label>
      <p className="hint" id="book-isbn-help">Enter an ISBN-10 or ISBN-13 with or without spaces or hyphens. A valid ISBN-10 is saved as its matching ISBN-13.</p>
      <div><button className="button primary" type="submit">{pending ? 'Creating draft…' : 'Create private draft'}</button></div>
    </fieldset>
    {result.message && <p role={result.kind === 'success' ? 'status' : 'alert'}>{result.message}</p>}
    {result.created && <p><Link href={base + '/' + result.created} prefetch={false}>Open new book draft</Link></p>}
    {result.kind === 'conflict' && <p><Link href={base} prefetch={false}>Review staff library</Link></p>}
  </form>;
}
