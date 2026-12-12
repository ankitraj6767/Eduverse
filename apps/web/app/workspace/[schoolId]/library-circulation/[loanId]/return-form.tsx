'use client';

import {useActionState} from 'react';
import {returnLibraryLoan,type ReturnResult} from '../actions';
import styles from '../../homework/homework.module.css';

export function ReturnLoanForm({school,loan,accessionCode,borrower,checkHref}: {
  school:string;loan:string;accessionCode:string;borrower:string;checkHref:string;
}) {
  const [result,submit,busy] = useActionState<ReturnResult,FormData>(async (prior,data)=>{
    // A second submission may already be queued before the controls disable.
    if (prior.kind==='uncertain'||prior.kind==='success') return prior;
    return returnLibraryLoan(school,loan,data);
  },{kind:'idle'});
  return <details className="attendance-roster">
    <summary>Review physical return</summary>
    <form action={submit} aria-label="Record this physical return" className={styles.form}>
      <p>Return reviewed for {accessionCode}, currently issued to {borrower}. This closes only this exact loan.</p>
      <fieldset className={styles.form} disabled={busy || result.kind==='success' || result.kind==='uncertain'}>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required/> I confirm this exact physical copy has been returned.</label>
        <div><button className="button secondary" type="submit">{busy?'Checking return…':'Record physical return'}</button></div>
      </fieldset>
      {result.message && <p role={result.kind==='success'?'status':'alert'}>{result.message}</p>}
      {result.kind==='uncertain' && <a className="button secondary" href={checkHref}>Check this exact loan status</a>}
    </form>
  </details>;
}
