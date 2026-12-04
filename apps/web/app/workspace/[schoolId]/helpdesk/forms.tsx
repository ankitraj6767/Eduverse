'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {HELPDESK_LABELS,helpdeskRevision,staffHelpdeskId,staffHelpdeskPath,staffHelpdeskResolution,type HelpdeskOperation,
  type StaffHelpdeskCategory} from '../../../../lib/staff-helpdesk-contracts';
import styles from '../homework/homework.module.css';
import {createReviewedCategory,performReviewedHelpdeskAction,saveReviewedCategory,type HelpdeskSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const idle:HelpdeskSave={kind:'idle'};
const stopped=(state:HelpdeskSave)=>state.kind==='saved'||state.kind==='stale';
function Result({state,url}:{state:HelpdeskSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {state.receipt&&<p><strong>Receipt:</strong> {HELPDESK_LABELS[state.receipt.state]} · Revision {state.receipt.revision} · Assigned to your account.</p>}
    {state.claimCheck&&<p><a href={state.claimCheck}>Check the current assignment for this claim</a></p>}
    {state.resolutionCheck&&<p><a href={state.resolutionCheck}>Check whether this resolution was recorded</a></p>}
    {stopped(state)&&<p><a href={url}>{state.kind==='stale'?'Reload exact helpdesk work':'Refresh helpdesk work'}</a></p>}
  </>;
}
export function CategoryForm({school,row,after}:{school:string;row?:StaffHelpdeskCategory;after?:string}){
  // Review depends on React state: don't accept input before its handlers can retain it.
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [reviewed,setReviewed]=useState(false);
  const [state,submit,busy]=useActionState<HelpdeskSave,FormData>((_state,data)=>row?
    saveReviewedCategory(school,row.id,after,data):createReviewedCategory(school,data),idle);
  return <form className={styles.form} action={submit} aria-label={row?'Edit category '+row.code:'Create helpdesk category'}>
    <fieldset className={styles.form} disabled={!ready||busy||stopped(state)} onChange={event=>{
      const node=event.target;
      if(!(node instanceof HTMLInputElement)||node.name!=='confirmed')setReviewed(false);
    }}>
      {row?<><p>Permanent code: {row.code}.</p><input type="hidden" name="expectedRevision" value={row.revision}/></>:
        <label>Category code<input name="code" required maxLength={32} autoComplete="off"/></label>}
      <label>Category label<input name="label" required maxLength={120} defaultValue={row?.label}/></label>
      {row?<label>Category availability<select name="enabled" defaultValue={row.enabled?'enabled':'disabled'}>
        <option value="enabled">Enabled for new tickets</option><option value="disabled">Disabled for new tickets</option>
      </select></label>:<p>The category starts enabled. The code is stored in uppercase and cannot be changed.</p>}
      {row&&<p>Changing or disabling this category does not modify tickets already opened.</p>}
      <label className="role-checkbox"><input name="confirmed" type="checkbox" required value="yes" checked={reviewed}
        onChange={event=>setReviewed(event.target.checked)}/> I reviewed this exact category and its changes.</label>
      <button className="button primary" type="submit" disabled={!reviewed}>{busy?'Checking…':row?'Save reviewed category':'Create reviewed category'}</button>
    </fieldset>
    <Result state={state} url={staffHelpdeskPath(school,'categories',undefined,{after})}/>
  </form>;
}
type TicketActionProps={school:string;guided?:{id:string;operation:HelpdeskOperation;revision:number}};
export function HelpdeskActionForm(props:TicketActionProps){
  const {school,guided}=props;
  const scope=guided?JSON.stringify([school,guided.id,guided.operation,guided.revision]):school;
  return <ScopedHelpdeskActionForm key={scope} {...props}/>;
}
function ScopedHelpdeskActionForm({school,guided}:TicketActionProps){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [operation,setOperation]=useState<HelpdeskOperation>('claim');
  const [ticket,setTicket]=useState('');
  const [revision,setRevision]=useState('');
  const [note,setNote]=useState('');
  const [checked,setChecked]=useState(false);
  const [state,submit,busy]=useActionState<HelpdeskSave,FormData>(async(previous,data)=>{
    // A queued submit can execute after the reviewed form has already settled.
    // Keep its exact confirmation or manual-recheck outcome without sending again.
    if(stopped(previous))return previous;
    try {
      const result=await performReviewedHelpdeskAction(school,guided??null,data);
      if(result.kind==='saved')setNote('');
      return result;
    } catch (cause) {
      // A lost browser action response has no trustworthy receipt. Only a
      // guided form already owns a selected exact read route. Preserve
      // framework navigation/authorization errors and manage-only behavior.
      if (guided && (cause instanceof TypeError ||
          cause instanceof DOMException && ['AbortError','TimeoutError'].includes(cause.name))) {
        return {kind:'stale',message:'We couldn’t confirm the change. Reopen this exact ticket to check its current state. Nothing was retried.'};
      }
      throw cause;
    }
  },idle);
  const action=guided?.operation??operation;
  const resolve=action==='resolution';
  const valid=(!!guided||staffHelpdeskId.safeParse(ticket).success&&helpdeskRevision.safeParse(revision).success)&&
    (!resolve||staffHelpdeskResolution.safeParse(note).success);
  const title=resolve?'Resolve reviewed ticket':'Claim reviewed ticket';
  const url=guided?staffHelpdeskPath(school,'queue',guided.id):staffHelpdeskPath(school);
  return <form className={styles.form} action={submit} aria-label={guided?title:'Act on a known ticket without reading its details'}>
    <fieldset className={styles.form} disabled={(!guided&&!ready)||busy||stopped(state)}>
      {guided?<p><strong>Reviewed revision:</strong> {guided.revision}.</p>:<>
        <label>Known ticket ID<input name="ticketId" required maxLength={36} autoComplete="off" value={ticket}
          onChange={event=>{setTicket(event.target.value);setChecked(false);}}/></label>
        <label>Known revision<input name="expectedRevision" required inputMode="numeric" maxLength={16} value={revision}
          onChange={event=>{setRevision(event.target.value);setChecked(false);}}/></label>
        <label>Ticket action<select name="operation" value={operation} onChange={event=>{
          setOperation(event.target.value==='resolution'?'resolution':'claim');setNote('');setChecked(false);
        }}><option value="claim">Claim for myself</option><option value="resolution">Resolve my assigned ticket</option></select></label>
      </>}
      {resolve?<><label>In-app resolution note<textarea name="resolution" maxLength={2400} required value={note}
        onChange={event=>{setNote(event.target.value);setChecked(false);}}/></label>
        <p>The ticket creator and staff with queue-read access may see this note. Do not include passwords or personal records.</p>
      </>:<p>Claiming an open ticket assigns it to your account only.</p>}
      {!guided&&valid&&<p><strong>Review:</strong> {resolve?'Resolve':'Claim'} ticket {ticket.toLowerCase()} at revision {revision}.</p>}
      <label className="role-checkbox"><input name="confirmed" value="yes" type="checkbox" checked={checked} required
        onChange={event=>setChecked(event.target.checked)}/> I confirm this exact ticket, revision, and action.</label>
      <button className="button primary" type="submit" disabled={!valid||!checked}>{busy?'Checking…':title}</button>
    </fieldset>
    <Result state={state} url={url}/>
  </form>;
}
