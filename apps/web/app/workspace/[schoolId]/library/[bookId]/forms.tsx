'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { staffBookTransitions, type StaffLibraryBook, type StaffLibraryCopy } from '../../../../../lib/staff-library-contracts';
import styles from '../../homework/homework.module.css';
import { addLibraryCopy, changeLibraryBook, retireLibraryCopy, inspectLibraryCopy, type LibraryAccessionLookup, type LibraryChange } from '../actions';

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

// A USB scanner can enter the same exact label as keyboard input. No camera or device access.
export function LibraryCopyLookupForm({school,book}:{school:string;book:string}) {
  const [input,setInput]=useState({value:'',edit:0});
  const ready=useSyncExternalStore(subscribe,()=>true,()=>false);
  const [reply,find,busy]=useActionState<{input:string;edit:string;outcome:LibraryAccessionLookup}|null,FormData>(
    async (_before,form)=>{
      // Bind the reply to the exact dispatched form, not just the label text:
      // editing A → B → A must never restore the first answer.
      const reviewedInput=String(form.get('accessionCode')??''),edit=String(form.get('lookupEdit')??'');
      const outcome=await inspectLibraryCopy(school,book,form);
      return {input:reviewedInput,edit,outcome};
    },null);
  const outcome=reply&&reply.input===input.value&&reply.edit===String(input.edit)?reply.outcome:undefined;
  return <form action={find} className={styles.form} aria-label="Inspect an exact accession for this book">
    <fieldset className={styles.form} disabled={!ready||busy}>
      <legend>Find a physical copy by its accession code</legend>
      <input type="hidden" name="lookupEdit" value={input.edit}/>
      <label>Inventory label to check<input name="accessionCode" required maxLength={40} autoComplete="off"
        value={input.value} onChange={event=>{
          const value=event.target.value;
          setInput(previous=>({value,edit:previous.edit+1}));
        }}/></label>
      <button className="button secondary" type="submit" disabled={!input.value.trim()}>Check this accession</button>
    </fieldset>
    <p className="hint">Shows the recorded status when checked, for this book only. It does not check whether a copy can be borrowed.</p>
    {busy?<p role="status">Checking this exact accession.</p>:outcome?.kind==='found'?
      <p role="status"><strong>{outcome.copy.accessionCode}</strong> ·
        {' '}{outcome.copy.status==='ACTIVE'?'Active inventory record':'Retired permanently'} · Revision {outcome.copy.revision}</p>:
      outcome?.kind==='invalid'?<p role="alert">Enter one complete staff accession code.</p>:
      outcome?.kind==='unavailable'?<p role="status">No matching copy could be verified for this book.</p>:null}
  </form>;
}
