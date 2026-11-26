'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { staffBookTransitions, type StaffLibraryBook, type StaffLibraryCopy } from '../../../../../lib/staff-library-contracts';
import styles from '../../homework/homework.module.css';
import { addLibraryCopy, changeLibraryBook, retireLibraryCopy, type LibraryChange } from '../actions';

const choices = {PUBLISHED:'Publish book', DRAFT:'Withdraw publication', ARCHIVED:'Archive permanently'} as const;
const warning = {
  PUBLISHED:'I confirm publishing this book to the school catalogue.',
  DRAFT:'I confirm removing this book from the published catalogue.',
  ARCHIVED:'I confirm permanently archiving this book. It cannot be republished or receive new copies.',
} as const;
const subscribe = () => () => {};
const idle: LibraryChange = {kind:'idle'};
function Feedback({result, url}: {result: LibraryChange; url: string}) {
  return <>
    {result.message && <p role={result.kind === 'success' ? 'status' : 'alert'}>{result.message}</p>}
    {result.kind === 'conflict' && <p><a className="button secondary" href={url}>Reload current book</a></p>}
  </>;
}
export function LibraryBookStateForm({school, book, url}: {school:string; book:StaffLibraryBook; url:string}) {
  const [selected, setSelected] = useState<StaffLibraryBook['state'] | ''>('');
  const [confirmed, setConfirmed] = useState(false);
  const [result, save, busy] = useActionState<LibraryChange, FormData>(async (_prior, data) => {
    const changed = await changeLibraryBook(school, book.id, data);
    if (changed.kind === 'success') { setSelected(''); setConfirmed(false); }
    return changed;
  }, idle);
  const hydrated = useSyncExternalStore(subscribe, () => true, () => false);
  const allowed = staffBookTransitions(book.state);
  const choice = selected && allowed.includes(selected) ? selected : '';
  return <form action={save} onReset={(event) => event.preventDefault()} className={styles.form} aria-label="Change book state">
    <fieldset className={styles.form} disabled={!hydrated || busy || result.kind === 'conflict'}>
      <label>Book action<select name="state" value={choice} required onChange={(event) => {
        setSelected(event.target.value as typeof selected); setConfirmed(false);
      }}>
        <option value="">Choose an action</option>
        {allowed.map((state) => <option key={state} value={state}>{choices[state]}</option>)}
      </select></label>
      <input name="expectedRevision" type="hidden" value={book.revision} />
      {choice && <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={confirmed}
        required onChange={(event) => setConfirmed(event.target.checked)} />{warning[choice]}</label>}
      <div><button className="button secondary" type="submit" disabled={!choice || !confirmed}>{busy ? 'Saving change…' : choice ? choices[choice] : 'Apply book action'}</button></div>
    </fieldset>
    <Feedback result={result} url={url}/>
  </form>;
}
export function AddCopyForm({school, book, url}: {school:string; book:string; url:string}) {
  const [code, setCode] = useState('');
  const [result, save, busy] = useActionState<LibraryChange, FormData>(async (_prior, data) => {
    const added = await addLibraryCopy(school, book, data);
    if (added.kind === 'success') setCode('');
    return added;
  }, idle);
  return <form action={save} onReset={(event) => event.preventDefault()} className={styles.form} aria-label="Add a physical copy">
    <fieldset className={styles.form} disabled={busy || result.kind === 'conflict'}>
      <label>Accession code<input name="accessionCode" type="text" maxLength={40} required
        onChange={(event) => setCode(event.target.value)} value={code} spellCheck={false} autoComplete="off" /></label>
      <div><button className="button primary" type="submit">{busy ? 'Adding copy…' : 'Add physical copy'}</button></div>
    </fieldset>
    <Feedback result={result} url={url}/>
  </form>;
}
export function RetireCopyForm({school, book, copy, after, url}: {
  school:string; book:string; copy:StaffLibraryCopy; after?:string; url:string;
}) {
  const [result, save, busy] = useActionState<LibraryChange, FormData>(
    async (_prior, data) => retireLibraryCopy(school, book, copy.id, after, data), idle);
  return <details>
    <summary>Retire this copy</summary>
    <form action={save} className={styles.form} aria-label={'Retire copy ' + copy.accessionCode}>
      <fieldset className={styles.form} disabled={busy || result.kind === 'conflict' || result.kind === 'success'}>
        <input name="expectedRevision" type="hidden" value={copy.revision}/>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required />
          I confirm permanent retirement of this exact copy.</label>
        <div><button className="button secondary" type="submit">{busy ? 'Retiring copy…' : 'Confirm retirement'}</button></div>
      </fieldset>
      <Feedback result={result} url={url}/>
    </form>
  </details>;
}
