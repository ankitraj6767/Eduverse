'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { lookupAssetTag, type AssetTagLookupOutcome } from './tag-lookup-action';

const subscribe = () => () => {};
const clientReady = () => true;
const serverReady = () => false;

export function AssetTagLookupForm({ school }: { school: string }) {
  const [result, submit, pending] = useActionState<AssetTagLookupOutcome | null, FormData>(lookupAssetTag.bind(null, school), null);
  const [edited, setEdited] = useState(false);
  // Keep the private lookup inert until React can handle this submission in place.
  const ready = useSyncExternalStore(subscribe, clientReady, serverReady);
  const blocked = !ready || pending;
  return <section className="panel" aria-labelledby="asset-tag-lookup-title">
    <h2 id="asset-tag-lookup-title">Find an asset by tag</h2>
    <p>Enter the exact tag on one school asset. This is a read-only check.</p>
    <form action={submit} onSubmit={(event) => {
      if (blocked) { event.preventDefault(); return; }
      setEdited(false);
    }}>
      <p><label htmlFor="asset-lookup-tag">Physical asset tag</label><br />
        <input id="asset-lookup-tag" name="tag" required maxLength={40} disabled={blocked}
          autoComplete="off" autoCapitalize="characters" spellCheck={false} onChange={() => setEdited(true)} />
      </p>
      <button type="submit" className="button secondary" disabled={blocked}>{pending ? 'Checking…' : 'Check exact tag'}</button>
    </form>
    {!pending && !edited && result?.kind === 'found' &&
      <p role="status"><a href={result.url} referrerPolicy="no-referrer">Open the verified asset record</a></p>}
    {!pending && !edited && result?.kind === 'unavailable' &&
      <p role="alert">Could not verify this exact asset tag. No record was shown.</p>}
  </section>;
}
