'use client';
import Link from 'next/link';
import {useActionState,useState} from 'react';
import {transportStaffPath,type TransportStop} from '../../../../lib/transport-staff-contracts';
import styles from '../homework/homework.module.css';
import {createRoute,publishTransportRoute,renameRoute,updateRouteStop,type RouteSave} from './actions';

const idle:RouteSave={kind:'idle'};
function Notice({state,url}:{state:RouteSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='success'?'status':'alert'}>{state.message}</p>}
    {state.kind==='stale'&&<p><a href={url}>Reload route to review latest values (discards unsaved edits)</a></p>}
  </>;
}
export function NewRouteForm({school}:{school:string}){
  const [state,submit,busy]=useActionState<RouteSave,FormData>((_prior,form)=>createRoute(school,form),idle);
  return <form action={submit} onReset={(event)=>event.preventDefault()} className={styles.form} aria-label="Create route draft">
    <fieldset className={styles.form} disabled={busy||state.kind==='success'||state.kind==='stale'}>
      <label>Route code<input name="code" maxLength={30} required spellCheck={false} autoComplete="off"/></label>
      <label>Route label<input name="label" maxLength={120} required/></label>
      <div><button className="button primary" type="submit">{busy?'Saving draft…':'Create private route draft'}</button></div>
    </fieldset>
    <Notice state={state} url={transportStaffPath(school)}/>
    {state.id&&<p><Link prefetch={false} href={transportStaffPath(school,state.id)}>Open route draft</Link></p>}
  </form>;
}
type Scope={school:string;route:string;revision:number};
type Item={kind:'rename';label:string}|{kind:'append'}|{kind:'edit';stop:TransportStop};
type Fields={label:string;pickup:string;dropOff:string};
export function DraftRouteEditor({school,route,revision,item}:Scope&{item:Item}){
  const [shown,setShown]=useState(false);
  const [draft,setDraft]=useState<(Fields&{revision:number})>();
  const [ignored,setIgnored]=useState<RouteSave>();
  const [state,submit,busy]=useActionState<RouteSave,FormData>(async(_prior,form)=>{
    const answer=item.kind==='rename'?await renameRoute(school,route,form):
      await updateRouteStop(school,route,item.kind==='edit'?item.stop.id:undefined,form);
    if(answer.kind==='success')setDraft(undefined);
    return answer;
  },idle);
  const initial={
    label:item.kind==='edit'?item.stop.label:item.kind==='rename'?item.label:'',
    pickup:item.kind==='edit'?item.stop.pickup??'':'',
    dropOff:item.kind==='edit'?item.stop.dropOff??'':'',
  };
  const fields=draft??initial;
  const changed=!!draft&&(draft.label!==initial.label||draft.pickup!==initial.pickup||draft.dropOff!==initial.dropOff);
  const outdated=!!draft&&draft.revision!==revision;
  const feedback=ignored===state?idle:state;
  const locked=busy||outdated||feedback.kind==='stale';
  const set=(field:keyof Fields,value:string)=>{
    if(feedback.kind==='success'||feedback.kind==='error')setIgnored(state);
    setDraft((old)=>({...old??{...initial,revision},[field]:value}));
  };
  const title=item.kind==='rename'?'Rename route draft':item.kind==='append'?'Append route stop':'Edit stop '+item.stop.position;
  const editor=<form className={styles.form} action={submit} onReset={(event)=>event.preventDefault()} aria-label={title}>
    <input type="hidden" name="expectedRevision" value={draft?.revision??revision}/>
    <label>{item.kind==='rename'?'New route label':item.kind==='edit'?'Saved stop label':'Stop label'}
      <input name="label" value={fields.label} maxLength={120} readOnly={locked} required onChange={(event)=>set('label',event.target.value)}/>
    </label>
    {item.kind!=='rename'&&<>
      <p className="hint">Enter at least one time as shown on the school’s local clock. These are planned times, not live tracking.</p>
      <label>{item.kind==='edit'?'Saved pickup time (school local)':'Pickup time (school local)'}
        <input name="pickup" type="time" step={60} value={fields.pickup} readOnly={locked} onChange={(event)=>set('pickup',event.target.value)}/>
      </label>
      <label>{item.kind==='edit'?'Saved drop-off time (school local)':'Drop-off time (school local)'}
        <input name="dropOff" type="time" step={60} value={fields.dropOff} readOnly={locked} onChange={(event)=>set('dropOff',event.target.value)}/>
      </label>
    </>}
    <div><button className="button secondary" type="submit" disabled={!changed||locked}>{busy?'Saving…':
      item.kind==='rename'?'Save route label':item.kind==='append'?'Append stop':'Save stop '+item.stop.position}</button></div>
    {outdated&&feedback.kind!=='stale'&&<Notice state={{kind:'stale',message:'The route changed while you were editing. Unsaved fields are still here.'}}
      url={transportStaffPath(school,route)}/>}
    <Notice state={feedback} url={transportStaffPath(school,route)}/>
  </form>;
  return item.kind==='append'?editor:<details className="attendance-roster" onToggle={(event)=>setShown(event.currentTarget.open)}>
    <summary>{title}</summary>{shown&&editor}
  </details>;
}
export function RoutePublicationForm({school,route,revision,target,code,label,stopCount}:Scope&{
  target:'PUBLISHED'|'ARCHIVED';code:string;label:string;stopCount:number;
}){
  const [confirmed,setConfirmed]=useState(false);
  const [state,submit,busy]=useActionState<RouteSave,FormData>((_prior,form)=>publishTransportRoute(school,route,form),idle);
  const publish=target==='PUBLISHED';
  return <form action={submit} className={styles.form} aria-label={publish?'Review route publication':'Review route archival'}>
    <p><strong>Exact route:</strong> {label} ({code}) · {stopCount} {stopCount===1?'stop':'stops'}</p>
    <p>{publish?'Publishing freezes this route’s name, stop order and planned times.':
      'Archiving is permanent and is blocked while learners are assigned or trips are still open. This action does not remove assignments or close trips.'}</p>
    <fieldset className={styles.form} disabled={busy||state.kind==='success'||state.kind==='stale'}>
      <input type="hidden" name="expectedRevision" value={revision}/>
      <input type="hidden" name="state" value={target}/>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={confirmed}
        onChange={(event)=>setConfirmed(event.target.checked)}/>
        {publish?'I reviewed this exact route, ordered stops, and school-local times. Publish it.':'I reviewed this exact route. Archive it permanently.'}</label>
      <div><button className="button secondary" type="submit" disabled={!confirmed}>{busy?'Applying…':publish?'Publish route':'Archive route permanently'}</button></div>
    </fieldset>
    <Notice state={state} url={transportStaffPath(school,route)}/>
  </form>;
}
