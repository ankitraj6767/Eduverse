'use client';

import { useActionState, useRef, useState, useSyncExternalStore } from 'react';
import { parseMinorAmount, showMinorAmount, type FeeCurrency } from '../../../../../lib/fee-plan-contracts';
import { saveFeeDraft, type FeeState } from '../actions';
import styles from '../fees.module.css';

type Line = { id: number; label: string; amount: string; dueOn: string };
const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const blank = (id: number): Line => ({ id, label: '', amount: '', dueOn: '' });

export function FeeDraftForm({ schoolId, year, classes, currencies }: {
  schoolId: string; year?: { id: string; label: string; startsOn: string; endsOn: string }; 
  classes: Array<{ id: string; label: string; section: string }>; currencies: FeeCurrency[];
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const counter = useRef(2);
  const [yearId, setYear] = useState(year?.id ?? '');
  const [classId, setClass] = useState('');
  const [label, setLabel] = useState('');
  const [currency, setCurrency] = useState('');
  const [lines, setLines] = useState<Line[]>([blank(1)]);
  const [state, action, pending] = useActionState<FeeState, FormData>(async (_previous, form) => {
    return saveFeeDraft(schoolId, { yearId, classId, label, currency,
      lines: lines.map(({ label, amount, dueOn }) => ({ label, amount, dueOn })) }, form.get('confirm') === 'on');
  }, { kind: 'idle' });
  const precision = currencies.find(({ code }) => code === currency)?.currencyMinorDigits;
  const amounts = precision === undefined ? [] : lines.map(({ amount }) => parseMinorAmount(amount, precision));
  const total = amounts.length > 0 && amounts.every((amount) => amount !== undefined)
    ? amounts.reduce((sum, current) => sum + current, 0) : null;
  const update = (id: number, partial: Partial<Omit<Line, 'id'>>) => setLines((items) => items.map((item) => item.id === id ? { ...item, ...partial } : item));
  return <form action={action} onReset={(event) => event.preventDefault()} className={'panel ' + styles.panel} aria-label="Create fee plan">
    <h2>Fee plan details</h2>
    <fieldset className={styles.fields} disabled={!ready || pending} aria-label="Fee schedule">
      {year ? <p>Academic year: <strong>{year.label}</strong> · {year.startsOn} to {year.endsOn}</p> :
        <div><label htmlFor="fee-year">Academic year ID</label><input id="fee-year" value={yearId} onChange={(event) => setYear(event.target.value)} required maxLength={36} spellCheck={false} />
          <p className="hint">Your account cannot browse academic records. Enter the exact ID for a year in this school.</p></div>}
      {year ? <div><label htmlFor="fee-class">Class (optional)</label><select id="fee-class" value={classId} onChange={(event) => setClass(event.target.value)}>
        <option value="">All classes in the year</option>{classes.map((item) => <option key={item.id} value={item.id}>{item.label} · {item.section}</option>)}
      </select></div> : <div><label htmlFor="fee-class">Class ID (optional)</label><input id="fee-class" maxLength={36} value={classId}
        onChange={(event) => setClass(event.target.value)} spellCheck={false} /><p className="hint">Leave blank for all classes in this year.</p></div>}
      <div><label htmlFor="fee-plan-name">Fee plan name</label><input id="fee-plan-name" value={label} maxLength={100} onChange={(event) => setLabel(event.target.value)} required /></div>
      <div><label htmlFor="fee-currency">Currency</label><select id="fee-currency" value={currency} onChange={(event) => setCurrency(event.target.value)} required>
        <option value="">Choose a currency</option>{currencies.map((item) => <option key={item.code} value={item.code}>{item.code}</option>)}
      </select>
        {precision !== undefined && <p className="hint" aria-live="polite">{currency} uses {precision === 0 ? 'whole units' : 'up to ' + precision + ' decimal places'}. Amounts are not rounded.</p>}</div>
      <div className={styles.fields}><h3>Installments</h3>
        {lines.map((line, index) => <fieldset className={styles.line} key={line.id}><legend>Installment {index + 1}</legend>
          <div><label htmlFor={'fee-line-name-' + line.id}>Installment name</label><input id={'fee-line-name-' + line.id}
            value={line.label} onChange={(event) => update(line.id, { label: event.target.value })} maxLength={100} required /></div>
          <div><label htmlFor={'fee-line-amount-' + line.id}>Amount</label><input id={'fee-line-amount-' + line.id} inputMode="decimal"
            value={line.amount} onChange={(event) => update(line.id, { amount: event.target.value })} required maxLength={24} />
            <p className="hint">Use a decimal point for fractional units. Do not use currency signs or grouping separators.</p></div>
          <div><label htmlFor={'fee-line-due-' + line.id}>Due date</label><input id={'fee-line-due-' + line.id} type="date" required
            min={year?.startsOn} max={year?.endsOn} value={line.dueOn} onChange={(event) => update(line.id, { dueOn: event.target.value })} /></div>
          {lines.length > 1 && <button type="button" className="button secondary" onClick={() => setLines((items) => items.filter((item) => item.id !== line.id))}>
            Remove installment {index + 1}</button>}
        </fieldset>)}
        <div><button type="button" className="button secondary" disabled={lines.length >= 20} onClick={() => {
          const id = counter.current++;
          setLines((items) => [...items, blank(id)]);
          requestAnimationFrame(() => document.getElementById('fee-line-name-' + id)?.focus());
        }}>Add installment</button></div>
        {total !== null && precision !== undefined && <p aria-live="polite"><strong>Draft total:</strong> {showMinorAmount(total, precision, currency)}</p>}
      </div>
      <label className="role-checkbox"><input name="confirm" type="checkbox" required />I confirm this fee schedule is ready to create as an unpublished draft.</label>
    </fieldset>
    <div className={styles.buttons}><button type="submit" className="button" disabled={!ready || pending}>{pending ? 'Saving…' : 'Create fee plan draft'}</button></div>
    {state.message && <p className="alert" role="alert">{state.message}</p>}
  </form>;
}
