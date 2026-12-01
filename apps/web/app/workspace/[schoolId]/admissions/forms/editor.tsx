'use client';

import { useActionState, useLayoutEffect, useRef, useState, useSyncExternalStore } from 'react';
import type { z } from 'zod';
import type { pipelineSummary } from '../../../../../lib/admission-contracts';
import { checkManagedForm, type ManagedForm } from '../../../../../lib/managed-admission-form-contracts';
import { saveNewForm, savePublication, type FormState } from './actions';
import styles from './forms.module.css';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;
const idle: FormState = { kind: 'idle', messages: [] };
const needsPublicationReload = (state: FormState) => state.kind === 'conflict' || state.kind === 'unconfirmed';
type Option = { id: number; value: string };
type Question = { id: number; key: string; label: string; required: boolean; options: Option[] };

function Messages({ state }: { state: FormState }) {
  if (!state.messages.length) return null;
  return <div className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>
    {state.messages.length === 1 ? state.messages[0] : <ul className={styles.messages}>{state.messages.map((message) => <li key={message}>{message}</li>)}</ul>}
  </div>;
}

export function FormEditor({ schoolId, pipelines }: { schoolId: string; pipelines: Array<z.infer<typeof pipelineSummary>> }) {
  const ready = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const next = useRef(1);
  const draftForm = useRef<HTMLFormElement>(null);
  const focusAfterEdit = useRef<string | null>(null);
  const [title, setTitle] = useState('');
  const [formKey, setKey] = useState('');
  const [pipelineId, setPipeline] = useState('');
  const [guidance, setGuidance] = useState('');
  const [questions, setQuestions] = useState<Question[]>([]);
  const spokenPipelineLabel = (label: string) => label.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase();
  const pipelineNames = new Map<string, number>();
  for (const { label } of pipelines) {
    const name = spokenPipelineLabel(label);
    pipelineNames.set(name, (pipelineNames.get(name) ?? 0) + 1);
  }
  const hasSharedNames = [...pipelineNames.values()].some((count) => count > 1);
  useLayoutEffect(() => {
    const id = focusAfterEdit.current;
    focusAfterEdit.current = null;
    if (id) draftForm.current?.querySelector<HTMLElement>('#' + id)?.focus();
  }, [questions]);
  const [state, action, pending] = useActionState<FormState, FormData>(async () => {
    const checked = checkManagedForm({
      title, formKey, pipelineId, guidance,
      questions: questions.map((item) => ({ key: item.key, label: item.label, required: item.required, options: item.options.map(({ value }) => value) })),
    });
    if (checked.errors) return { kind: 'error', messages: checked.errors };
    const result = await saveNewForm(schoolId, checked.value);
    if (result.kind === 'success') {
      setTitle(''); setKey(''); setPipeline(''); setGuidance(''); setQuestions([]);
    }
    return result;
  }, idle);

  function update(id: number, patch: Partial<Omit<Question, 'id'>>) {
    setQuestions((current) => current.map((item) => item.id === id ? { ...item, ...patch } : item));
  }

  return <form ref={draftForm} className={'panel ' + styles.panel} action={action} noValidate onReset={(event) => event.preventDefault()} aria-label="Create admissions form">
    <h2>Create an admissions form</h2>
    <p className="hint">New forms start closed. Use multiple-choice questions only. Do not ask for sensitive applicant details.</p>
    <fieldset className={styles.fields} aria-label="Form definition" disabled={!ready || pending}>
      <div><label htmlFor="admission-form-title">Form title</label><input id="admission-form-title" value={title} maxLength={100} required onChange={(e) => setTitle(e.target.value)} /></div>
      <div><label htmlFor="admission-form-key">Form key</label><input id="admission-form-key" value={formKey} maxLength={48} required
        spellCheck={false} autoCapitalize="none" onChange={(e) => setKey(e.target.value)} /><p className="hint">Used in the website address, for example <code>grade-one</code>.</p></div>
      <div><label htmlFor="admission-form-pipeline">Admissions pipeline</label>
        <select id="admission-form-pipeline" value={pipelineId} required onChange={(e) => setPipeline(e.target.value)}
          aria-describedby={hasSharedNames ? 'admission-pipeline-disambiguation' : undefined}>
          <option value="">Choose a pipeline</option>{pipelines.map(({ id, label }) =>
            <option key={id} value={id}>{(pipelineNames.get(spokenPipelineLabel(label)) ?? 0) > 1 ? label + ' (pipeline ID ' + id + ')' : label}</option>)}
        </select>
        {hasSharedNames && <p id="admission-pipeline-disambiguation" className="hint">For matching names, compare the pipeline ID with the one in its address on the Admissions page.</p>}</div>
      <div><label htmlFor="admission-form-guidance">Applicant instructions (optional)</label>
        <textarea id="admission-form-guidance" value={guidance} maxLength={600} rows={3} onChange={(e) => setGuidance(e.target.value)} /></div>
      <section className={styles.fields} aria-label="Multiple-choice questions">
        <h3>Multiple-choice questions</h3>
        <p className="hint">Add up to eight questions. You can also create a form without questions. Each question needs two to ten distinct options.</p>
        {questions.map((question, index) => <fieldset key={question.id} className={styles.question}>
          <legend>Question {index + 1}</legend>
          <div><label htmlFor={'question-label-' + question.id}>Question wording</label><input id={'question-label-' + question.id} value={question.label}
            required maxLength={100} onChange={(e) => update(question.id, { label: e.target.value })} /></div>
          <div><label htmlFor={'question-key-' + question.id}>Question key</label><input id={'question-key-' + question.id} value={question.key}
            required maxLength={24} autoCapitalize="none" spellCheck={false} onChange={(e) => update(question.id, { key: e.target.value })} />
            <p className="hint">Start with a lowercase letter, then use lowercase letters, numbers or hyphens.</p></div>
          <label className="role-checkbox"><input type="checkbox" checked={question.required} onChange={(e) => update(question.id, { required: e.target.checked })} />Answer required</label>
          {question.options.map((option, i) => <div key={option.id} className={styles.option}>
            <div><label htmlFor={'choice-' + option.id}>Option {i + 1}</label><input id={'choice-' + option.id} required maxLength={60}
              value={option.value} onChange={(e) => update(question.id, { options: question.options.map((row) => row.id === option.id ? { ...row, value: e.target.value } : row) })} /></div>
            {question.options.length > 2 && <button type="button" className="button secondary" aria-label={'Remove option ' + (i + 1)}
              onClick={() => {
                const neighbour = question.options[i + 1] ?? question.options[i - 1];
                if (!neighbour) return;
                focusAfterEdit.current = 'choice-' + neighbour.id;
                update(question.id, { options: question.options.filter((row) => row.id !== option.id) });
              }}>Remove</button>}
          </div>)}
          <div className={styles.buttons}>
            <button type="button" className="button secondary" disabled={question.options.length >= 10} onClick={() => {
              const id = next.current++;
              focusAfterEdit.current = 'choice-' + id;
              update(question.id, { options: [...question.options, { id, value: '' }] });
            }}>Add option</button>
            <button type="button" className="button secondary" onClick={() => {
              const neighbour = questions[index + 1] ?? questions[index - 1];
              focusAfterEdit.current = neighbour ? 'question-label-' + neighbour.id : 'admission-add-question';
              setQuestions((items) => items.filter((item) => item.id !== question.id));
            }}>
              Remove question {index + 1}
            </button>
          </div>
        </fieldset>)}
        <div><button id="admission-add-question" type="button" className="button secondary" disabled={questions.length >= 8} onClick={() => {
          const id = next.current++;
          const options = [{ id: next.current++, value: '' }, { id: next.current++, value: '' }];
          focusAfterEdit.current = 'question-label-' + id;
          setQuestions((items) => [...items, { id, key: '', label: '', required: false, options }]);
        }}>Add question</button></div>
      </section>
    </fieldset>
    <div className={styles.buttons}><button className="button" type="submit" disabled={!ready || pending}>{pending ? 'Creating…' : 'Create closed form'}</button></div>
    <Messages state={state} />
  </form>;
}

function currentPublication(item: ManagedForm, saved?: ManagedForm) {
  // Only an exact newer receipt bridges a lagging server component refresh.
  return saved?.id === item.id && saved.revision > item.revision ? saved : item;
}
const publicationSnapshot = (record: ManagedForm) => record.id + ':' + record.revision + ':' + record.enabled;

export function PublicationControl({ schoolId, item, qualifiedTitle }: { schoolId: string; item: ManagedForm; qualifiedTitle?: string }) {
  const ready = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [confirmedSnapshot, setConfirmedSnapshot] = useState<string | null>(null);
  const [lastReceipt, setLastReceipt] = useState<ManagedForm>();
  const [state, action, pending] = useActionState<FormState, FormData>(async (previous, form) => {
    if (needsPublicationReload(previous)) return previous;
    const latest = currentPublication(item, previous.saved ?? lastReceipt);
    if (form.get('expectedRevision') !== String(latest.revision) || form.get('expectedEnabled') !== String(latest.enabled)) {
      return { kind: 'conflict', messages: ['The intake state changed. Your change was not sent. Reload and review it before trying again.'] };
    }
    const result = await savePublication(schoolId, latest.id, !latest.enabled, form).catch((): FormState => ({
      kind: 'unconfirmed', messages: ['We could not confirm whether the intake changed. Reload its publication state before trying again.'],
    }));
    if (result.saved) { setLastReceipt(result.saved); setConfirmedSnapshot(null); }
    return result;
  }, idle);
  const record = currentPublication(item, state.saved ?? lastReceipt);
  const snapshot = publicationSnapshot(record);
  const message = state.kind === 'success' && state.saved && publicationSnapshot(state.saved) !== snapshot ? idle : state;
  const reloadRequired = needsPublicationReload(state);
  const blocked = !ready || pending || reloadRequired;
  const publicationAction = record.enabled ? 'Close intake' : 'Open intake';

  return <div className={styles.fields}>
    <p><strong>{reloadRequired && 'Last confirmed: '}{record.enabled ? 'Intake open' : 'Intake closed'}</strong>
      {!reloadRequired && record.enabled && ' · Visible only if the school website is public.'}</p>
    <form action={action} className={styles.fields} onReset={(event) => event.preventDefault()}
      onSubmit={(event) => { if (blocked) event.preventDefault(); }} aria-label={'Publication for ' + (qualifiedTitle ?? item.title)}>
      <input type="hidden" name="expectedRevision" value={record.revision} />
      <input type="hidden" name="expectedEnabled" value={String(record.enabled)} />
      <label className="role-checkbox">
        <input name="confirm" type="checkbox" checked={confirmedSnapshot === snapshot}
          onChange={(e) => setConfirmedSnapshot(e.target.checked ? snapshot : null)} required disabled={blocked} />
        {record.enabled ? 'I confirm new applications should stop for this form.' : 'I confirm this form can accept new applications when the school website is public.'}
      </label>
      <div className={styles.buttons}>
        <button className="button" type="submit" disabled={blocked}
          aria-label={qualifiedTitle && !pending ? publicationAction + ' for ' + qualifiedTitle : undefined}>{pending ? 'Saving…' : publicationAction}</button>
        {reloadRequired && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload publication state</button>}
      </div>
      <Messages state={message} />
    </form>
  </div>;
}
