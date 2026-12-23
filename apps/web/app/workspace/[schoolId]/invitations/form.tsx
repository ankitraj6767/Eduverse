'use client';

import { useActionState, useState, useRef, useEffect, useSyncExternalStore, type FormEvent } from 'react';
import { changeInvitation, type InviteState } from './actions';
import { bindInvitationDisclosure, createInvitationDisclosure, type OrdinaryInviteDisclosure } from '../../../../lib/ordinary-invitation-disclosure';
const subscribe=()=>()=>{};
const readySnapshot=()=>true;
const serverSnapshot=()=>false;

export function InvitationForms({ school }: { school: string }) {
  const ready=useSyncExternalStore(subscribe,readySnapshot,serverSnapshot);
  const [current,setCurrent]=useState<OrdinaryInviteDisclosure>();
  const codeInput=useRef<HTMLInputElement>(null),dispatching=useRef(false);
  const accepted=useRef<{kind:'issue'|'revoke';epoch:number}|null>(null),listenersBound=useRef(false);
  const [disclosure]=useState(()=>createInvitationDisclosure(setCurrent,()=>{
    accepted.current=null;
    // React's state update need not flush before a navigation-cache snapshot.
    if(codeInput.current){codeInput.current.value='';codeInput.current.removeAttribute('value');}
    setCurrent(undefined);
  }));
  useEffect(()=>{
    const dispose=bindInvitationDisclosure(disclosure,window,document);
    listenersBound.current=true;
    return ()=>{listenersBound.current=false;dispose();};
  },[disclosure]);
  const [issued,issue,issuing]=useActionState<InviteState,FormData>(async(previous,form)=>{
    const submission=accepted.current;accepted.current=null;
    try{
      if(submission?.kind!=='issue'||document.visibilityState!=='visible')
        return {kind:'unconfirmed',message:'This invitation submission is no longer associated with the visible view. Reload before deciding what to do next.'};
      const epoch=submission.epoch;
      const result=await changeInvitation(school,'issue',previous,form);
      const {invitation,...status}=result;
      if(invitation&&result.kind==='issued'&&!disclosure.receive(epoch,invitation,document.visibilityState==='visible'))
        return {kind:'unconfirmed',message:'The invitation response is no longer being displayed. Do not create another automatically; the original code cannot be recovered here.'};
      return status;
    }catch{return {kind:'unconfirmed',message:'The invitation response could not be confirmed. Do not create another automatically.'};}
    finally{dispatching.current=false;}
  },{kind:'idle'});
  const [revoked,revoke,revoking]=useActionState<InviteState,FormData>(async(previous,form)=>{
    const submission=accepted.current;accepted.current=null;
    try{
      if(submission?.kind!=='revoke'||document.visibilityState!=='visible')
        return {kind:'unconfirmed',message:'This revocation submission is no longer associated with the visible view. Reload before deciding what to do next.'};
      const {invitation:_discard,...status}=await changeInvitation(school,'revoke',previous,form);
      return status;
    }catch{return {kind:'unconfirmed',message:'The revocation response could not be confirmed. Do not assume the code is invalid or automatically repeat the request.'};}
    finally{dispatching.current=false;}
  },{kind:'idle'});
  const unavailable=!ready||issuing||revoking;
  function startSubmission(event:FormEvent<HTMLFormElement>,state:InviteState,kind:'issue'|'revoke'){
    if(unavailable||!listenersBound.current||document.visibilityState!=='visible'||dispatching.current||state.kind==='unconfirmed'){event.preventDefault();return;}
    dispatching.current=true;
    accepted.current={kind,epoch:disclosure.begin()};
  }

  return <div className="academic-layout">
    <section className="panel" aria-labelledby="new-invitation">
      <h2 id="new-invitation">Create an invitation</h2>
      <form action={issue} className="academic-form" onSubmit={event=>startSubmission(event,issued,'issue')}>
        <fieldset className="academic-fields" disabled={unavailable||issued.kind==='unconfirmed'} aria-label="Recipient">
          <div><label htmlFor="invite-email">Verified email address</label>
            <input id="invite-email" name="email" type="email" autoComplete="off" maxLength={254} required /></div>
        </fieldset>
        <button className="button" disabled={unavailable||issued.kind==='unconfirmed'} type="submit">{issuing ? 'Creating…' : 'Create invitation'}</button>
        {issued.message && <p role={issued.kind === 'error' || issued.kind==='unconfirmed' ? 'alert' : 'status'}>{issued.message}</p>}
      </form>
      {current && <section aria-label="Invitation details" className="academic-fields">
        <p>Send the school ID and code privately to the intended recipient. The app does not send email. Keep the separate invitation ID in case you need to revoke it.</p>
        <label htmlFor="copy-school-id">School ID</label><input id="copy-school-id" readOnly value={school} />
        <label htmlFor="copy-invite-code">Invitation code</label><input ref={codeInput} id="copy-invite-code" readOnly value={current.token} spellCheck={false} autoComplete="off" />
        <label htmlFor="copy-invite-id">Invitation ID</label><input id="copy-invite-id" readOnly value={current.id} />
        <p>Expires <time dateTime={current.expiresAt}>{new Date(current.expiresAt).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' })}</time>.</p>
        <button type="button" className="button secondary" onClick={()=>disclosure.clear()}>Hide invitation details</button>
      </section>}
    </section>
    <form action={revoke} className="panel academic-form" onSubmit={event=>startSubmission(event,revoked,'revoke')} aria-labelledby="revoke-invitation">
      <h2 id="revoke-invitation">Revoke an invitation</h2>
      <p>Revoking an invitation stops it from being used. It does not remove a member who already joined.</p>
      <fieldset className="academic-fields" disabled={unavailable||revoked.kind==='unconfirmed'} aria-label="Invitation to revoke">
        <div><label htmlFor="revoke-id">Invitation ID</label><input id="revoke-id" name="inviteId" required maxLength={36} autoComplete="off" spellCheck={false} /></div>
        <label><input name="confirmed" type="checkbox" value="yes" required/> Confirm revoking this exact pending invitation</label>
      </fieldset>
      <button className="button secondary" disabled={unavailable||revoked.kind==='unconfirmed'} type="submit">{revoking ? 'Revoking…' : 'Revoke invitation'}</button>
      {revoked.message && <p role={revoked.kind === 'error' || revoked.kind==='unconfirmed' ? 'alert' : 'status'}>{revoked.message}</p>}
    </form>
  </div>;
}
