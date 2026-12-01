'use client';

import { useActionState, useRef, useState, useSyncExternalStore, type FormEvent } from 'react';
import { stageOutcomes, validatePipeline, type PipelineDraft } from '../../../../../../lib/admission-builder-contracts';
import { outcomeLabels } from '../../../../../../lib/admission-contracts';
import { publishPipeline, type CreatePipelineState } from './actions';
import styles from './builder.module.css';

type Stage = { id: number; key: string; label: string; outcome: PipelineDraft['stages'][number]['outcome'] };
type Edge = { id: number; from: string; to: string };
const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;
const initialStages: Stage[] = [
  { id: 1, key: '', label: '', outcome: 'OPEN' },
  { id: 2, key: '', label: '', outcome: 'ADMITTED' },
];
const initialEdges: Edge[] = [{ id: 3, from: '1', to: '2' }];

function ErrorList({ errors }: { errors: string[] }) {
  return errors.length > 0 && <div className="alert" role="alert" tabIndex={-1} id="pipeline-errors">
    <strong>Check your pipeline</strong><ul>{errors.map((message) => <li key={message}>{message}</li>)}</ul>
  </div>;
}

export function PipelineBuilder({ schoolId }: { schoolId: string }) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const counter = useRef(4);
  const [label, setLabel] = useState('');
  const [stages, setStages] = useState(initialStages);
  const [edges, setEdges] = useState(initialEdges);
  const [entry, setEntry] = useState(1);
  const [errors, setErrors] = useState<string[]>([]);
  const [notice, setNotice] = useState<string>();
  const [review, setReview] = useState<PipelineDraft | null>(null);
  const reviewTitle = useRef<HTMLHeadingElement>(null);
  const [state, submit, pending] = useActionState<CreatePipelineState, FormData>((_previous, form) =>
    publishPipeline(schoolId, review, form.get('confirmed') === 'on'), { errors: [] });

  function reviseStage(id: number, fields: Partial<Omit<Stage, 'id'>>) {
    setStages((items) => items.map((item) => item.id === id ? { ...item, ...fields } : item));
  }
  function reviseStageOutcome(id: number, outcome: Stage['outcome']) {
    reviseStage(id, { outcome });
    if (outcome === 'OPEN') return;
    const from = String(id);
    const wasEntry = entry === id;
    const outgoing = edges.filter((edge) => edge.from === from).length;
    if (wasEntry) setEntry(0);
    if (outgoing) setEdges((items) => items.map((edge) => edge.from === from ? { ...edge, from: '' } : edge));
    if (wasEntry || outgoing) setNotice([
      wasEntry ? 'Entry point cleared. Choose an in-progress stage as the entry point.' : '',
      outgoing ? 'Reconnect ' + outgoing + (outgoing === 1 ? ' outgoing transition' : ' outgoing transitions') + ' from an in-progress stage.' : '',
    ].filter(Boolean).join(' '));
  }
  function reviseEdge(id: number, fields: Partial<Omit<Edge, 'id'>>) {
    setEdges((items) => items.map((item) => item.id === id ? { ...item, ...fields } : item));
  }
  function removeStage(id: number) {
    const bound = String(id);
    const affected = edges.filter((edge) => edge.from === bound || edge.to === bound).length;
    setStages((items) => items.filter((item) => item.id !== id));
    setEdges((items) => items.map((edge) => ({
      ...edge, from: edge.from === bound ? '' : edge.from, to: edge.to === bound ? '' : edge.to,
    })));
    if (entry === id) setEntry(0);
    setNotice(affected ? 'Stage removed. Reconnect ' + affected + ' affected transition(s) before reviewing.' : 'Stage removed.');
  }
  function reviewDraft(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const keys = new Map(stages.map((stage) => [String(stage.id), stage.key]));
    const result = validatePipeline({
      label,
      stages: stages.map(({ id, ...stage }) => ({ ...stage, entryPoint: id === entry })),
      transitions: edges.map(({ from, to }) => ({ fromStage: keys.get(from) ?? '', toStage: keys.get(to) ?? '' })),
    });
    if ('errors' in result) {
      setErrors(result.errors);
      requestAnimationFrame(() => document.getElementById('pipeline-errors')?.focus());
      return;
    }
    setErrors([]);
    setReview(result.draft);
    requestAnimationFrame(() => reviewTitle.current?.focus());
  }

  if (review) {
    const labelByKey = new Map(review.stages.map((stage) => [stage.key, stage.label]));
    const spoken = (label: string) => label.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase();
    // Name each endpoint as it appeared in the chooser when names would otherwise collide.
    // Recheck the qualified names too: an authored label can already resemble one.
    for (;;) {
      const counts = new Map<string, number>();
      for (const label of labelByKey.values()) {
        const caption = spoken(label);
        counts.set(caption, (counts.get(caption) ?? 0) + 1);
      }
      let changed = false;
      for (const { key, label } of review.stages) {
        if (labelByKey.get(key) === label && (counts.get(spoken(label)) ?? 0) > 1) {
          labelByKey.set(key, label + ' (' + key + ')');
          changed = true;
        }
      }
      if (!changed) break;
    }
    return <section className="panel">
      <h2 ref={reviewTitle} tabIndex={-1}>Review {review.label}</h2>
      <p className="hint">Review the entry point, outcomes and allowed transitions. To change a published workflow later, create a new pipeline.</p>
      <div className={styles.preview}>
        <section><h3>Stages</h3><ol>
          {review.stages.map((stage) => <li key={stage.key}><strong>{stage.label}</strong> ({stage.key}) · {outcomeLabels[stage.outcome]}{stage.entryPoint && ' · Entry point'}</li>)}
        </ol></section>
        <section><h3>Allowed transitions</h3><ul>
          {review.transitions.map((edge) => <li key={edge.fromStage + ':' + edge.toStage}>{labelByKey.get(edge.fromStage)} → {labelByKey.get(edge.toStage)}</li>)}
        </ul></section>
      </div>
      <form className={styles.fields} action={submit} aria-label="Publish admission pipeline">
        <ErrorList errors={state.errors} />
        <label className="role-checkbox"><input name="confirmed" type="checkbox" required disabled={pending} />
          I understand this pipeline cannot be edited after publishing.</label>
        <div className={styles.buttons}>
          <button className="button secondary" type="button" disabled={pending} onClick={() => {
            setReview(null);
            requestAnimationFrame(() => document.getElementById('pipeline-name')?.focus());
          }}>Back to edit</button>
          <button className="button" disabled={pending} type="submit">{pending ? 'Publishing…' : 'Publish pipeline'}</button>
        </div>
      </form>
    </section>;
  }

  const stageOption = (stage: Stage, index: number) =>
    <option key={stage.id} value={stage.id}>{stage.label || 'Stage ' + (index + 1)}{stage.key ? ' (' + stage.key + ')' : ''}</option>;
  const options = stages.map(stageOption);
  const originOptions = stages.map((stage, index) => stage.outcome === 'OPEN' ? stageOption(stage, index) : null);
  return <form className="panel" aria-label="Build admission pipeline" onSubmit={reviewDraft} noValidate>
    <fieldset disabled={!hydrated} className={styles.fields} aria-label="Pipeline draft">
      <div>
        <label htmlFor="pipeline-name">Pipeline name</label>
        <input id="pipeline-name" value={label} onChange={(e) => setLabel(e.target.value)} maxLength={100} required />
      </div>
      <ErrorList errors={errors} />
      {notice && <p className="hint" role="status">{notice}</p>}
      <div className={styles.fields}>
        <h2>Stages</h2>
        <p className="hint">Choose one in-progress stage as the entry point. Stage keys are unique codes, such as <code>initial-review</code>.</p>
        {stages.map((stage, index) => <fieldset key={stage.id} className={styles.row}>
          <legend>Stage {index + 1}</legend>
          <div><label htmlFor={'stage-label-' + stage.id}>Stage name</label>
            <input id={'stage-label-' + stage.id} value={stage.label} onChange={(e) => reviseStage(stage.id, { label: e.target.value })} maxLength={100} required /></div>
          <div><label htmlFor={'stage-key-' + stage.id}>Stage key</label>
            <input id={'stage-key-' + stage.id} value={stage.key} onChange={(e) => reviseStage(stage.id, { key: e.target.value })}
              maxLength={24} required spellCheck={false} autoCapitalize="none" autoComplete="off" /></div>
          <div><label htmlFor={'stage-outcome-' + stage.id}>Stage outcome</label>
            <select id={'stage-outcome-' + stage.id} value={stage.outcome} onChange={(e) => reviseStageOutcome(stage.id, e.target.value as Stage['outcome'])}>
              {stageOutcomes.map((value) => <option key={value} value={value}>{outcomeLabels[value]}</option>)}
            </select></div>
          <label className="role-checkbox"><input name="entry" type="radio" value={stage.id} checked={entry === stage.id} disabled={stage.outcome !== 'OPEN'} onChange={() => setEntry(stage.id)} />Entry point</label>
          <button className="button secondary" type="button" disabled={stages.length <= 2} onClick={() => removeStage(stage.id)}>Remove stage {index + 1}</button>
        </fieldset>)}
        <div><button className="button secondary" type="button" disabled={stages.length >= 24} onClick={() => {
          const id = counter.current++;
          setStages((items) => [...items, { id, key: '', label: '', outcome: 'OPEN' }]);
          requestAnimationFrame(() => document.getElementById('stage-label-' + id)?.focus());
        }}>Add stage</button></div>
      </div>
      <div className={styles.fields}>
        <h2>Allowed transitions</h2>
        <p className="hint">Only in-progress stages can be transition starting points. Every stage must be reachable from the entry point and lead to at least one final outcome.</p>
        {edges.map((edge, index) => <fieldset key={edge.id} className={styles.row}>
          <legend>Transition {index + 1}</legend>
          <div><label htmlFor={'edge-from-' + edge.id}>From stage</label>
            <select id={'edge-from-' + edge.id} value={edge.from} onChange={(e) => reviseEdge(edge.id, { from: e.target.value })} required>
              <option value="">Choose an in-progress stage</option>{originOptions}
            </select></div>
          <div><label htmlFor={'edge-to-' + edge.id}>To stage</label>
            <select id={'edge-to-' + edge.id} value={edge.to} onChange={(e) => reviseEdge(edge.id, { to: e.target.value })} required>
              <option value="">Choose a stage</option>{options}
            </select></div>
          <button className="button secondary" type="button" disabled={edges.length <= 1} onClick={() => setEdges((items) => items.filter((item) => item.id !== edge.id))}>
            Remove transition {index + 1}
          </button>
        </fieldset>)}
        <div><button className="button secondary" type="button" disabled={edges.length >= 96} onClick={() => {
          const id = counter.current++;
          setEdges((items) => [...items, { id, from: '', to: '' }]);
          requestAnimationFrame(() => document.getElementById('edge-from-' + id)?.focus());
        }}>Add transition</button></div>
      </div>
      <div><button className="button" type="submit">Review pipeline</button></div>
    </fieldset>
  </form>;
}
