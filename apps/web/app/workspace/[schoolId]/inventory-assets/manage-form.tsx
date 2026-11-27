'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { assetDraftText, assetRevisionInput, assetStateText, nextAssetStates, type AssetDraft, type AssetState } from '../../../../lib/asset-register-contracts';
import { confirmAssetChange, prepareAssetChange, type AssetOutcome, type AssetPrepared } from './actions';
import styles from './assets.module.css';

type ExactTarget = (
  { kind: 'category'; category: string; revision: number; enabled: boolean }
  | { kind: 'asset'; category: string; asset: string; revision: number; state: AssetState }
) & { selection: string };
const subscribe = () => () => {};
const client = () => true;
const server = () => false;

function ReviewedValues({ draft }: { draft: AssetDraft }) {
  return <dl>
    {'category' in draft && <><dt>Category reference</dt><dd><code>{draft.category}</code></dd></>}
    {'asset' in draft && <><dt>Asset reference</dt><dd><code>{draft.asset}</code></dd></>}
    {'expectedRevision' in draft && <><dt>Expected revision</dt><dd>{draft.expectedRevision}</dd></>}
    {'code' in draft && <><dt>Category code</dt><dd>{draft.code}</dd></>}
    {'tag' in draft && <><dt>Asset tag</dt><dd>{draft.tag}</dd></>}
    {'label' in draft && <><dt>{draft.kind.endsWith('edit') || draft.kind === 'asset-label' ? 'New label' : 'Label'}</dt><dd>{draft.label}</dd></>}
    {'enabled' in draft && <><dt>New registrations</dt><dd>{draft.enabled ? 'Enabled' : 'Disabled'}</dd></>}
    {'state' in draft && <><dt>Requested state</dt><dd>{assetStateText[draft.state]}</dd></>}
  </dl>;
}
export function AssetManageForm({ school, target }: { school: string; target?: ExactTarget }) {
  const available = target?.kind === 'category'
    ? ([
      ...(target.revision < Number.MAX_SAFE_INTEGER ? ['category-edit'] as const : []),
      ...(target.enabled ? ['asset-new'] as const : []),
    ])
    : target?.kind === 'asset' ? ['asset-label', 'asset-state'] as const
      : ['category-new', 'category-edit', 'asset-new', 'asset-label', 'asset-state'] as const;
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [kind, setKind] = useState<AssetDraft['kind'] | ''>('');
  const [category, setCategory] = useState('');
  const [asset, setAsset] = useState('');
  const [revision, setRevision] = useState('');
  const [code, setCode] = useState('');
  const [label, setLabel] = useState('');
  const [enabled, setEnabled] = useState('');
  const [state, setState] = useState('');
  const [draft, setDraft] = useState<AssetPrepared>();
  const [outcome, setOutcome] = useState<AssetOutcome>();
  const [confirmed, setConfirmed] = useState(false);
  const [pending, start] = useTransition();
  const processing = useRef(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const reviewing = draft?.kind === 'ready';
  useEffect(() => { if (reviewing) heading.current?.focus(); }, [reviewing]);
  if (draft?.kind === 'ready') return <section aria-labelledby="asset-review-title">
    <h3 id="asset-review-title" tabIndex={-1} ref={heading}>{assetDraftText[draft.draft.kind]}</h3>
    <ReviewedValues draft={draft.draft} />
    {draft.draft.kind === 'asset-state' && draft.draft.state === 'RETIRED' &&
      <p>Retirement is permanent in this register. It does not dispose of the asset.</p>}
    {draft.draft.kind === 'category-edit' && !draft.draft.enabled &&
      <p>Disabling registration only stops new assets in this category. Existing records and history are retained.</p>}
    <form onSubmit={(event) => {
      event.preventDefault();
      if (!hydrated || !confirmed || processing.current || (outcome && outcome.kind !== 'error')) return;
      processing.current = true;
      start(async () => {
        try { setOutcome(await confirmAssetChange({ school, selection: draft.selection, confirmed: true })); }
        catch { setOutcome(draft.draft.kind === 'asset-state'
          ? { kind: 'error', message: 'We could not verify the state change. Retry the same review, not a duplicate.' }
          : { kind: 'denied', message: 'We could not verify this change. Ask an authorized asset reader to check before resubmitting.' }); }
        finally { processing.current = false; }
      });
    }}>
      {(!outcome || outcome.kind === 'error') && <fieldset disabled={!hydrated || pending}>
        <legend>Confirm this exact change</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />{' '}
          I confirm the reviewed change.</label>
        <p className={styles.actions}>
          <button type="submit" className="button" disabled={!confirmed}>
            {pending ? 'Recording…' : outcome?.kind === 'error' ? 'Retry same state change' : 'Confirm change'}
          </button>
          {!outcome && <button type="button" className="button secondary" onClick={() => { setDraft(undefined); setConfirmed(false); }}>Edit draft</button>}
        </p>
      </fieldset>}
      {outcome && (outcome.kind === 'saved' ? <div role="status" className="success">
        <p>{outcome.message}</p>
        <dl><dt>{draft.draft.kind.startsWith('category') ? 'Category reference' : 'Asset reference'}</dt>
          <dd><code>{outcome.reference}</code></dd><dt>Confirmed revision</dt><dd>{outcome.revision}</dd></dl>
        {outcome.url && <a href={outcome.url}>{draft.draft.kind.startsWith('category') ? 'Browse categories' : 'Open current asset'}</a>}
      </div> : <p className="alert" role="alert">{outcome.message}</p>)}
    </form>
  </section>;

  const targetsAsset = kind === 'asset-label' || kind === 'asset-state';
  const targetsCategory = !!kind && kind !== 'category-new';
  const needsRevision = kind === 'category-edit' || targetsAsset;
  const states = target?.kind === 'asset' ? nextAssetStates(target.state) : ['AVAILABLE', 'OUT_OF_SERVICE', 'RETIRED'] as const;
  function compose(): unknown {
    if (kind === 'category-new') return { kind, code, label };
    const categoryRef = target?.category ?? category.trim().toLowerCase();
    const assetRef = target?.kind === 'asset' ? target.asset : asset.trim().toLowerCase();
    const expectedRevision = target?.revision ?? assetRevisionInput(revision);
    if (kind === 'category-edit') return { kind, category: categoryRef, label, enabled: enabled === 'true' ? true : enabled === 'false' ? false : undefined, expectedRevision };
    if (kind === 'asset-new') return { kind, category: categoryRef, tag: code, label };
    const exact = { kind, category: categoryRef, asset: assetRef, expectedRevision };
    return kind === 'asset-label' ? { ...exact, label } : { ...exact, state };
  }
  return <form aria-label="Draft an asset register change" onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || !kind || processing.current || draft?.kind === 'denied') return;
    processing.current = true;
    start(async () => {
      try { setDraft(await prepareAssetChange({ school, draft: compose(), target: target?.selection })); }
      catch { setDraft({ kind: 'error', message: 'We could not prepare a review. No change was submitted.' }); }
      finally { processing.current = false; }
    });
  }}>
    <fieldset disabled={!hydrated || pending || draft?.kind === 'denied'}>
      <legend>Asset register change</legend>
      {!target && <p>Use exact references and revisions from a confirmed receipt or an authorized asset reader. This form does not look up records.</p>}
      <p><label htmlFor="asset-action">Change to review</label><br /><select id="asset-action" required value={kind} onChange={(event) => {
        const option = available.find((item) => item === event.target.value);
        setKind(option ?? ''); setCode(''); setLabel(''); setState(''); setEnabled('');
      }}>
        <option value="">Choose a change</option>{available.map((operation) => <option value={operation} key={operation}>{assetDraftText[operation]}</option>)}
      </select></p>
      {!target && targetsCategory && <p><label htmlFor="asset-category">Category reference</label><br />
        <input id="asset-category" value={category} maxLength={36} required onChange={(event) => setCategory(event.target.value)} /></p>}
      {!target && targetsAsset && <p><label htmlFor="asset-reference">Asset reference</label><br />
        <input id="asset-reference" value={asset} maxLength={36} required onChange={(event) => setAsset(event.target.value)} /></p>}
      {!target && needsRevision && <p><label htmlFor="asset-revision">Expected revision</label><br />
        <input id="asset-revision" value={revision} maxLength={16} inputMode="numeric" required pattern="(0|[1-9][0-9]{0,15})"
          onChange={(event) => setRevision(event.target.value)} /></p>}
      {(kind === 'category-new' || kind === 'asset-new') && <p><label htmlFor="asset-code">{kind === 'category-new' ? 'Category code' : 'Asset tag'}</label><br />
        <input id="asset-code" value={code} maxLength={kind === 'category-new' ? 32 : 40} required onChange={(event) => setCode(event.target.value)} /></p>}
      {kind && kind !== 'asset-state' && <p><label htmlFor="asset-label">Label</label><br />
        <input id="asset-label" value={label} maxLength={120} required onChange={(event) => setLabel(event.target.value)} /></p>}
      {kind === 'category-edit' && <p><label htmlFor="asset-enabled">New registrations</label><br />
        <select id="asset-enabled" required value={enabled} onChange={(event) => setEnabled(event.target.value)}>
          <option value="">Choose eligibility</option><option value="true">Enabled</option><option value="false">Disabled</option>
        </select></p>}
      {kind === 'asset-state' && <>
        {!target && <p>Available assets can move out of service. Only an out-of-service asset can become available again or be permanently retired.</p>}
        <p><label htmlFor="asset-new-state">Requested state</label><br />
          <select id="asset-new-state" required value={state} onChange={(event) => setState(event.target.value)}>
            <option value="">Choose a state</option>{states.map((next) => <option value={next} key={next}>{assetStateText[next]}</option>)}
          </select></p>
      </>}
      <button type="submit" className="button" disabled={!kind}>{pending ? 'Preparing…' : 'Review change'}</button>
    </fieldset>
    {draft && <p className="alert" role="alert">{draft.message}</p>}
  </form>;
}
