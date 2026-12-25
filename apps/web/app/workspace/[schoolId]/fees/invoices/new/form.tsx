'use client';

import { useActionState,useEffect,useRef,useState,useSyncExternalStore } from 'react';
import { generateDraft,checkDraftPair,type InvoiceState } from '../actions';
import {invoicePair,type InvoicePairObservation} from '../../../../../../lib/staff-fee-invoice-pair-contracts';
import styles from '../../fees.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function GenerateDraftForm({ schoolId, plan, candidates }: {
  schoolId: string; plan: { id: string; label: string; revision: number };
  candidates: Array<{ id: string; displayName: string; studentNumber: string }> | null;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [observation,setObservation]=useState<InvoicePairObservation>(),[checking,setChecking]=useState(false);
  const running=useRef(false),checkingRef=useRef(false),generation=useRef(0);
  useEffect(()=>()=>{generation.current++;},[]);
  const [state, action, pending] = useActionState<InvoiceState, FormData>(
    async (previous,form)=>{
      if(previous.kind==='unconfirmed'||running.current)return previous;
      const rawStudent=form.get('studentId');
      const pair=invoicePair.safeParse({schoolId:schoolId.toLowerCase(),planId:plan.id.toLowerCase(),
        studentId:typeof rawStudent==='string'?rawStudent.toLowerCase():rawStudent});
      running.current=true;
      try{return await generateDraft(schoolId,plan.id,form);}
      catch(error){
        // Preserve the existing Next redirect for successful generation.
        if(error&&typeof error==='object'&&'digest' in error&&typeof error.digest==='string'&&error.digest.startsWith('NEXT_REDIRECT;'))throw error;
        if(pair.success&&form.get('confirm')==='on')return {kind:'unconfirmed',pair:pair.data,message:'The draft response could not be confirmed. Do not submit it again. Check this exact selected invoice pair only.'};
        throw error;
      }finally{running.current=false;}
    }, { kind: 'idle' },
  );
  const blocked = !ready || pending || state.kind === 'conflict' || state.kind==='unconfirmed';
  async function check(){
    if(!ready||pending||state.kind!=='unconfirmed'||!state.pair||checkingRef.current)return;
    checkingRef.current=true;setChecking(true);setObservation(undefined);const fence=generation.current;
    try{const value=await checkDraftPair(state.pair);if(fence===generation.current)setObservation(value);}
    catch{if(fence===generation.current)setObservation({kind:'unavailable'});}
    finally{checkingRef.current=false;if(fence===generation.current)setChecking(false);}
  }
  return <form className={'panel ' + styles.panel} action={action} aria-label="Generate invoice draft" onReset={(event) => event.preventDefault()}>
    <h2>Choose the student</h2>
    <p className="hint">Fee plan: {plan.label}. The student must have a placement in the plan’s academic year and class. Existing invoices for the same plan and student are reused.</p>
    <input type="hidden" name="expectedPlanRevision" value={plan.revision} />
    <fieldset className={styles.fields} disabled={blocked}>
      {candidates ? <div><label htmlFor="draft-student">Student</label><select name="studentId" id="draft-student" required defaultValue="">
        <option value="" disabled>Choose a student</option>{candidates.map(({ id, displayName, studentNumber }) => <option key={id} value={id}>{studentNumber} · {displayName}</option>)}
      </select></div> : <div><label htmlFor="draft-student-id">Student ID</label><input id="draft-student-id" name="studentId" maxLength={36} required spellCheck={false} />
        <p className="hint">Your account cannot browse student records. Enter the exact authorized student ID.</p></div>}
      <label className="role-checkbox"><input type="checkbox" name="confirm" required />I confirm the selected student and fee plan.</label>
    </fieldset>
    <div className={styles.buttons}>
      <button className="button" type="submit" disabled={blocked}>{pending ? 'Generating…' : 'Generate draft'}</button>
      {state.kind === 'conflict' && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload fee plan</button>}
    </div>
    {state.message && <p role="alert" className="alert">{state.message}</p>}
    {state.kind==='unconfirmed'&&<>
      <button type="button" className="button secondary" disabled={!ready||pending||checking||!state.pair} onClick={()=>void check()}>Check exact selected invoice pair only</button>
      {checking&&<p role="status">Checking the recorded pair without changing it.</p>}
      {observation?.kind==='found'?<div role="status"><p>An invoice was observed for this exact pair. This does not identify who created it or its current issue or payment state.</p>
        <a href={'/workspace/'+schoolId+'/fees/invoices/'+observation.invoiceId}>Open exact observed invoice</a></div>:
        observation?.kind==='absent'?<p role="status">No prior record was observed for this exact pair at this check. This is not permission to retry the draft.</p>:
        observation?.kind==='unavailable'?<p role="status">The exact pair could not be verified. Do not resubmit.</p>:null}
    </>}
  </form>;
}
