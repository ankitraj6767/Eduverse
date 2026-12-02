'use client';

import { useActionState } from 'react';
import { joinSchool } from './actions';

export function JoinForm({selectedSchool}: {selectedSchool?:string}={}) {
  const [state, action, pending] = useActionState(joinSchool.bind(null,selectedSchool), { kind: 'ready', message: '' });
  if (state.kind === 'unconfirmed') return <div>
    <p id="join-unconfirmed" className="alert" role="alert">{state.message}</p>
    <p><a href={'/workspace/' + state.schoolId} className="button secondary" aria-describedby="join-unconfirmed">Check school access</a></p>
  </div>;
  return <form action={action} className="academic-form" aria-label="Use a school invitation">
    <fieldset disabled={pending} className="academic-fields" aria-label="Invitation details">
      <div><label htmlFor="invite-school">School ID</label><input id="invite-school" name="school" required defaultValue={selectedSchool} readOnly={selectedSchool!==undefined} maxLength={36} autoComplete="off" spellCheck={false} /></div>
      <div><label htmlFor="invite-token">Invitation code</label><input id="invite-token" name="token" type="password" required maxLength={43} autoComplete="off" spellCheck={false} /></div>
    </fieldset>
    <button className="button" type="submit" disabled={pending}>{pending ? 'Checking…' : 'Join school'}</button>
    {state.message && <p className="alert" role="alert">{state.message}</p>}
  </form>;
}
