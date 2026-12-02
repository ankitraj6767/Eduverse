'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { z } from 'zod';
import { homeworkUrl, type homeworkOptionsSchema, type HomeworkScope } from '../../../../lib/homework-contracts';
import { saveHomeworkDraft, setHomeworkPublication, type HomeworkState } from './actions';
import styles from './homework.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

function Message({ state }: { state: HomeworkState }) {
  return state.message ? <p role={state.kind === 'success' ? 'status' : 'alert'}
    className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p> : null;
}

export function DraftForm({ scope, terms, subjects }: Pick<z.output<typeof homeworkOptionsSchema>, 'terms' | 'subjects'> & { scope: HomeworkScope }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [termId, setTermId] = useState('');
  const [generation, setGeneration] = useState(0);
  const [state, action, pending] = useActionState<HomeworkState, FormData>(async (previous, form) => {
    if (previous.kind === 'unconfirmed'||previous.kind==='success') return previous;
    let result: HomeworkState;
    try { result = await saveHomeworkDraft(scope, form); }
    catch {
      return { kind: 'unconfirmed', message: 'We could not confirm the draft was saved. Check the class homework list before trying again.' };
    }
    if (result.kind === 'success') { setTermId(''); setGeneration((value) => value + 1); }
    return result;
  }, { kind: 'idle' });
  const term = terms.find(({ id }) => id === termId);
  const checkRequired = state.kind === 'unconfirmed';
  const blocked = !ready || pending || checkRequired || state.kind==='success';
  return <section className={'panel ' + styles.panel} aria-labelledby="draft-homework">
    <h2 id="draft-homework">New homework draft</h2>
    <p className="hint">Write class-wide instructions only. Do not include student names, grades, or private information.</p>
    {!terms.length || !subjects.length ? <p className="hint">Add at least one term and subject in the school’s curriculum before drafting homework.</p> :
      <form key={generation} action={action} className={styles.form} onReset={(event) => event.preventDefault()}
        onSubmit={(event) => { if (blocked || !term) event.preventDefault(); }} aria-labelledby="draft-homework">
        <label>Term<select required name="termId" value={termId} onChange={(event) => setTermId(event.target.value)} disabled={blocked}>
          <option value="">Choose term</option>
          {terms.map((row) => <option key={row.id} value={row.id}>{row.label} ({row.startsOn} to {row.endsOn})</option>)}
        </select></label>
        <label>Subject<select required name="subjectId" defaultValue="" disabled={blocked}>
          <option value="">Choose subject</option>
          {subjects.map((row) => <option key={row.id} value={row.id}>{row.code} · {row.label}</option>)}
        </select></label>
        <label>Title<input required name="title" maxLength={140} disabled={!ready || pending || state.kind==='success'} readOnly={checkRequired} /></label>
        <label>Instructions<textarea required name="instructions" maxLength={4000} disabled={!ready || pending || state.kind==='success'} readOnly={checkRequired} /></label>
        <label>Due date<input required name="dueOn" type="date" min={term?.startsOn} max={term?.endsOn}
          aria-describedby="homework-date-help" disabled={blocked || !term} /></label>
        <p id="homework-date-help" className="hint">{term ? 'Choose a date from ' + term.startsOn + ' to ' + term.endsOn + '.' : 'Select a term for its available dates.'}</p>
        <div className={styles.buttons}><button className="button" disabled={blocked || !term}>{pending ? 'Saving…' : 'Save draft'}</button></div>
      </form>}
    <Message state={state} />
    {state.kind==='success'&&<div className={styles.buttons}>
      {state.draftPath&&<a className="button secondary" href={state.draftPath}>Review the exact saved draft</a>}
      <a className="text-link" href={homeworkUrl(scope)}>Start another homework draft</a>
    </div>}
    {checkRequired && <p><a className="button secondary" href={homeworkUrl(scope)}>Check class homework list</a></p>}
  </section>;
}

export function PublicationForm({ scope, item, continuationOnly=false }: {
  scope: HomeworkScope; item: { id: string; title: string; published: boolean; revision: number };continuationOnly?:boolean;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [state, action, pending] = useActionState<HomeworkState, FormData>(
    (previous,form)=>{
      if(previous.kind==='unconfirmed'||previous.kind==='conflict'||(continuationOnly&&previous.kind==='success'))return previous;
      if(continuationOnly&&(item.published||item.revision!==0||form.get('published')!=='true'||form.get('expectedRevision')!=='0'))return previous;
      return setHomeworkPublication(scope,item.id,form).catch(()=>({kind:'unconfirmed',
        message:'We could not confirm the publication change. Reload this homework to check the current status before taking another action.'}));
    }, {kind:'idle'},
  );
  // A refreshed list can keep this row mounted after another editor changes it.
  // Keep an exact local receipt only until the server list catches up.
  const saved = state.kind === 'success' ? state.saved : undefined;
  const { published, revision } = saved && saved.revision > item.revision ? saved : item;
  const superseded = saved && (saved.revision !== revision || saved.published !== published);
  const blocked=!ready||pending||state.kind==='conflict'||state.kind==='unconfirmed';
  return <div className={styles.publication}>
    <p className={styles.status}>{published ? 'Published' : 'Draft'}</p>
    {(!continuationOnly||(!published&&revision===0))&&<form key={revision + ':' + published} action={action} className={styles.form} aria-label={'Publication for ' + item.title}>
      <input type="hidden" name="expectedRevision" value={revision} />
      <input type="hidden" name="published" value={String(!published)} />
      <label className="role-checkbox"><input type="checkbox" required name="confirm" disabled={blocked} />
        {published ? 'I confirm withdrawing this from the family portal.' : 'I confirm sharing this with linked families.'}
      </label>
      <div className={styles.buttons}>
        <button className="button secondary" type="submit" disabled={blocked}>
          {pending ? 'Saving…' : published ? 'Withdraw homework' : 'Publish homework'}
        </button>
        {(state.kind==='conflict'||state.kind==='unconfirmed')&&<button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload homework</button>}
      </div>
    </form>}
    {!superseded && <Message state={state} />}
  </div>;
}
