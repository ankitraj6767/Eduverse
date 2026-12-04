'use client';

import { useActionState, useState } from 'react';
import { checkIssuedReference, type IssuedReferenceOutcome } from './issued-reference-action';

export function IssuedReferenceForm({ school }: { school: string }) {
  const [result, submit, pending] = useActionState<IssuedReferenceOutcome | null, FormData>(checkIssuedReference.bind(null, school), null);
  const [edited, setEdited] = useState(false);
  return <section className="panel" aria-labelledby="issued-reference-title">
    <h2 id="issued-reference-title">Check an issued invoice reference</h2>
    <p>Enter the exact school-issued invoice reference. This check does not open payment tools or change any records.</p>
    <form action={submit} onSubmit={() => setEdited(false)}>
      <p><label htmlFor="issued-invoice-reference">Issued invoice reference</label><br />
        <input id="issued-invoice-reference" name="reference" required maxLength={40} disabled={pending}
          autoComplete="off" autoCapitalize="characters" spellCheck={false} onChange={() => setEdited(true)} />
      </p>
      <button type="submit" className="button secondary" disabled={pending}>{pending ? 'Checking…' : 'Check exact reference'}</button>
    </form>
    {!pending && !edited && result?.kind === 'verified' &&
      <p role="status"><a href={result.url} referrerPolicy="no-referrer">Open the verified issuance check</a></p>}
    {!pending && !edited && result?.kind === 'unavailable' &&
      <p role="alert">Could not verify this exact issued invoice. No invoice was shown.</p>}
  </section>;
}
