'use client';

import { unstable_rethrow } from 'next/navigation';
import { useActionState, useSyncExternalStore } from 'react';
import { createSyntheticSlot, type SyntheticSlotResult } from './actions';

const idle: SyntheticSlotResult = { kind: 'idle', message: '' };
const subscribe = () => () => {};

export function SyntheticSlotForm({ school, caseId, documentsUrl, caseListAfter }: { school: string; caseId: string; documentsUrl: string; caseListAfter?: string }) {
  const ready = useSyncExternalStore(subscribe, () => true, () => false);
  const [state, action, pending] = useActionState<SyntheticSlotResult, FormData>(async (previous, form) => {
    if (previous.kind === 'unconfirmed') return previous;
    try {
      return await createSyntheticSlot(school, caseId, form, caseListAfter);
    } catch (error) {
      // An exact successful receipt and access refusal retain Next's redirect/not-found semantics.
      unstable_rethrow(error);
      return { kind: 'unconfirmed', message: 'The test slot could not be confirmed. Check this case’s slots before creating another.' };
    }
  }, idle);
  const mustCheck = state.kind === 'unconfirmed';
  const locked = !ready || pending || mustCheck;
  return <form action={action} className="attendance-roster" aria-label="Create a test slot"
    onSubmit={(event) => { if (locked) event.preventDefault(); }}>
    <fieldset disabled={locked}>
      <p><label>Fictional slot label <input name="label" type="text" required maxLength={100} placeholder="Sample transcript" /></label></p>
      <p><label><input name="synthetic" type="checkbox" value="yes" required /> This label contains no real applicant information.</label></p>
      <button className="button secondary" type="submit">{pending ? 'Creating test slot…' : 'Create test slot'}</button>
    </fieldset>
    {state.message && <p id="test-slot-create-result" role="alert">{state.message}</p>}
    {mustCheck && <p><a href={documentsUrl} aria-describedby="test-slot-create-result">Check this case’s slots</a></p>}
  </form>;
}
