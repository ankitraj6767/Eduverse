'use client';

import {useActionState} from 'react';
import {returnLibraryLoan,type ReturnResult} from '../actions';
import styles from '../../homework/homework.module.css';

export function ReturnLoanForm({school,loan,accessionCode,borrower}: {
  school:string;loan:string;accessionCode:string;borrower:string;
}) {
  const [result,submit,busy] = useActionState<ReturnResult,FormData>(async (_prior,data)=>returnLibraryLoan(school,loan,data),{kind:'idle'});
  return <details className="attendance-roster">
    <summary>Review physical return</summary>
    <form action={submit} aria-label="Record this physical return" className={styles.form}>
      <p>Return reviewed for {accessionCode}, currently issued to {borrower}. This closes only this exact loan.</p>
      <fieldset className={styles.form} disabled={busy || result.kind==='success'}>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required/> I confirm this exact physical copy has been returned.</label>
        <div><button className="button secondary" type="submit">{busy?'Checking return…':'Record physical return'}</button></div>
      </fieldset>
      {result.message && <p role={result.kind==='success'?'status':'alert'}>{result.message}</p>}
    </form>
  </details>;
}
