'use client';

import {useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {prepareOwnerRotation,confirmOwnerRotation,checkOwnerRotation} from './actions';
import type {OwnerRotationReceipt,OwnerRotationRecovery} from '../../../../../lib/reviewed-owner-rotation-contracts';
import styles from '../../platform.module.css';

type Ready=Extract<Awaited<ReturnType<typeof prepareOwnerRotation>>,{kind:'ready'}>;
type Status={kind:'recorded';receipt:OwnerRotationReceipt}|{kind:'uncertain'|'unavailable'|'stale'};
const subscribe=()=>()=>{};
const hydratedSnapshot=()=>true;
const serverSnapshot=()=>false;
const field=(f:FormData,k:string)=>typeof f.get(k)==='string'?String(f.get(k)):'';
export function ReviewedOwnerRotationForm(){
  const hydrated=useSyncExternalStore(subscribe,hydratedSnapshot,serverSnapshot);
  const [review,setReview]=useState<Ready>();
  const [scope,setScope]=useState<OwnerRotationRecovery>();
  const [status,setStatus]=useState<Status>();
  const [code,setCode]=useState<string>();
  const [revealed,setRevealed]=useState(false);
  const [confirmed,setConfirmed]=useState(false);
  const [busy,setBusy]=useState(false);
  const running=useRef(false),generation=useRef(0),codeNode=useRef<HTMLElement>(null);
  function discardCode(){
    // Erase the visible node synchronously before a pagehide/BFCache snapshot;
    // React state is also cleared, and late responses cannot repopulate it.
    if(codeNode.current)codeNode.current.textContent='';
    setCode(undefined);setRevealed(false);
  }
  useEffect(()=>{
    const clear=()=>{
      discardCode();
      if(running.current){generation.current++;running.current=false;setBusy(false);setStatus({kind:'uncertain'});setReview(undefined);}
    };
    const visibility=()=>{if(document.visibilityState==='hidden')clear();};
    const restored=(event:PageTransitionEvent)=>{if(event.persisted)clear();};
    document.addEventListener('visibilitychange',visibility);
    window.addEventListener('pagehide',clear);window.addEventListener('pageshow',restored);
    return ()=>{generation.current++;document.removeEventListener('visibilitychange',visibility);
      window.removeEventListener('pagehide',clear);window.removeEventListener('pageshow',restored);};
  },[]);
  async function prepare(form:FormData){
    if(running.current)return;running.current=true;setBusy(true);discardCode();setStatus(undefined);setScope(undefined);setConfirmed(false);
    const turn=++generation.current;
    try{
      const result=await prepareOwnerRotation({school:field(form,'school'),prior:field(form,'prior'),email:field(form,'email')});
      if(turn!==generation.current)return;
      if(result.kind==='ready'){setReview(result);setScope(result.scope);}
      else setStatus({kind:'unavailable'});
    }catch{if(turn===generation.current)setStatus({kind:'unavailable'});}
    finally{if(turn===generation.current){running.current=false;setBusy(false);}}
  }
  async function confirm(){
    if(running.current||!review||!confirmed)return;
    running.current=true;setBusy(true);const turn=++generation.current;discardCode();setConfirmed(false);
    const selection=review.selection;setReview(undefined);
    try{
      const result=await confirmOwnerRotation({selection,confirmed:true});
      if(turn!==generation.current)return;
      if(result.kind==='issued'){
        setStatus({kind:'recorded',receipt:result.receipt});
        if(document.visibilityState==='visible')setCode(result.code);
      }else setStatus(result);
    }catch{if(turn===generation.current)setStatus({kind:'uncertain'});}
    finally{if(turn===generation.current){running.current=false;setBusy(false);}}
  }
  async function recover(exact:OwnerRotationRecovery){
    if(running.current)return;running.current=true;setBusy(true);discardCode();setReview(undefined);setConfirmed(false);
    setScope(exact);const turn=++generation.current;
    try{
      const result=await checkOwnerRotation(exact);
      if(turn!==generation.current)return;
      // Read-only recovery cannot return a plaintext secret.
      setStatus(result.kind==='recorded'?result:{kind:'uncertain'});
    }catch{if(turn===generation.current)setStatus({kind:'uncertain'});}
    finally{if(turn===generation.current){running.current=false;setBusy(false);}}
  }
  function reset(){if(running.current)return;discardCode();setScope(undefined);setReview(undefined);setStatus(undefined);setConfirmed(false);}
  return <>
    {review?<section className={'panel '+styles.panel} aria-label="Reviewed replacement">
      <h2>Review before creating a replacement code</h2>
      <dl><dt>Exact school ID</dt><dd>{review.scope.school}</dd><dt>Exact prior invitation ID</dt><dd>{review.scope.prior}</dd>
        <dt>Prior state</dt><dd>{review.review.state}</dd><dt>Prior expiry</dt><dd><time dateTime={review.review.expiresAt}>{review.review.expiresAt}</time></dd>
        <dt>New verified owner email</dt><dd>{review.email}</dd><dt>Operation ID for read-only recovery</dt><dd>{review.scope.operation}</dd></dl>
      <p>Only this invitation will be invalidated. The code will be returned once if the operation and readback are confirmed. No email will be sent.</p>
      <label className="role-checkbox"><input type="checkbox" checked={confirmed} onChange={event=>setConfirmed(event.target.checked)} disabled={busy}/>
        I confirm the exact prior invitation and new recipient. Create one replacement.</label>
      <div className={styles.actions}><button type="button" className="button" disabled={busy||!confirmed} onClick={()=>void confirm()}>Confirm one rotation</button>
        <button type="button" className="button secondary" disabled={busy} onClick={reset}>Cancel review</button></div>
    </section>:!scope&&!status&&!busy?<form className={'panel '+styles.panel} aria-label="Review known owner invitation" method="post" onSubmit={event=>{
      event.preventDefault();void prepare(new FormData(event.currentTarget));}}>
      <h2>Enter exact known invitation</h2>
      <fieldset className={styles.fields} disabled={!hydrated||busy}><div><label htmlFor="reviewed-owner-school">School ID</label>
        <input id="reviewed-owner-school" name="school" required maxLength={36} autoComplete="off" autoCapitalize="none" spellCheck={false}/></div>
        <div><label htmlFor="reviewed-owner-prior">Prior invitation ID</label>
        <input id="reviewed-owner-prior" name="prior" required maxLength={36} autoComplete="off" autoCapitalize="none" spellCheck={false}/></div>
        <div><label htmlFor="reviewed-owner-recipient">New verified owner email</label>
        <input id="reviewed-owner-recipient" name="email" type="email" required maxLength={254} autoComplete="off" spellCheck={false}/></div></fieldset>
      <button type="submit" className="button" disabled={!hydrated||busy}>Review exact invitation</button>
    </form>:null}
    {busy&&<p role="status">Checking exact operation. No automatic retry.</p>}
    {!review&&scope&&<section className={'panel '+styles.panel} aria-label="Recorded or uncertain operation">
      <h2>Exact operation details</h2><dl><dt>School ID</dt><dd>{scope.school}</dd><dt>Prior invitation ID</dt><dd>{scope.prior}</dd>
        <dt>Operation ID</dt><dd>{scope.operation}</dd></dl>
      {status?.kind==='recorded'?<>
        <p className="success" role="status">The exact rotation was recorded. The replacement invitation is currently {status.receipt.replacementState.toLowerCase()}.</p>
        <dl><dt>Replacement invitation ID</dt><dd>{status.receipt.replacementInvitationId}</dd>
          <dt>Replacement expires</dt><dd><time dateTime={status.receipt.expiresAt}>{status.receipt.expiresAt}</time></dd></dl>
        <p>This does not prove onboarding is complete or that a code is still usable. No email was sent.</p>
        {code?revealed?<div><p>Private replacement code:</p><code ref={codeNode}>{code}</code>
          <button type="button" className="button secondary" onClick={discardCode}>Hide permanently</button></div>:
          <button type="button" className="button secondary" onClick={()=>setRevealed(true)}>Reveal replacement code once</button>:
          <p role="status">The code is not available on this screen. Read-only recovery never reveals plaintext.</p>}
      </>:status&&<p className="alert" role="alert">The operation is not confirmed here. Do not retry it. Check its recorded status without creating another code.</p>}
      <div className={styles.actions}><button type="button" className="button secondary" disabled={busy} onClick={()=>void recover(scope)}>Check exact recorded status</button>
        {!code&&<button type="button" className="button secondary" disabled={busy} onClick={reset}>Start a separate review</button>}</div>
    </section>}
    {!scope&&!review&&status&&<section className="panel"><p className="alert" role="alert">The exact review or receipt is unavailable. No rotation is confirmed.</p>
      <button type="button" className="button secondary" disabled={busy} onClick={reset}>Return to selection</button></section>}
    {!review&&!scope&&!busy&&<form className={'panel '+styles.panel} aria-label="Check earlier rotation without creating a code" method="post" onSubmit={event=>{
      event.preventDefault();const f=new FormData(event.currentTarget);void recover({school:field(f,'school'),prior:field(f,'prior'),operation:field(f,'operation')});}}>
      <h2>Check a known earlier operation</h2><p>Only redacted recorded status can be recovered. This never issues a code.</p>
      <fieldset className={styles.fields} disabled={!hydrated||busy}>{(['school','prior','operation'] as const).map(name=><div key={name}>
        <label htmlFor={'recovery-'+name}>{name==='school'?'School ID':name==='prior'?'Prior invitation ID':'Operation ID'}</label>
        <input id={'recovery-'+name} name={name} required maxLength={36} autoComplete="off" autoCapitalize="none" spellCheck={false}/></div>)}</fieldset>
      <button type="submit" className="button secondary" disabled={!hydrated||busy}>Check recorded status only</button>
    </form>}
  </>;
}
