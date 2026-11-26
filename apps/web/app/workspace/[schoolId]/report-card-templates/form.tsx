'use client';

import Link from 'next/link';
import { useActionState, useState } from 'react';
import { reportSectionKinds, reportSections, reportTemplateUrl, type ReportSection, type ReportTemplate } from '../../../../lib/report-template-contracts';
import { appendTemplate, type TemplateSaveState } from './actions';
import styles from './templates.module.css';

const idle: TemplateSaveState = { kind: 'idle' };

export function ReportTemplateEditor({ schoolId, after, template }: { schoolId: string; after?: string; template?: ReportTemplate }) {
  const [key, setKey] = useState('');
  const [label, setLabel] = useState(template?.label ?? '');
  const [sections, setSections] = useState<ReportSection[]>(template?.sections ?? [{ kind: 'EXAM_RESULTS', heading: reportSections.EXAM_RESULTS }]);
  const [state, action, pending] = useActionState<TemplateSaveState, FormData>(
    (_previous, form) => appendTemplate(schoolId, template?.id, form), idle);
  const fieldsLocked = pending || !!state.saved;
  const submitLocked = fieldsLocked || (state.kind === 'conflict' && !!template);
  const canAppend = !template || template.version < Number.MAX_SAFE_INTEGER;
  function move(index: number, delta: number) {
    setSections((rows) => {
      const displaced = index + delta;
      if (displaced < 0 || displaced >= rows.length) return rows;
      const updated = [...rows];
      [updated[index], updated[displaced]] = [updated[displaced], updated[index]];
      return updated;
    });
  }

  return <form className={'panel ' + styles.panel + ' ' + styles.form} action={action}
    onReset={(event) => event.preventDefault()} aria-labelledby="template-editor-label">
    <h2 id="template-editor-label">{template ? 'Create a new version' : 'Create a template'}</h2>
    {template ? <p className="hint">Start from version {template.version}. Saving never changes this version or any historical report.</p>
      : <p className="hint">A permanent key groups future versions of the same template.</p>}
    {!canAppend && <p className="hint">This template reached the maximum supported version.</p>}
    <fieldset className="role-fields" disabled={fieldsLocked || !canAppend} aria-label="Template definition">
      {!template && <><label>Template key
        <input name="key" required pattern="[a-z][a-z0-9\x2D]{0,39}" maxLength={40} autoComplete="off"
          aria-describedby="template-key-hint" value={key} onChange={(event) => setKey(event.target.value)} placeholder="midyear-report" />
      </label><p className="hint" id="template-key-hint">Start with a lowercase letter. Use lowercase letters, digits, or hyphens.</p></>}
      <label>Template name<input name="label" required maxLength={120} value={label} onChange={(event) => setLabel(event.target.value)} autoComplete="off" /></label>
      <h3>Included sections</h3>
      <p className="hint">Sections appear in the order below. Use the arrows to move them.</p>
      {!sections.length && <p className="hint">Add at least one section before saving.</p>}
      <ol className={styles.sections}>
        {sections.map(({ kind, heading }, index) => <li className={styles.part} key={kind}>
          <p><strong>{index + 1}. {reportSections[kind]}</strong></p>
          <input type="hidden" name="kind" value={kind} />
          <label>{reportSections[kind]} heading<input name="heading" required maxLength={90} value={heading}
            onChange={(event) => setSections((rows) => rows.map((row) => row.kind === kind ? { ...row, heading: event.target.value } : row))} /></label>
          <div className={styles.buttons}>
            <button className="button secondary" type="button" disabled={index === 0} aria-label={'Move ' + reportSections[kind] + ' up'} onClick={() => move(index, -1)}>↑ Move up</button>
            <button className="button secondary" type="button" disabled={index === sections.length - 1} aria-label={'Move ' + reportSections[kind] + ' down'} onClick={() => move(index, 1)}>↓ Move down</button>
            <button className="button secondary" type="button" aria-label={'Remove ' + reportSections[kind]} onClick={() => setSections((rows) => rows.filter((row) => row.kind !== kind))}>Remove</button>
          </div>
        </li>)}
      </ol>
      <div className={styles.buttons}>{reportSectionKinds.filter((kind) => !sections.some((part) => part.kind === kind)).map((kind) =>
        <button className="button secondary" key={kind} type="button"
          onClick={() => setSections((rows) => rows.some((row) => row.kind === kind) ? rows : [...rows, { kind, heading: reportSections[kind] }])}>
          Add {reportSections[kind]}
        </button>)}</div>
    </fieldset>
    <div className={styles.buttons}>
      <button type="submit" className="button" disabled={submitLocked || !canAppend || !sections.length}>
        {pending ? 'Saving…' : template ? 'Save new version' : 'Create template'}
      </button>
      {state.kind === 'conflict' && <Link className="button secondary" prefetch={false} href={reportTemplateUrl(schoolId)}>Open latest templates</Link>}
      {state.saved && <Link className="button secondary" prefetch={false}
        href={reportTemplateUrl(schoolId, after, state.saved.id)}>View saved version {state.saved.version}</Link>}
    </div>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'}
      className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
