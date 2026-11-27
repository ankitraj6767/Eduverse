'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { maintenanceKindLabel, type MyMaintenanceTarget } from '../../../../lib/my-facility-maintenance-contracts';
import { confirmOwnMaintenanceChange, prepareOwnMaintenanceReport, selectOwnMaintenanceFacility,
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

function Confirmation({school,selection,cancel,onEdit}:{school:string;selection:string;cancel:boolean;onEdit?:()=>void}) {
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
        :{kind:'error',message:'We could not verify the result. Retry this same report review, not a duplicate.'});}
      finally {busy.current=false;}
    });
  }}>
    {(!outcome||outcome.kind==='error')&&<fieldset disabled={!ready||pending}><legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={checked} onChange={(event)=>check(event.target.checked)}/>{' '}
        {cancel?'I confirm cancelling this exact open request.':'I confirm this facility and the physical issue summary.'}</label>
      <p className={styles.actions}><button type="submit" className="button" disabled={!checked}>
        {pending?'Updating…':outcome?'Retry same report':cancel?'Confirm cancellation':'Confirm report'}</button>
        {!outcome&&onEdit&&<button type="button" className="button secondary" onClick={onEdit}>Edit report</button>}</p>
    </fieldset>}
    {outcome&&<p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>
      {outcome.message}{outcome.kind==='saved'&&<> <a href={outcome.url}>View current request</a></>}
    </p>}
  </form>;
}
export function MaintenanceCancellation({school,selection}:{school:string;selection:string}) {
  return <Confirmation school={school} selection={selection} cancel/>;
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
    <Confirmation school={school} selection={draft.selection} cancel={false} onEdit={()=>reply(undefined)}/>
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
