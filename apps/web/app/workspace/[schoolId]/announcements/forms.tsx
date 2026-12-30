'use client';
import Link from 'next/link';
import {useActionState,useId,useState,useSyncExternalStore} from 'react';
import {scopedAnnouncementPath,type AnnouncementScope,type StaffAnnouncement} from '../../../../lib/staff-announcement-contracts';
import styles from '../homework/homework.module.css';
import {makeAnnouncementDraft,reviewAnnouncementPublication,reviseAnnouncementDraft,type AnnouncementSave} from './actions';

const idle:AnnouncementSave={kind:'idle'};
const subscribe=()=>()=>{};
const hydrated=()=>true;
const server=()=>false;
const titleLimit='Maximum 160 characters.';
const bodyLimit='Maximum 8,000 characters. Use plain text.';
function Result({state,url,reloadLabel='Reload current announcement (discards unsaved text)'}:{
  state:AnnouncementSave;url:string;reloadLabel?:string;
}){
  return <>
    {state.message&&<p role={state.kind==='success'?'status':'alert'}>{state.message}</p>}
    {state.kind==='stale'&&<p><a href={url}>{reloadLabel}</a></p>}
  </>;
}
export function AnnouncementDraft({scope,audience,listAfter}:{scope:AnnouncementScope;audience:string;listAfter?:string}){
  const hintId=useId();
  const [state,send,busy]=useActionState<AnnouncementSave,FormData>((_prior,form)=>makeAnnouncementDraft(scope,form),idle);
  return <form action={send} onReset={(e)=>e.preventDefault()} className={styles.form} aria-label="Create announcement draft">
    <p><strong>Exact audience:</strong> {audience}</p>
    <p className="hint">Do not include private learner information. Drafts do not send emails, SMS or push notifications.</p>
    <fieldset className={styles.form} disabled={busy||state.kind==='stale'||state.kind==='success'}>
      <label>Announcement title<input name="title" maxLength={160} required aria-describedby={hintId+'-title'}/></label>
      <p className="hint" id={hintId+'-title'}>{titleLimit}</p>
      <label>Announcement text<textarea name="body" maxLength={8000} required aria-describedby={hintId+'-body'}/></label>
      <p className="hint" id={hintId+'-body'}>{bodyLimit}</p>
      <div><button type="submit" className="button primary">{busy?'Saving draft…':'Save private announcement draft'}</button></div>
    </fieldset>
    <Result state={state} url={scopedAnnouncementPath(scope,undefined,listAfter)}
      reloadLabel="Reload this announcement list (discards unsaved text)"/>
    {state.id&&<p><Link prefetch={false} href={scopedAnnouncementPath(scope,state.id,listAfter)}>Open created announcement draft</Link></p>}
  </form>;
}
export function EditAnnouncementDraft({scope,announcement,editUrl,savedUrl}:{
  scope:AnnouncementScope;announcement:StaffAnnouncement;editUrl:string;savedUrl:string;
}){
  const hintId=useId();
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [draft,setDraft]=useState<{title:string;body:string;revision:number}>();
  const [state,send,busy]=useActionState<AnnouncementSave,FormData>(async(_prior,form)=>{
    const result=await reviseAnnouncementDraft(scope,announcement.id,form);
    if(result.kind==='success')setDraft(undefined);
    return result;
  },idle);
  const display=draft??announcement;
  const old=draft&&draft.revision!==announcement.revision;
  // Do not accept edits before the client can track changes and warn when leaving the saved revision.
  const locked=!ready||busy||old||state.kind==='stale';
  const changed=!!draft&&(display.title!==announcement.title||display.body!==announcement.body);
  const edit=(field:'title'|'body',value:string)=>setDraft((previous)=>({...previous??{
    title:announcement.title,body:announcement.body,revision:announcement.revision,
  },[field]:value}));
  return <form action={send} onReset={(e)=>e.preventDefault()} className={styles.form} aria-label="Edit announcement draft">
      <p className="hint">The audience cannot be changed here. Publication can only be reviewed from the saved draft.</p>
      <input type="hidden" name="expectedRevision" value={display.revision}/>
      <label>Draft title<input name="title" maxLength={160} value={display.title} required readOnly={!!locked}
        aria-describedby={hintId+'-title'} onChange={(e)=>edit('title',e.target.value)}/></label>
      <p className="hint" id={hintId+'-title'}>{titleLimit}</p>
      <label>Draft text<textarea name="body" maxLength={8000} value={display.body} required readOnly={!!locked}
        aria-describedby={hintId+'-body'} onChange={(e)=>edit('body',e.target.value)}/></label>
      <p className="hint" id={hintId+'-body'}>{bodyLimit}</p>
      <div><button type="submit" className="button secondary" disabled={!changed||!!locked}>{busy?'Saving…':'Save announcement text'}</button></div>
      {old&&state.kind!=='stale'&&<Result state={{kind:'stale',message:'The exact draft changed while you were editing. Copy your unsaved text.'}} url={editUrl}/>}
      <Result state={state} url={editUrl}/>
      {busy?<p role="status">Wait for this save to finish before reviewing publication.</p>:
        <p><a className="text-link" href={savedUrl}>{changed?'Review saved draft (discards unsaved text)':'Review saved draft'}</a></p>}
    </form>;
}
export function AnnouncePublication({scope,item,audience,target,reloadUrl}:{
  scope:AnnouncementScope;item:StaffAnnouncement;audience:string;target:'PUBLISHED'|'WITHDRAWN';reloadUrl:string;
}){
  const [confirmed,setConfirmed]=useState(false);
  const [state,send,busy]=useActionState<AnnouncementSave,FormData>((_prior,form)=>reviewAnnouncementPublication(scope,item.id,form),idle);
  const publish=target==='PUBLISHED';
  return <form action={send} className={styles.form} aria-label={publish?'Review announcement publication':'Review announcement withdrawal'}>
    <p><strong>Exact audience:</strong> {audience}</p>
    <p>{publish?'This publishes the reviewed text inside Eduverse only. It does not send email, SMS, or push notifications.':
      'This permanently removes the announcement from this in-app audience. It does not send a withdrawal message.'}</p>
    <fieldset className={styles.form} disabled={busy||state.kind==='stale'||state.kind==='success'}>
      <input type="hidden" name="state" value={target}/><input type="hidden" name="expectedRevision" value={item.revision}/>
      <label className="role-checkbox"><input type="checkbox" name="confirm" value="yes" required checked={confirmed}
        onChange={(e)=>setConfirmed(e.target.checked)}/> {publish?'I reviewed this exact announcement and audience. Publish it in Eduverse.':
        'I reviewed this exact announcement and audience. Withdraw it permanently.'}</label>
      <div><button className="button secondary" type="submit" disabled={!confirmed}>{busy?'Applying…':publish?'Publish in Eduverse':'Withdraw announcement'}</button></div>
    </fieldset>
    <Result state={state} url={reloadUrl} reloadLabel="Check this announcement again"/>
  </form>;
}
