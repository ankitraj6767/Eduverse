'use client';

import { useActionState, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { lookupStockCode, type StockCodeLookupOutcome } from './code-lookup-action';

const subscribe = () => () => {};
const clientReady = () => true;
const serverReady = () => false;

export function StockCodeLookupForm({ school }: { school: string }) {
  const [result, submit, pending] = useActionState<StockCodeLookupOutcome | null, FormData>(lookupStockCode.bind(null, school), null);
  const [edited, setEdited] = useState(false);
  const submitted = useRef(false);
  const ready = useSyncExternalStore(subscribe, clientReady, serverReady);
  const blocked = !ready || pending;
  useEffect(() => { if (!pending) submitted.current = false; }, [pending, result]);

  return <section className="panel" aria-labelledby="stock-code-lookup-title">
    <h2 id="stock-code-lookup-title">Find a stock item by code</h2>
    <p>Enter the exact code printed on one item. This check does not change stock.</p>
    <form action={submit} onSubmit={(event) => {
      if (blocked || submitted.current) { event.preventDefault(); return; }
      submitted.current = true;
      setEdited(false);
    }}>
      <p><label htmlFor="stock-code-lookup">Stock code</label><br />
        <input id="stock-code-lookup" name="code" required maxLength={40} disabled={blocked}
          autoComplete="off" autoCapitalize="characters" spellCheck={false} onChange={() => setEdited(true)} />
      </p>
      <button type="submit" className="button secondary" disabled={blocked}>{pending ? 'Checking…' : 'Check exact stock code'}</button>
    </form>
    {!pending && !edited && result?.kind === 'found' &&
      <p role="status">{result.active ? 'Active item verified. ' : 'Retired item verified. '}
        <a href={result.url} referrerPolicy="no-referrer">Open the verified stock item</a>
      </p>}
    {!pending && !edited && result?.kind === 'unavailable' &&
      <p role="alert">Could not verify this exact stock code. No record was shown.</p>}
  </section>;
}
