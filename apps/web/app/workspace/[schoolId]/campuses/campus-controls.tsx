'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {campusCreateInput,campusLabelInput,canRetireCampus,type CampusRow} from '../../../../lib/campus-directory-contracts';
import styles from '../homework/homework.module.css';
import {saveReviewedCampus,checkReviewedCampusCreation,type CampusResult} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
type Intent='create'|'rename'|'retire';

export function ReviewedCampusEditor({schoolName,returnPath,ticket,prior}:{schoolName:string;returnPath:string;ticket:string;prior?:CampusRow}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [code,setCode]=useState('');
  const [label,setLabel]=useState(prior?.label??'');
  const [intent,setIntent]=useState<Intent>();
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<CampusResult,FormData>(async(previous,form)=>{
    if(form.has('observe')){
      if(form.getAll('observe').length!==1||form.get('observe')!=='yes'||previous.kind!=='uncertain'||!previous.observationTicket)return previous;
      try{return await checkReviewedCampusCreation(previous.observationTicket);}
      catch{return {kind:'uncertain',message:'The exact initial campus could not be confirmed. Do not resend.'};}
    }
    // A locked attempt can only use the separate read-only observation, never submit another create.
    if(['saved','stale','uncertain','observed'].includes(previous.kind))return previous;
    if(!intent)return {kind:'invalid',message:'Choose an operation to review.'};
    setChecked(false);
    try{return await saveReviewedCampus(intent,ticket,form);}
    catch{return {kind:'uncertain',message:'The result could not be confirmed. Do not resubmit blindly. Check the exact directory state or ask an authorized directory reader.'};}
  },{kind:'idle'});
  const creation=campusCreateInput.safeParse({code,label});
  const proposed=campusLabelInput.safeParse(label);
  const reviewAllowed=prior?proposed.success&&(canRetireCampus(prior)||proposed.data===prior.label):creation.success;
  const locked=['saved','stale','uncertain','observed'].includes(result.kind);
  const action=intent==='retire'?'Retire reviewed campus':intent==='rename'?'Save reviewed campus label':'Create reviewed campus';
  const reviewStart=(change:Intent)=>{setChecked(false);setIntent(change);};
  return <>
    {!intent&&<fieldset className={styles.form} disabled={!ready||busy||locked}>
      <legend>{prior?'Edit this campus label':'Prepare a new campus entry'}</legend>
      {!prior&&<label>Campus code<input spellCheck={false} autoComplete="off" value={code} maxLength={128}
        onChange={event=>setCode(event.target.value)}/></label>}
      <label>Campus label<input spellCheck={false} autoComplete="off" value={label} maxLength={256} onChange={event=>setLabel(event.target.value)}/></label>
      {!prior&&<p>Use up to 32 letters, digits, hyphens or underscores for the code, starting with a letter or digit. The code is stored in uppercase and never changes.</p>}
      <p>Use a neutral site name of up to 100 characters. Do not include personal details or an address.</p>
      {prior&&!canRetireCampus(prior)&&<p>This entry has reached its revision limit. Its existing label can be checked but the entry cannot be changed.</p>}
      <button type="button" className="button primary" disabled={!reviewAllowed}
        onClick={()=>reviewStart(prior?'rename':'create')}>{prior?'Review campus label':'Review new campus'}</button>
      {prior&&canRetireCampus(prior)&&<button type="button" className="button secondary"
        onClick={()=>reviewStart('retire')}>Review campus retirement</button>}
    </fieldset>}
    {intent&&<form action={submit} className={styles.form} aria-label={action}>
      <fieldset className={styles.form} disabled={!ready||busy||locked}>
        <legend>Confirm exact campus review</legend>
        {intent==='create'&&creation.success&&<>
          <input name="code" type="hidden" value={creation.data.code}/>
          <input name="label" type="hidden" value={creation.data.label}/>
          <p>School: <strong>{schoolName}</strong>. Create campus <strong>{creation.data.code}</strong> with label <strong>{creation.data.label}</strong>.</p>
          <p>The campus code cannot be edited or reused.</p>
        </>}
        {prior&&<>
          <p>School: <strong>{schoolName}</strong>. Campus <strong>{prior.code}</strong>, <strong>{prior.label}</strong>. Active, revision {prior.revision}.</p>
          {intent==='retire'?<p><strong>Retirement cannot be undone.</strong> This record stays in the directory as retired and its code remains reserved. This does not change school access, student placement, transport or other records.</p>:
            proposed.success&&<>
              <input name="label" type="hidden" value={proposed.data}/>
              <p>Reviewed label: <strong>{proposed.data}</strong>.</p>
              {proposed.data===prior.label&&<p>The label is unchanged. The current entry and revision will be checked without changing the label.</p>}
            </>}
        </>}
        <label className="role-checkbox"><input type="checkbox" name="confirm" value="yes" required checked={checked}
          onChange={event=>setChecked(event.target.checked)}/> I confirm this exact campus operation for this school.</label>
        <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':action}</button>
        <button type="button" className="button secondary" onClick={()=>{setChecked(false);setIntent(undefined);}}>Back to options</button>
      </fieldset>
      {result.message&&<p role={result.kind==='saved'||result.kind==='observed'?'status':'alert'}>{result.message}</p>}
      {result.receipt&&<p>Campus reference: <code>{result.receipt.id}</code> · Revision {result.receipt.revision}.</p>}
      {result.createdCampusPath&&<p><a href={result.createdCampusPath}>Open created campus</a></p>}
      {result.observedCampus&&<p>Observed campus reference: <code>{result.observedCampus.id}</code> · Revision {result.observedCampus.revision}.</p>}
      {result.observedCampusPath&&<p><a href={result.observedCampusPath}>Open observed campus</a></p>}
      {locked&&<p><a href={returnPath}>Reload {prior?'this campus':'the campus directory workspace'}</a></p>}
    </form>}
    {intent==='create'&&result.kind==='uncertain'&&result.observationTicket&&<form action={submit} className={styles.form} aria-label="Read-only check of uncertain campus creation">
      <p>Check only the exact reviewed code and label. This does not send another create request.</p>
      <button className="button secondary" type="submit" name="observe" value="yes" disabled={!ready||busy}>{busy?'Checking…':'Check exact initial campus without creating'}</button>
    </form>}
  </>;
}
