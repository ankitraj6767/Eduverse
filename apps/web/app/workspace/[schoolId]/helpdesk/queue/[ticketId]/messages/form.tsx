'use client';
import {useActionState,useState} from 'react';
import {staffNotePath,type StaffNoteScope} from '../../../../../../../lib/staff-helpdesk-messages-contracts';
import styles from '../../../../homework/homework.module.css';
import {reviewStaffHelpdeskNote,sendReviewedStaffHelpdeskNote,type StaffNoteReview,type StaffNoteSend} from './actions';

export function StaffFollowUpForm({scope}:{scope:StaffNoteScope}){
  const [ready,prepare,preparing]=useActionState<StaffNoteReview,FormData>((_prior,data)=>reviewStaffHelpdeskNote(scope,data),{kind:'idle'});
  const [checked,setChecked]=useState(false);
  const [sent,send,sending]=useActionState<StaffNoteSend,FormData>(async(_prior,data)=>{
    const result=await sendReviewedStaffHelpdeskNote(scope,data);setChecked(false);return result;
  },{kind:'idle'});
  const url=staffNotePath(scope);
  return <>
    {ready.kind!=='review'?<form className={styles.form} action={prepare} aria-label="Prepare private follow-up note">
      <fieldset className={styles.form} disabled={preparing}>
        <label>Private follow-up note<textarea name="body" required maxLength={2400}/></label>
        <p>The ticket creator and authorized queue readers can see this note. Do not include passwords or personal records.</p>
        <button type="submit" className="button primary">{preparing?'Preparing…':'Review follow-up note'}</button>
      </fieldset>
      {ready.kind==='error'&&<p role="alert">{ready.message}</p>}
    </form>:<form className={styles.form} action={send} aria-label="Confirm exact private follow-up note">
      {sent.kind!=='saved'&&sent.kind!=='uncertain'&&<>
        <p>Review this exact in-app note for the ticket above. Posted notes cannot be changed or removed.</p>
        <p className={styles.instructions}>{ready.body}</p>
      </>}
      <fieldset className={styles.form} disabled={sending||(sent.kind!=='idle'&&sent.kind!=='retry')}>
        <input type="hidden" name="sealed" value={sent.kind==='retry'?sent.sealed:ready.sealed}/>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={event=>setChecked(event.target.checked)}/> I confirm this exact note for this ticket.</label>
        <button type="submit" className="button primary" disabled={!checked}>{sending?'Posting…':sent.kind==='retry'?'Retry this exact note':'Post reviewed note'}</button>
      </fieldset>
      {sent.kind!=='idle'&&<p role={sent.kind==='saved'?'status':'alert'}>{sent.message}</p>}
      <p><a href={url}>{sent.kind==='idle'?'Discard this review':sent.kind==='saved'?'Refresh notes':'Reload exact ticket history'}</a></p>
    </form>}
  </>;
}
