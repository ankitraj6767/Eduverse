'use client';

import { useActionState, useEffect, useRef, useSyncExternalStore } from 'react';
import { applyForSchool, type ApplicationState } from './actions';
import { applicantReceiptCheckPath, type FormQuestion } from '../../../../../lib/applicant-contracts';

const subscribe = () => () => {};
const spokenLabel = (label:string) => label.normalize('NFC').trim().replace(/\s+/gu,' ').toLowerCase();
const needsStatusCheck = (state: ApplicationState) => state.kind === 'success' || state.kind === 'unconfirmed';
export function ApplicantForm({slug, formKey, questions}: {slug:string;formKey:string;questions:readonly FormQuestion[]}) {
  const ready=useSyncExternalStore(subscribe,()=>true,()=>false);
  const submitFocus = useRef<HTMLFormElement | null>(null);
  const checkStatus = useRef<HTMLAnchorElement | null>(null);
  const detailsHeading = useRef<HTMLHeadingElement | null>(null);
  const [state, action, saving]=useActionState<ApplicationState,FormData>(
    // A second event may already be queued when the first receipt resolves.
    async (previous,fields) => {
      if (needsStatusCheck(previous)) return previous;
      try {
        return await applyForSchool(slug,formKey,previous,fields);
      } catch {
        return {kind:'unconfirmed',message:'We could not confirm submission. Check application status for a receipt before trying again.'};
      }
    },{kind:'idle'},
  );
  const statusCheck = needsStatusCheck(state);
  const reviewDetails = state.kind==='error'&&state.reviewDetails===true;
  const disabled = !ready || saving || statusCheck;
  // Distinct keys may carry the same visible wording. Number the whole set
  // only when needed so the native control labels remain unique in form order.
  const authoredLabels = questions.map(({label})=>spokenLabel(label));
  const visibleLabels = questions.map(({label,required})=>label+(required?' (required)':''));
  const numberQuestions = new Set(authoredLabels).size < questions.length ||
    new Set(visibleLabels.map(spokenLabel)).size < questions.length;
  useEffect(() => {
    if (saving) return;
    const form = submitFocus.current;
    submitFocus.current = null;
    const target = statusCheck ? checkStatus.current : reviewDetails ? detailsHeading.current : null;
    if (!form || !target || !form.contains(target)) return;
    const { activeElement, body } = form.ownerDocument;
    // Disabled submission controls can leave focus on the page body. Do not
    // move it if the person has already gone to a different control.
    if (activeElement === body || form.contains(activeElement)) target.focus();
  }, [saving, statusCheck, reviewDetails, state]);
  return <form action={action} className="academic-form" aria-labelledby="application-detail"
    onSubmit={(event)=>{
      if (disabled) { event.preventDefault(); return; }
      const form = event.currentTarget;
      submitFocus.current = form.contains(form.ownerDocument.activeElement) ? form : null;
    }}
    onReset={(event)=>{
      // React resets function-action forms even when our reply asks for a correction.
      event.preventDefault();
      const reviewed=event.currentTarget.querySelector<HTMLInputElement>('input[name="reviewed"]');
      if(reviewed)reviewed.checked=false;
    }}>
    <h2 id="application-detail" ref={detailsHeading} tabIndex={reviewDetails?-1:undefined}
      aria-describedby={reviewDetails&&state.message?'application-submission-result':undefined}>Application details</h2>
    <fieldset key={statusCheck?'status':'draft'} disabled={disabled} className="academic-fields" aria-label="Applicant information">
      <div><label htmlFor="applicant">Applicant name</label>
        <input id="applicant" name="applicantName" required maxLength={160} autoComplete="off" /></div>
      {questions.map(({key,required,options},index)=><div key={key}>
        <label htmlFor={'q-'+key}>{numberQuestions?'Question '+(index+1)+': ':''}{visibleLabels[index]}</label>
        <select id={'q-'+key} name={'q:'+key} required={required} defaultValue="">
          <option value="">Select an option</option>{options.map((value)=><option key={value} value={value}>{value}</option>)}
        </select></div>)}
      <div><label><input type="checkbox" name="reviewed" value="yes" required /> I’ve reviewed these details and want to submit this application.</label></div>
    </fieldset>
    <button className="button" type="submit" disabled={disabled}>{saving?'Submitting…':'Submit application'}</button>
    {state.message&&<p id="application-submission-result" role={state.kind==='success'?'status':'alert'} className={state.kind==='success'?'success':'alert'}>{state.message}</p>}
    {statusCheck && <a ref={checkStatus} className="button secondary"
      aria-describedby={state.message ? 'application-submission-result' : undefined} href={state.kind==='unconfirmed' ? applicantReceiptCheckPath({slug,formKey})
        : '/schools/'+encodeURIComponent(slug)+'/apply/'+encodeURIComponent(formKey)}>
      Check application status
    </a>}
  </form>;
}
