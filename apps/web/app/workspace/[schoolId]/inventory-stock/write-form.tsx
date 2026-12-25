'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { exactInteger, stockChangeLabels, stockDirectionLabels, type StockDraft, type StockMovementBalance } from '../../../../lib/stock-register-contracts';
import { checkRecordedStockChange, confirmStockChange, prepareStockChange, type ReviewedStockChange, type StockChangeOutcome, type StockMovementObservation } from './actions';
import styles from './stock-register.module.css';

export type ExactStockTarget = { item: string; revision: number; retirementAvailable: boolean; selection: string };
const subscribe = () => () => {};
const client = () => true;
const server = () => false;
type ActionKind = '' | 'rename' | 'retire' | 'movement';
function Detail({ draft, movementBalance }: { draft: StockDraft; movementBalance?: StockMovementBalance }) {
  if (draft.kind === 'create') return <dl>
    <dt>Item code</dt><dd>{draft.code}</dd><dt>Label</dt><dd>{draft.label}</dd><dt>Unit label</dt><dd>{draft.unitLabel}</dd>
  </dl>;
  return <dl>
    <dt>Item reference</dt><dd><code>{draft.item}</code></dd><dt>Expected revision</dt><dd>{draft.expectedRevision}</dd>
    {draft.kind === 'rename' && <><dt>New label</dt><dd>{draft.label}</dd></>}
    {draft.kind === 'movement' && <>
      <dt>Direction</dt><dd>{stockDirectionLabels[draft.direction]}</dd><dt>Whole units</dt><dd>{draft.amount}</dd>
      {movementBalance && <>
        <dt>Balance at reviewed revision</dt><dd>{movementBalance.before} {movementBalance.unitLabel}</dd>
        <dt>Balance if this movement is recorded</dt><dd>{movementBalance.after} {movementBalance.unitLabel}</dd>
      </>}
    </>}
  </dl>;
}

export function StockWriteForm({ school, mode, target }: { school: string; mode: 'create' | 'known' | 'receive'; target?: ExactStockTarget }) {
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [action, setAction] = useState<ActionKind>('');
  const [direction, setDirection] = useState('');
  const [inputItem, setItem] = useState('');
  const [revision, setRevision] = useState('');
  const [amount, setAmount] = useState('');
  const [code, setCode] = useState('');
  const [label, setLabel] = useState('');
  const [unit, setUnit] = useState('');
  const [prepared, setPrepared] = useState<ReviewedStockChange>();
  const [outcome, setOutcome] = useState<StockChangeOutcome>();
  const [observation, setObservation] = useState<StockMovementObservation>();
  const [confirmed, setConfirmed] = useState(false);
  const [pending, start] = useTransition();
  const inFlight = useRef(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const inReview = prepared?.kind === 'ready';
  useEffect(() => { if (inReview) heading.current?.focus(); }, [inReview]);
  const received = mode === 'receive';
  if (received && !target) return null;
  if (received && outcome?.kind === 'denied') return <p className="alert" role="alert">{outcome.message}</p>;
  if (prepared?.kind === 'ready') {
    const movement = prepared.draft.kind === 'movement';
    return <section aria-labelledby="stock-change-review">
      <h3 id="stock-change-review" tabIndex={-1} ref={heading}>{stockChangeLabels[prepared.draft.kind]}</h3>
      {!(received && outcome?.kind === 'uncertain') && <Detail draft={prepared.draft} movementBalance={prepared.movementBalance} />}
      {prepared.draft.kind === 'retire' && <p>Retirement is permanent and only succeeds at zero stock. Existing history is retained.</p>}
      {movement && <p>The register records the school-local date at acceptance. This does not place an order or contact anyone.</p>}
      <form onSubmit={(event) => {
        event.preventDefault();
        if (!hydrated || !confirmed || inFlight.current || outcome) return;
        inFlight.current = true;
        start(async () => {
          try { setOutcome(await confirmStockChange({ school, selection: prepared.selection, confirmed: true })); }
          catch { setOutcome(received
            ? { kind: 'uncertain', message: 'This receipt could not be verified. Check the recorded movement. Do not resubmit this receipt.' }
            : movement ? { kind: 'uncertain', message: 'We could not verify this movement. Check the recorded movement without submitting it again. Do not start a duplicate.' }
            : { kind: 'denied', message: 'We could not verify this change. Do not resubmit it until an authorized stock reader checks whether it took effect.' }); }
          finally { inFlight.current = false; }
        });
      }}>
        {!outcome && <fieldset disabled={!hydrated || pending}>
          <legend>Confirm this exact change</legend>
          <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />{' '}
            I confirm the reviewed change.</label>
          <p className={styles.actions}>
            <button className="button" disabled={!confirmed} type="submit">
              {pending ? 'Recording…' : 'Confirm change'}
            </button>
            {!outcome && <button className="button secondary" type="button" onClick={() => {
              setPrepared(undefined); setConfirmed(false);
            }}>Edit draft</button>}
          </p>
        </fieldset>}
        {outcome && (outcome.kind === 'success'
          ? <div className="success" role="status">
            <p>{outcome.message}</p><dl><dt>Item reference</dt><dd><code>{outcome.item}</code></dd>
              <dt>Confirmed revision</dt><dd>{outcome.revision}</dd></dl>
            {outcome.movementUrl && <p><a href={outcome.movementUrl}>Open exact recorded movement</a></p>}
            {outcome.url && <p><a href={outcome.url}>Open current item</a></p>}
          </div>
          : <p className="alert" role="alert">{outcome.message}</p>)}
      </form>
      {movement && outcome?.kind === 'uncertain' && <>
        <p>Checking is read-only; it does not submit a movement again.</p>
        {observation?.kind !== 'observed' && observation?.kind !== 'denied' && <button className="button secondary" type="button"
          disabled={!hydrated || pending} onClick={() => {
            if (!hydrated || inFlight.current) return;
            inFlight.current = true;
            start(async () => {
              try { setObservation(await checkRecordedStockChange({ school, selection: prepared.selection, confirmed: true })); }
              catch { setObservation({ kind: 'error', message: 'No exact recorded movement could be verified. Do not resubmit this movement.' }); }
              finally { inFlight.current = false; }
            });
          }}>{pending ? 'Checking…' : 'Check recorded movement'}</button>}
        {observation && <p className={observation.kind === 'observed' ? 'success' : 'alert'}
          role={observation.kind === 'observed' ? 'status' : 'alert'}>{observation.message}</p>}
      </>}
    </section>;
  }
  const compose = () => {
    if (mode === 'create') return { kind: 'create', code, label, unitLabel: unit };
    const item = target?.item ?? inputItem.toLowerCase().trim();
    const expectedRevision = target?.revision ?? exactInteger(revision, 0, Number.MAX_SAFE_INTEGER - 1);
    if (received) return { kind: 'movement', item, expectedRevision, direction: 'RECEIPT', amount: exactInteger(amount, 1, 1_000_000) };
    if (action === 'rename') return { kind: action, item, expectedRevision, label };
    if (action === 'retire') return { kind: action, item, expectedRevision };
    return { kind: action, item, expectedRevision, direction, amount: exactInteger(amount, 1, 1_000_000) };
  };
  return <form aria-label={mode === 'create' ? 'Draft a new stock item' : received ? 'Draft received units' : 'Draft an exact item change'} onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || inFlight.current || prepared?.kind === 'denied') return;
    inFlight.current = true;
    start(async () => {
      try { setPrepared(await prepareStockChange({ school, draft: compose(), exact: target?.selection })); }
      catch { setPrepared({ kind: 'error', message: 'We could not prepare a review. No change was submitted.' }); }
      finally { inFlight.current = false; }
    });
  }}>
    <fieldset disabled={!hydrated || pending || prepared?.kind === 'denied'}>
      <legend>{mode === 'create' ? 'New item details' : 'Exact item change'}</legend>
      {mode === 'create' ? <>
        <p>Item code and unit cannot be changed later. Item creation does not record a stock movement.</p>
        <p><label htmlFor="stock-code">Item code</label><br /><input id="stock-code" value={code} required maxLength={40}
          onChange={(event) => setCode(event.target.value)} /></p>
        <p><label htmlFor="stock-unit">Unit label</label><br /><input id="stock-unit" value={unit} required maxLength={32}
          onChange={(event) => setUnit(event.target.value)} /></p>
      </> : <>
        {target ? <p>Expected revision: <strong>{target.revision}</strong></p> : <>
          <p>Use the exact item reference and revision from a confirmed receipt or an authorized stock reader. This form does not look up the item.</p>
          <p><label htmlFor="stock-reference">Item reference</label><br /><input id="stock-reference" value={inputItem} required maxLength={36}
            onChange={(event) => setItem(event.target.value)} /></p>
          <p><label htmlFor="stock-revision">Expected revision</label><br /><input id="stock-revision" value={revision} required maxLength={16}
            inputMode="numeric" pattern="(0|[1-9][0-9]{0,15})" onChange={(event) => setRevision(event.target.value)} /></p>
        </>}
        {!received && <p><label htmlFor="stock-action">Change to review</label><br />
          <select id="stock-action" required value={action} onChange={(event) => {
            const value = event.target.value;
            if (['', 'rename', 'retire', 'movement'].includes(value)) setAction(value as ActionKind);
          }}>
            <option value="">Choose a change</option>
            <option value="rename">Change item label</option>
            <option value="movement">Record stock movement</option>
            {(!target || target.retirementAvailable) && <option value="retire">Permanently retire item</option>}
          </select>
        </p>}
      </>}
      {(mode === 'create' || action === 'rename') && <p><label htmlFor="stock-label">{mode === 'create' ? 'Item label' : 'New label'}</label><br />
        <input id="stock-label" value={label} required maxLength={120} onChange={(event) => setLabel(event.target.value)} /></p>}
      {(received || action === 'movement') && <>
        {!received && <p><label htmlFor="stock-direction">Direction</label><br /><select id="stock-direction" required value={direction}
          onChange={(event) => setDirection(event.target.value)}>
          <option value="">Choose direction</option><option value="RECEIPT">Receipt</option><option value="USED">Use</option>
        </select></p>}
        <p><label htmlFor="stock-amount">{received ? 'Whole units received' : 'Whole units'}</label><br /><input id="stock-amount" value={amount} required inputMode="numeric"
          pattern="[1-9][0-9]{0,6}" maxLength={7} onChange={(event) => setAmount(event.target.value)} /></p>
      </>}
      <button className="button" type="submit">{pending ? 'Preparing…' : 'Review change'}</button>
    </fieldset>
    {prepared && <p className="alert" role="alert">{prepared.message}</p>}
  </form>;
}
