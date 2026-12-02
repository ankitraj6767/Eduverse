'use client';

import Link from 'next/link';
import {useEffect,useRef,useState,type FormEvent} from 'react';
import type {AccessionLookup,AccessionLookupOutcome,Borrower,CirculationSearch,CopySearch,LendableCopy,LoanReviewSummary} from '../../../../../lib/library-circulation-contracts';
import {loanDueWindow,validLoanDue} from '../../../../../lib/library-circulation-contracts';
import styles from '../../homework/homework.module.css';
import {issueLibraryLoan,resumeLibraryIssue,reviewLibraryIssue,searchLibraryAccession,searchLibraryBorrowers,searchLibraryCopies} from '../actions';

type Picked<T, Scope=CirculationSearch> = {row:T; scope:Scope};
type Results<T> = {kind:'ok';rows:T[];more:boolean}|{kind:'error';message:string};
function SearchBox<T>({name,label,entity,search,identify,present,select,selection}: {
  name:string; label:string; entity:string; search:(view:CirculationSearch)=>Promise<Results<T>>;
  identify:(row:T)=>string; present:(row:T)=>string; select:(picked?:Picked<T>)=>void; selection?:string;
}) {
  const [text,setText] = useState('');
  const [result,setResult] = useState<{rows:T[];more:boolean;scope:CirculationSearch}>();
  const [message,setMessage] = useState('');
  const [pending,setPending] = useState(false);
  const flight = useRef(false);
  async function run(scope:CirculationSearch) {
    if (flight.current) return;
    flight.current=true;
    setPending(true);
    setMessage('');
    select(undefined);
    setResult(undefined);
    try {
      const data=await search(scope);
      if (data.kind==='ok') setResult({...data,scope});
      else setMessage(data.message);
    } catch {setMessage('Search could not be loaded. Please try again.');}
    finally {setPending(false);flight.current=false;}
  }
  return <section className={'panel '+styles.panel} aria-label={name}>
    <h2>{name}</h2>
    <form className={styles.form} method="post" onSubmit={(event)=>{event.preventDefault();void run({search:text});}} aria-label={name}>
      <fieldset className={styles.form} disabled={pending}>
        <label>{label}<input type="search" minLength={2} maxLength={80} required autoComplete="off" value={text}
          onChange={(event)=>setText(event.target.value)}/></label>
        <div><button className="button secondary" type="submit">{pending?'Searching…':'Search '+entity}</button></div>
      </fieldset>
    </form>
    {message && <p role="alert">{message}</p>}
    {result && (result.rows.length ? <ul className={styles.items}>{result.rows.map((row)=><li className={styles.item} key={identify(row)}>
      <p>{present(row)}</p>
      <div><button className="button secondary" type="button" onClick={()=>select({row,scope:result.scope})}
        aria-pressed={selection===identify(row)} aria-label={'Select '+present(row)}>{selection===identify(row)?'Selected':'Select'}</button></div>
    </li>)}</ul>:<p>No matching {entity}.</p>)}
    {result?.more && result.rows.length>0 && <button className="button secondary" type="button"
      onClick={()=>void run({search:result.scope.search,after:identify(result.rows.at(-1)!)})}>More {entity}</button>}
  </section>;
}
function ExactAccessionLookup({school,select,selected}:{
  school:string;select:(copy:Picked<LendableCopy,CopySearch>)=>void;selected?:string;
}) {
  const [code,setCode]=useState('');
  const [result,setResult]=useState<AccessionLookupOutcome>();
  const [pending,setPending]=useState(false);
  const [resultScopeHasCursor,setResultScopeHasCursor]=useState(false);
  const flight=useRef(false);
  const inputVersion=useRef(0);
  async function run(scope:AccessionLookup) {
    if(flight.current)return;
    flight.current=true;
    const version=inputVersion.current;
    setPending(true);setResult(undefined);setResultScopeHasCursor(!!scope.after);
    try {
      const response=await searchLibraryAccession(school,scope);
      if(version===inputVersion.current)setResult(response);
    } catch {
      if(version===inputVersion.current)setResult({kind:'error',message:'The exact accession could not be checked. Try again.'});
    } finally {setPending(false);flight.current=false;}
  }
  return <section className={'panel '+styles.panel} aria-labelledby="exact-accession">
    <h2 id="exact-accession">Find a copy by exact accession</h2>
    <p id="accession-scan-guide">Focus the field, then scan with a keyboard-entry scanner or type the full accession code. Finding a copy does not issue it.</p>
    <form className={styles.form} method="post" aria-label="Lookup exact library accession" onSubmit={event=>{
      event.preventDefault();void run({mode:'accession',accessionCode:code});
    }}>
      <fieldset className={styles.form} disabled={pending}>
        <label>Exact accession code<input name="accession" type="text" minLength={1} maxLength={40}
          value={code} onChange={event=>{inputVersion.current++;setCode(event.target.value);setResult(undefined);}}
          aria-describedby="accession-scan-guide" autoComplete="off" spellCheck={false} required/></label>
        <div><button className="button secondary" type="submit">{pending?'Checking…':'Check accession'}</button></div>
      </fieldset>
    </form>
    {result?.kind==='error'&&<p role="alert">{result.message}</p>}
    {result?.kind==='not-found'&&<p role="status">{resultScopeHasCursor
      ? 'No exact lendable copy was returned on this last page.' : 'No exact lendable copy was returned for this accession.'}</p>}
    {result?.kind==='more'&&<div>
      <p role="status">This page did not include an exact match. More results can be checked without showing similar copies.</p>
      <button type="button" className="button secondary" disabled={pending} onClick={()=>void run(result.scope)}>Check next accession results</button>
    </div>}
    {result?.kind==='found'&&<div>
      <p role="status">{result.row.title} · {result.row.accessionCode}</p>
      <button type="button" className="button secondary" aria-pressed={selected===result.row.copyId}
        onClick={()=>select({row:result.row,scope:result.scope})}>Select this exact copy</button>
    </div>}
  </section>;
}
type ActiveReview = {ticket:string;summary:LoanReviewSummary};
export function ReviewIssueForm({school,base,schoolToday}: {school:string;base:string;schoolToday:string}) {
  const storageKey='eduverse-library-pending:'+school;
  const [ready,setReady]=useState(false);
  const [retry,setRetry]=useState<string>();
  const [copy,setCopy]=useState<Picked<LendableCopy,CopySearch>>();
  const [borrower,setBorrower]=useState<Picked<Borrower>>();
  const [dueOn,setDueOn]=useState(schoolToday);
  const [review,setReview]=useState<ActiveReview>();
  const [confirmed,setConfirmed]=useState(false);
  const [busy,setBusy]=useState(false);
  const [expired,setExpired]=useState(false);
  const [discardOk,setDiscardOk]=useState(false);
  const [reply,setReply]=useState<{kind:'error'|'success';message:string;id?:string}>();
  const flight=useRef(false);
  const dueWindow=loanDueWindow(schoolToday);
  const dueValid=validLoanDue(dueOn,schoolToday);

  useEffect(()=>{
    try {setRetry(sessionStorage.getItem(storageKey)??undefined);setReady(true);}
    catch {setReply({kind:'error',message:'This browser cannot safely keep a retry reference. No loan was issued.'});}
  },[storageKey]);

  function forgetCurrent(ticket:string) {
    try {
      if (sessionStorage.getItem(storageKey)===ticket) sessionStorage.removeItem(storageKey);
      setRetry(undefined);
    } catch {setReply({kind:'error',message:'Check the loan list; the local retry reference could not be cleared.'});}
  }
  async function perform(task:()=>Promise<void>) {
    if (flight.current) return;
    flight.current=true;
    setBusy(true);
    setReply(undefined);
    try {await task();}
    catch {setReply({kind:'error',message:'The response could not be confirmed. Check the loan list before starting another issue.'});}
    finally {setBusy(false);flight.current=false;}
  }
  function collect(event:FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!copy||!borrower||retry||!ready||!dueValid) return;
    void perform(async ()=>{
      const result=await reviewLibraryIssue(school,{copyPage:copy.scope,borrowerPage:borrower.scope,
        bookId:copy.row.bookId,copyId:copy.row.copyId,studentId:borrower.row.studentId,dueOn});
      if (result.kind==='review') {setConfirmed(false);setReview({ticket:result.ticket,summary:result.summary});}
      else setReply(result);
    });
  }
  function resume() {
    if (!retry||!ready) return;
    void perform(async ()=>{
      const result=await resumeLibraryIssue(school,retry);
      if (result.kind==='review') {setReview({ticket:retry,summary:result.summary});setConfirmed(false);}
      else {
        if (result.kind==='expired') setExpired(true);
        setReply({kind:'error',message:result.message});
      }
    });
  }
  function issue(event:FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!review||!confirmed||!ready) return;
    void perform(async ()=>{
      const existing=sessionStorage.getItem(storageKey);
      if (existing && existing!==review.ticket) throw new Error('Pending review changed');
      sessionStorage.setItem(storageKey,review.ticket);
      if (sessionStorage.getItem(storageKey)!==review.ticket) throw new Error('Cannot retain exact retry reference');
      setRetry(review.ticket);
      const result=await issueLibraryLoan(school,review.ticket,'yes');
      setConfirmed(false);
      if (result.kind==='success'||result.kind==='rejected') {
        forgetCurrent(review.ticket);
        setReview(undefined);
        setReply({kind:result.kind==='success'?'success':'error',message:result.message,
          ...(result.kind==='success'?{id:result.id}:{})});
      } else {
        if (result.kind==='expired') {setExpired(true);setReview(undefined);}
        setReply({kind:'error',message:result.message});
      }
    });
  }

  return <div className={styles.layout}>
    {ready&&!review&&!retry&&reply?.kind!=='success'&&<>
      <ExactAccessionLookup school={school} select={setCopy} selected={copy?.row.copyId}/>
      <div className={'academic-layout '+styles.layout}>
        <SearchBox name="Lendable copies" label="Title or accession starts with" entity="copies"
          search={(scope)=>searchLibraryCopies(school,scope)} identify={(row)=>row.copyId}
          present={(row)=>row.title+' · '+row.accessionCode} select={setCopy} selection={copy?.row.copyId}/>
        <SearchBox name="Eligible borrowers" label="Borrower name starts with" entity="borrowers"
          search={(scope)=>searchLibraryBorrowers(school,scope)} identify={(row)=>row.studentId}
          present={(row)=>row.studentName+' · ref '+row.studentId.slice(-8)} select={setBorrower} selection={borrower?.row.studentId}/>
      </div>
      <section className={'panel '+styles.panel} aria-labelledby="selected-loan">
        <h2 id="selected-loan">Selected loan details</h2>
        <p>Today at school: {schoolToday}. If names overlap, verify the exact borrower before continuing.</p>
        <p>Copy: {copy?copy.row.title+' · '+copy.row.accessionCode:'Not selected'}</p>
        <p>Borrower: {borrower?borrower.row.studentName+' · ref '+borrower.row.studentId.slice(-8):'Not selected'}</p>
        <form method="post" onSubmit={collect} className={styles.form} aria-label="Prepare exact loan review">
          <label>Due date (school local)<input type="date" required min={dueWindow?.first} max={dueWindow?.last}
            aria-describedby="loan-issue-due-window" aria-invalid={dueOn&&!dueValid?true:undefined} value={dueOn}
            onChange={(event)=>setDueOn(event.target.value)}/></label>
          <p id="loan-issue-due-window" className="hint" aria-live="polite">{dueWindow ? <>
            Choose a date from {dueWindow.first} to {dueWindow.last}.
            {dueOn&&!dueValid&&' The selected date is outside this range.'}
          </> : 'The school’s due-date window could not be verified.'}</p>
          <div><button type="submit" className="button primary" disabled={busy||!copy||!borrower||!dueValid}>Review loan</button></div>
        </form>
      </section>
    </>}
    {retry&&!review&&!expired&&<section className={'panel '+styles.panel} aria-labelledby="resume-review">
      <h2 id="resume-review">Unconfirmed issue in this tab</h2>
      <p>Open the same review to check its outcome without creating a different loan.</p>
      <button type="button" className="button secondary" disabled={busy} onClick={resume}>Resume exact review</button>
    </section>}
    {retry&&expired&&<section className={'panel '+styles.panel} aria-labelledby="expired-review">
      <h2 id="expired-review">The retry reference is no longer valid</h2>
      <p><Link href={base} prefetch={false}>Check recorded loans</Link> before starting another issue.</p>
      <label className="role-checkbox"><input type="checkbox" checked={discardOk} onChange={(e)=>setDiscardOk(e.target.checked)}/>
        I checked the loan list and no longer need this local reference.</label>
      <button type="button" className="button secondary" disabled={!discardOk} onClick={()=>{
        forgetCurrent(retry);setExpired(false);setDiscardOk(false);setReply(undefined);
      }}>Clear local retry reference</button>
    </section>}
    {review&&<section className={'panel '+styles.panel} aria-labelledby="review-issue">
      <h2 id="review-issue">Review this exact loan</h2>
      <p><strong>Copy:</strong> {review.summary.title} · {review.summary.accessionCode}</p>
      <p><strong>Borrower:</strong> {review.summary.studentName} · ref {review.summary.borrowerReference}</p>
      <p><strong>Due (school local):</strong> {review.summary.dueOn}</p>
      <form method="post" onSubmit={issue} className={styles.form} aria-label="Confirm exact library issue">
        <label className="role-checkbox"><input type="checkbox" checked={confirmed} disabled={busy}
          onChange={(event)=>setConfirmed(event.target.checked)} required/> I confirm this exact physical copy is issued to this borrower.</label>
        <div className={styles.inlineActions}>
          <button type="submit" className="button primary" disabled={!confirmed||busy}>{retry?'Retry same issue':'Issue reviewed loan'}</button>
          {!retry&&<button type="button" className="button secondary" disabled={busy} onClick={()=>{setReview(undefined);setConfirmed(false);}}>Back to selection</button>}
        </div>
      </form>
    </section>}
    {reply&&<p role={reply.kind==='success'?'status':'alert'}>{reply.message}</p>}
    {reply?.id&&<p><Link className="button secondary" href={base+'/'+reply.id} prefetch={false}>Open exact recorded loan</Link></p>}
  </div>;
}
