'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { maintenanceKindLabel, type MyMaintenanceTarget } from '../../../../lib/my-facility-maintenance-contracts';
import type { MaintenanceObservation } from '../../../../lib/my-facility-maintenance-observation';
import { confirmOwnMaintenanceChange, observeOwnMaintenanceReport, prepareOwnMaintenanceReport, selectOwnMaintenanceFacility,
  type MaintenanceDraft, type MaintenanceOutcome } from './actions';
import styles from './maintenance.module.css';

const subscribe=()=>()=>{};
const client=()=>true;
const server=()=>false;
const useHydration=()=>useSyncExternalStore(subscribe,client,server);

export function MaintenanceFacilitySelection({school}:{school:string}) {
  const ready=useHydration();
  const [pending,start]=useTransition();
  const [message,reply]=useState('');
  const busy=useRef(false);
  return <form aria-label="Select a known facility" onSubmit={(event)=>{
    event.preventDefault();
    if(!ready||busy.current)return;
    const data=new FormData(event.currentTarget);
    const get=(name:string)=>String(data.get(name)??'').trim().toLowerCase();
    const target={category:get('category'),facility:get('facility')};
    busy.current=true;
    start(async()=>{
      try { const result=await selectOwnMaintenanceFacility({school,target});
        if(result.kind==='ready') window.location.assign(result.url); else reply(result.message);
      } catch { reply('The facility selection could not be opened.'); }
      finally { busy.current=false; }
    });
  }}>
    <p>Use the exact references from the facility record or an authorized staff member. This does not browse the facility catalogue.</p>
    <fieldset disabled={!ready||pending}><legend>Category and facility</legend>
      <p><label>Category reference <input name="category" required maxLength={36}/></label></p>
      <p><label>Facility reference <input name="facility" required maxLength={36}/></label></p>
      <button type="submit" className="button">{pending?'Opening…':'Continue to this facility'}</button>
    </fieldset>
    {message&&<p className="alert" role="alert">{message}</p>}
  </form>;
}

export function MaintenanceReportConfirmation({school,selection,cancel,onEdit}:{school:string;selection:string;cancel:boolean;onEdit?:()=>void}) {
  const ready=useHydration();
  const [pending,start]=useTransition();
  const [checked,check]=useState(false);
  const [outcome,reply]=useState<MaintenanceOutcome|MaintenanceObservation>();
  const busy=useRef(false),used=useRef(false),observing=useRef(false),active=useRef(false),retired=useRef(false),generation=useRef(0);
  const expiry=useRef<ReturnType<typeof setTimeout>|null>(null),monotonicDeadline=useRef(0);
  const stopExpiry=()=>{if(expiry.current!==null){clearTimeout(expiry.current);expiry.current=null;}};
  const unknown={kind:'denied',message:'The recorded report is unconfirmed. Do not resend it.'} as const;
  useEffect(()=>{
    active.current=true;
    const retire=()=>{
      generation.current++;stopExpiry();
      if(used.current){retired.current=true;check(false);reply(cancel?
        {kind:'denied',message:'Check the current request before trying again.'}:unknown);}
    };
    const hidden=()=>{if(document.visibilityState!=='visible')retire();};
    const leave=()=>{active.current=false;retire();};
    const enter=()=>{retire();active.current=true;};
    document.addEventListener('visibilitychange',hidden);
    window.addEventListener('pagehide',leave);
    window.addEventListener('pageshow',enter);
    return ()=>{active.current=false;generation.current++;stopExpiry();
      document.removeEventListener('visibilitychange',hidden);
      window.removeEventListener('pagehide',leave);window.removeEventListener('pageshow',enter);};
  },[cancel]);
  const expired=outcome?.kind==='observed'&&
    (Date.now()>=outcome.deadline||performance.now()>=monotonicDeadline.current);
  // A render that observes expiry retires the evidence permanently, even if
  // the wall clock later rolls back before the timer has fired.
  if(expired){retired.current=true;generation.current++;stopExpiry();reply(unknown);}
  const mayObserve=!cancel&&!retired.current&&used.current&&!observing.current&&outcome?.kind==='error';
  const maySubmit=!retired.current&&!used.current&&!outcome;
  return <form onSubmit={(event)=>{
    event.preventDefault();
    if(!ready||!checked||busy.current||!active.current||document.visibilityState!=='visible'||retired.current)return;
    const observe=mayObserve;
    if(!observe&&!maySubmit)return;
    if(observe){if(observing.current)return;observing.current=true;}
    else {if(used.current)return;used.current=true;}
    busy.current=true;
    const attempt=++generation.current,started=performance.now();
    check(false);
    start(async()=>{
      let value:MaintenanceOutcome|MaintenanceObservation;
      try {value=await (observe?observeOwnMaintenanceReport:confirmOwnMaintenanceChange)({school,selection,confirmed:true});}
      catch {value=observe?unknown:cancel?
        {kind:'denied',message:'We could not verify cancellation. Check the current request before trying again.'}:
        {kind:'error',message:'We could not verify the result. Do not resend it. You can check the exact original report once without submitting a change.'};}
      finally{busy.current=false;}
      if(!active.current||retired.current||generation.current!==attempt||document.visibilityState!=='visible')return;
      if(value.kind==='observed'){
        const remaining=Math.floor(Math.min(60_000,value.remainingMs-Math.max(0,performance.now()-started),value.deadline-Date.now()));
        if(!Number.isFinite(remaining)||remaining<=0){retired.current=true;reply(unknown);return;}
        monotonicDeadline.current=performance.now()+remaining;
        expiry.current=setTimeout(()=>{if(generation.current===attempt){retired.current=true;generation.current++;reply(unknown);}},remaining);
      }
      reply(value);
    });
  }}>
    {(maySubmit||mayObserve)&&<fieldset disabled={!ready||pending}><legend>{mayObserve?'Check the original recorded report':'Confirm this exact change'}</legend>
      <label><input type="checkbox" checked={checked} onChange={(event)=>check(event.target.checked)}/>{' '}
        {mayObserve?'I want to check only the exact original report, without submitting another.':cancel?
          'I confirm cancelling this exact open request.':'I confirm this facility and the physical issue summary.'}</label>
      <p className={styles.actions}><button type="submit" className="button" disabled={!checked}>
        {pending?'Checking…':mayObserve?'Check recorded report':cancel?'Confirm cancellation':'Confirm report'}</button>
        {maySubmit&&onEdit&&<button type="button" className="button secondary" onClick={()=>{if(!used.current&&!retired.current)onEdit();}}>Edit report</button>}</p>
    </fieldset>}
    {pending&&<p role="status">{observing.current?'Checking the original report…':'Submitting the reviewed report…'}</p>}
    {outcome&&!expired&&<p role={outcome.kind==='saved'||outcome.kind==='observed'?'status':'alert'}
      className={outcome.kind==='saved'||outcome.kind==='observed'?'success':'alert'}>
      {outcome.message}{(outcome.kind==='saved'||outcome.kind==='observed')&&<> <a href={outcome.url}>View current request</a></>}
    </p>}
  </form>;
}
function CancellationConfirmation({school,selection,cancel,onEdit}:{school:string;selection:string;cancel:boolean;onEdit?:()=>void}) {
  const ready=useHydration();
  const [pending,start]=useTransition();
  const [checked,check]=useState(false);
  const [outcome,reply]=useState<MaintenanceOutcome>();
  const busy=useRef(false);
  return <form onSubmit={(event)=>{
    event.preventDefault();
    if(!ready||!checked||busy.current||(outcome&&outcome.kind!=='error'))return;
    busy.current=true;
    start(async()=>{
      try {reply(await confirmOwnMaintenanceChange({school,selection,confirmed:true}));}
      catch {reply(cancel?{kind:'denied',message:'We could not verify cancellation. Check the current request before trying again.'}
        :{kind:'error',message:'We could not verify the result. Do not resend the report.'});}
      finally {busy.current=false;}
    });
  }}>
    {(!outcome||outcome.kind==='error')&&<fieldset disabled={!ready||pending}><legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={checked} onChange={(event)=>check(event.target.checked)}/>{' '}
        {cancel?'I confirm cancelling this exact open request.':'I confirm this facility and the physical issue summary.'}</label>
      <p className={styles.actions}><button type="submit" className="button" disabled={!checked}>
        {pending?'Updating…':outcome?'Check current request':cancel?'Confirm cancellation':'Confirm report'}</button>
        {!outcome&&onEdit&&<button type="button" className="button secondary" onClick={onEdit}>Edit report</button>}</p>
    </fieldset>}
    {outcome&&<p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>
      {outcome.message}{outcome.kind==='saved'&&<> <a href={outcome.url}>View current request</a></>}
    </p>}
  </form>;
}
export function MaintenanceCancellation({school,selection}:{school:string;selection:string}) {
  return <CancellationConfirmation school={school} selection={selection} cancel/>;
}
export function MaintenanceReferences({category,facility}:MyMaintenanceTarget) {
  return <dl><dt>Category reference</dt><dd><code>{category}</code></dd><dt>Facility reference</dt><dd><code>{facility}</code></dd></dl>;
}
export function MaintenanceReport({school,selection}:{school:string;selection:string}) {
  const ready=useHydration();
  const [pending,start]=useTransition();
  const [kind,setKind]=useState('');
  const [summary,setSummary]=useState('');
  const [draft,reply]=useState<MaintenanceDraft>();
  const busy=useRef(false);
  const focus=useRef<HTMLHeadingElement>(null);
  const reviewing=draft?.kind==='ready';
  useEffect(()=>{if(reviewing)focus.current?.focus();},[reviewing]);
  if(draft?.kind==='ready') return <section aria-labelledby="maintenance-review">
    <h3 id="maintenance-review" ref={focus} tabIndex={-1}>Review physical issue</h3>
    <MaintenanceReferences {...draft.target}/>
    <dl><dt>Issue type</dt><dd>{maintenanceKindLabel[draft.issue as keyof typeof maintenanceKindLabel]}</dd><dt>Summary</dt><dd>{draft.summary}</dd></dl>
    <p>This records the issue for the school. It does not close the room, change any booking, or send a notification.</p>
    <MaintenanceReportConfirmation school={school} selection={draft.selection} cancel={false} onEdit={()=>reply(undefined)}/>
  </section>;
  return <form aria-label="Draft a physical issue" onSubmit={(event)=>{
    event.preventDefault();
    if(!ready||busy.current||draft?.kind==='denied')return;
    busy.current=true;
    start(async()=>{
      try {reply(await prepareOwnMaintenanceReport({school,selection,kind,summary}));}
      catch {reply({kind:'error',message:'We could not prepare a review. No report was submitted.'});}
      finally {busy.current=false;}
    });
  }}>
    <fieldset disabled={!ready||pending||draft?.kind==='denied'}><legend>Physical issue</legend>
      <p><label>Issue type <select value={kind} required onChange={(event)=>setKind(event.target.value)}>
        <option value="">Choose issue type</option>{Object.entries(maintenanceKindLabel).map(([value,label])=><option key={value} value={value}>{label}</option>)}
      </select></label></p>
      <p id="maintenance-summary-guide">Use one line about the physical issue only, up to 120 characters. Do not add names, contact details, health information, or attachments.</p>
      <p><label>Physical issue summary <input value={summary} required maxLength={120} aria-describedby="maintenance-summary-guide"
        onChange={(event)=>setSummary(event.target.value)}/></label></p>
      <button type="submit" className="button">{pending?'Preparing…':'Review report'}</button>
    </fieldset>
    {draft&&<p className="alert" role="alert">{draft.message}</p>}
  </form>;
}
