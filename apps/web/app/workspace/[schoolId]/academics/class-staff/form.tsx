'use client';
import {useActionState} from 'react';
import {inspectKnownClassStaff,type ClassStaffCheck} from './actions';
import type {ClassStaffScope} from '../../../../../lib/class-staff-inspection-contracts';

export function KnownClassStaffForm({scope}:{scope:ClassStaffScope}){
  const [result,submit,pending]=useActionState<ClassStaffCheck,FormData>(
    (_old,form)=>inspectKnownClassStaff(scope.school,scope.year,scope.cls,form),{kind:'idle'});
  return <section className="panel" aria-labelledby="known-class-staff">
    <h2 id="known-class-staff">Check a known account</h2>
    <p>Enter an exact account identifier already known to you. This does not search school members or change an assignment.</p>
    <form action={submit} aria-label="Check exact class staff assignment">
      <fieldset disabled={pending}>
        <label>Exact account identifier<input name="subject" type="text" required maxLength={255}
          autoComplete="off" spellCheck={false}/></label>
        <p><button type="submit" className="button secondary">{pending?'Checking…':'Check recorded assignment'}</button></p>
      </fieldset>
    </form>
    {pending?<p role="status">Checking current assignment…</p>:result.kind==='verified'?
      <section aria-labelledby="exact-class-staff-result">
        <h3 id="exact-class-staff-result">Current recorded assignment</h3>
        <p style={{overflowWrap:'anywhere'}}>Account identifier: <bdi>{result.subject}</bdi></p>
        <p role="status">{result.record.assigned?'A class staff assignment is recorded.':'No class staff assignment is recorded for this active account.'}</p>
        {result.record.assigned&&<p>Stored attendance marking flag: {result.record.canMarkAttendance?'Yes':'No'}</p>}
        <p>This is a point-in-time record, not verification of effective attendance permission.</p>
      </section>:'message' in result?<p role="status">{result.message}</p>:null}
  </section>;
}
