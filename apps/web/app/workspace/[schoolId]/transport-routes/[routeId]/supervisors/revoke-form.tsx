'use client';
import {useActionState} from 'react';
import {revokeReviewedSupervisorGrant,type SupervisorRevokeResult} from './actions';

const idle:SupervisorRevokeResult={kind:'idle'};

export function RouteSupervisorRevokeForm({school,route,ticket}:{
  school:string;route:string;ticket:string;
}){
  const [result,submit,busy]=useActionState<SupervisorRevokeResult,FormData>(
    (_previous,form)=>revokeReviewedSupervisorGrant(school,route,ticket,form),idle);
  const canConfirm=result.kind==='idle'||result.kind==='invalid';
  return <form action={submit} aria-label="Confirm exact supervisor grant revocation">
    {canConfirm&&<fieldset disabled={busy}>
      <label><input type="checkbox" name="confirmed" value="yes" required/> Confirm revocation of this exact route grant</label>
      <button type="submit" className="button secondary">{busy?'Checking grant…':'Revoke route grant'}</button>
    </fieldset>}
    {result.message&&<p role="status">{result.message}</p>}
  </form>;
}
