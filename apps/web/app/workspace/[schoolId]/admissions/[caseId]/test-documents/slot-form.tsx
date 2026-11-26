'use client';

import { useActionState } from 'react';
import { createSyntheticSlot } from './actions';

export function SyntheticSlotForm({ school, caseId }: { school: string; caseId: string }) {
  const [error, action, pending] = useActionState(createSyntheticSlot.bind(null, school, caseId), '');
  return <form action={action} className="attendance-roster">
    <p><label>Fictional slot label <input name="label" type="text" required maxLength={100} placeholder="Sample transcript" /></label></p>
    <p><label><input name="synthetic" type="checkbox" value="yes" required /> This label contains no real applicant information.</label></p>
    <button className="button secondary" type="submit" disabled={pending}>{pending ? 'Creating test slot…' : 'Create test slot'}</button>
    {error && <p role="alert">{error}</p>}
  </form>;
}
