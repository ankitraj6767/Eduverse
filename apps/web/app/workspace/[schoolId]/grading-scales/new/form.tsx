'use client';

import { useActionState, useRef, useState, useSyncExternalStore } from 'react';
import Link from 'next/link';
import { scaleDraftSchema, type GradingScale, type ScaleDraft } from '../../../../../lib/grading-scale-contracts';
import { appendScale, type ScaleReply } from '../actions';
import { GradeBands } from '../bands';
import styles from '../../exams/exam.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
type BandInput = { id: number; minimumPercent: string; gradeLabel: string };
export function ScaleForm({ schoolId, existing, root }: { schoolId: string; existing: GradingScale | null; root: string }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [key, editKey] = useState(existing?.key ?? '');
  const [label, editLabel] = useState(existing?.label ?? '');
  const [bands, setBands] = useState<BandInput[]>(() => existing?.bands.map((band, id) =>
    ({ id, minimumPercent: band.minimumPercent.toFixed(2), gradeLabel: band.gradeLabel })) ??
    [{ id: 0, minimumPercent: '0', gradeLabel: '' }]);
  const nextBandId = useRef(bands.length);
  const [preview, setPreview] = useState<ScaleDraft | null>(null);
  const [check, setCheck] = useState('');
  const [state, action, pending] = useActionState<ScaleReply, FormData>(
    (previous, data) => previous.kind === 'uncertain' ? Promise.resolve(previous) :
      appendScale(schoolId, existing?.id ?? null, data),
    { kind: 'idle' },
  );
  const reviewLatest = state.kind === 'conflict' || state.kind === 'uncertain';
  const blocked = !ready || pending || reviewLatest;
  function review() {
    const valid = scaleDraftSchema.safeParse({ key, label, bands });
    setCheck(valid.success ? '' : 'Use a lowercase scale key, a name, and 1–20 distinct thresholds and labels. Include a 0% threshold. Use up to two decimal places.');
    if (valid.success) setPreview(valid.data);
  }
  function editBand(id: number, name: 'minimumPercent' | 'gradeLabel', value: string) {
    setBands((items) => items.map((band) => band.id === id ? { ...band, [name]: value } : band));
  }
  return <div className={styles.form}>
    {!preview ? <div className={styles.form}>
      {existing ? <p>Scale key: <strong>{existing.key}</strong></p> :
        <label>Scale key<input maxLength={40} value={key} disabled={blocked} onChange={(event) => editKey(event.target.value)}
          spellCheck={false} autoCapitalize="none" autoComplete="off" /></label>}
      <label>Scale name<input maxLength={100} value={label} disabled={blocked} onChange={(event) => editLabel(event.target.value)} /></label>
      {bands.map((row, index) => <fieldset className={styles.fields} key={row.id}>
        <legend>Band {index + 1}</legend>
        <label>Minimum percentage<input value={row.minimumPercent} inputMode="decimal" disabled={blocked} maxLength={6}
          onChange={(event) => editBand(row.id, 'minimumPercent', event.target.value)} /></label>
        <label>Grade label<input value={row.gradeLabel} maxLength={24} disabled={blocked}
          onChange={(event) => editBand(row.id, 'gradeLabel', event.target.value)} /></label>
        <div className={styles.actions}><button type="button" className="button secondary" disabled={blocked || bands.length === 1}
          aria-label={'Remove band ' + (index + 1)} onClick={() => setBands((items) => items.filter((band) => band.id !== row.id))}>Remove band</button></div>
      </fieldset>)}
      <div className={styles.actions}><button type="button" className="button secondary" disabled={blocked || bands.length >= 20}
        onClick={() => { const id = nextBandId.current++; setBands((items) => [...items, { id, minimumPercent: '', gradeLabel: '' }]); }}>Add a band</button>
        <button type="button" className="button" disabled={blocked} onClick={review}>Review exact bands</button></div>
      {check && <p role="alert" className="alert">{check}</p>}
    </div> : <form className={styles.form} action={action} aria-label="Save immutable grading scale" onReset={(event) => event.preventDefault()}>
      <h3>Review {preview.label} · Version {(existing?.version ?? 0) + 1}</h3>
      <p className="hint">Scale key: {preview.key}. Earlier versions will not change.</p>
      <GradeBands bands={preview.bands} />
      <input type="hidden" name="key" value={preview.key} />
      <input type="hidden" name="label" value={preview.label} />
      {preview.bands.map((band) => <div hidden key={band.minimumPercent}>
        <input type="hidden" name="minimumPercent" value={band.minimumPercent.toFixed(2)} />
        <input type="hidden" name="gradeLabel" value={band.gradeLabel} />
      </div>)}
      <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={blocked} />I confirm these exact bands can be saved permanently.</label>
      <div className={styles.actions}>
        <button type="button" className="button secondary" disabled={blocked} onClick={() => setPreview(null)}>Back to bands</button>
        <button type="submit" className="button" disabled={blocked}>{pending ? 'Saving…' : 'Save immutable version'}</button></div>
    </form>}
    {state.message && <p role="alert" className="alert">{state.message}</p>}
    {reviewLatest && <Link className="button secondary" href={root}>Review latest versions</Link>}
  </div>;
}
