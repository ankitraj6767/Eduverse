'use client';

import { createContext, useActionState, useContext, useLayoutEffect, useRef, useState, useSyncExternalStore,
  type MouseEvent, type ReactNode } from 'react';
import {
  MARKS_APPROVE, MARKS_ENTER, MARKS_PUBLISH, unconfirmedMarkPolicy, unconfirmedMarkRecording, unconfirmedMarkTransition, type MarkSession, type StaffMark, type MarkRosterSelection,
} from '../../../../lib/exam-mark-contracts';
import type { MarkDecisionLinks } from '../../../../lib/exam-mark-decision-check';
import { changeMark, defineMarkPolicy, recordMark, type MarkActionReply } from './actions';
import styles from '../exams/exam.module.css';
import type { GradingScale } from '../../../../lib/grading-scale-contracts';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const needsReload = (kind: MarkActionReply['kind']) => kind === 'conflict' || kind === 'unconfirmed' || kind === 'access-unavailable';

type MarkNavigationCheck={current:(()=>boolean)|null};
const MarkNavigationContext=createContext<MarkNavigationCheck|null>(null);

export function ExamMarksRosterNavigation({className,children}:{className:string;children:ReactNode}){
  const check=useRef<MarkNavigationCheck['current']>(null);
  const guard=(event:MouseEvent<HTMLDivElement>)=>{
    // Only ordinary same-page link activation can discard this editor. Do not
    // intercept opening a new tab, history, external links, or other controls.
    if(event.defaultPrevented||event.button!==0||event.metaKey||event.ctrlKey||event.shiftKey||event.altKey)return;
    const link=(event.target as Element).closest?.('a[data-exam-marks-roster-navigation]');
    if(link&&event.currentTarget.contains(link)&&check.current&&!check.current())event.preventDefault();
  };
  return <MarkNavigationContext.Provider value={check}>
    <div className={className} onClickCapture={guard}>{children}</div>
  </MarkNavigationContext.Provider>;
}

function Feedback({ state, confirmedRefresh = false }: { state: MarkActionReply; confirmedRefresh?: boolean }) {
  return <>{state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {state.kind==='unconfirmed'&&state.decisionCheck&&<a className="button secondary" href={state.decisionCheck}>Check this exact decision</a>}
    {(needsReload(state.kind) || confirmedRefresh) && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload current marks</button>}
  </>;
}
export function PermanentMarkPolicy({ schoolId, exam, scale }: {
  schoolId: string; exam: MarkSession; scale: Pick<GradingScale, 'id' | 'label' | 'version'> | null;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [state, action, pending] = useActionState<MarkActionReply, FormData>(async (previous, data) => {
    // The policy is write-once. A queued action on this mounted form must
    // not overwrite a known result or repeat a request whose outcome is unknown.
    if (exam.maximumPoints !== null || previous.kind === 'success' || needsReload(previous.kind)) return previous;
    return defineMarkPolicy(schoolId, exam.id, scale?.id ?? null, data).catch(unconfirmedMarkPolicy);
  }, { kind: 'idle' });
  const blocked = !ready || pending || state.kind === 'success' || needsReload(state.kind);
  return <div className={styles.form}>
    {exam.maximumPoints === null && <form className={styles.form} action={action} aria-label="Set permanent mark maximum"
      onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (blocked) event.preventDefault(); }}>
      <h3>Set the mark maximum</h3>
      <p className="hint">Set one maximum for this exam. The maximum cannot be changed afterward.</p>
      <label>Maximum points<input name="maximumPoints" type="number" inputMode="decimal" min={0.01} max={999999.99} step={0.01}
        required disabled={blocked} /></label>
      <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={blocked} />
        {scale ? 'I confirm permanently using this maximum and ' + scale.label + ' Version ' + scale.version + '.' :
          'I confirm setting this permanent maximum without a grading scale.'}
      </label>
      <div className={styles.actions}><button className="button" type="submit" disabled={blocked}>{pending ? 'Saving…' : 'Set permanent maximum'}</button></div>
    </form>}
    <Feedback state={state} confirmedRefresh={state.kind === 'success' && exam.maximumPoints === null} />
  </div>;
}

type Transition = { action: 'APPROVE' | 'RELEASE' | 'WITHDRAW'; version: number; label: string; note: string };
type TransitionChoice = Pick<Transition, 'action' | 'version'> & { scope: string };

function RecordMarkForm({ value, maximumPoints, action, blocked, pending, onEdited }: {
  value: StaffMark | null; maximumPoints: MarkSession['maximumPoints'];
  action: (data: FormData) => void; blocked: boolean; pending: boolean; onEdited: (dirty: boolean) => void;
}) {
  const [status, selectStatus] = useState(value?.status ?? '');
  const originalPoints = value?.points == null ? '' : String(value.points);
  const [points, setPoints] = useState(originalPoints);
  const edited = (nextStatus: string, nextPoints: string) =>
    onEdited(nextStatus !== (value?.status ?? '') || (nextStatus === 'SCORED' && nextPoints !== originalPoints));
  return <form className={styles.form} action={action} aria-label="Record private exam mark"
    onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (blocked) event.preventDefault(); }}>
    <h3>{value ? 'Record a corrected version' : 'Record the first mark'}</h3>
    <p className="hint">Saving is private and does not replace or withdraw any already released version.</p>
    <input type="hidden" name="intent" value="record" />
    <input type="hidden" name="expectedRevision" value={value?.revision ?? 0} />
    <label>Mark status<select name="status" required value={status} disabled={blocked}
      onChange={(event) => {
        const next = event.target.value as '' | NonNullable<StaffMark['status']>;
        selectStatus(next);
        edited(next, points);
      }}>
      <option value="">Select status</option><option value="SCORED">Scored</option><option value="ABSENT">Absent</option><option value="EXEMPT">Exempt</option>
    </select></label>
    {status === 'SCORED' && <label>Points<input type="number" min={0} max={maximumPoints ?? undefined} step={0.01}
      inputMode="decimal" name="points" required disabled={blocked} value={points}
      onChange={(event) => {
        setPoints(event.target.value);
        edited(status, event.target.value);
      }} /></label>}
    <div className={styles.actions}><button type="submit" className="button" disabled={blocked || !status}>{pending ? 'Saving…' : 'Save private mark'}</button></div>
  </form>;
}

export function MarkEditor({ schoolId, exam, studentId, permissions, value, decisionChecks, adjacent, selection, recordedReturn }: {
  schoolId: string; exam: MarkSession; studentId: string; permissions: string[]; value: StaffMark | null; decisionChecks?:MarkDecisionLinks;
  adjacent?: { previous?: string; next?: string };
  selection?:MarkRosterSelection; recordedReturn?:string;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [transition, selectTransition] = useState<TransitionChoice | null>(null);
  type Withdrawal = Extract<MarkActionReply, {kind:'success'}>['withdrawal'];
  const [withdrawal, setWithdrawal] = useState<Withdrawal>();
  const [editedScope, setEditedScope] = useState<string | null>(null);
  const exactWithdrawal = (receipt?: Withdrawal) =>
    receipt?.schoolId === schoolId && receipt.examId === exam.id && receipt.studentId === studentId ? receipt.version : undefined;
  const withdrawnVersion = exactWithdrawal(withdrawal);
  const [state, action, pending] = useActionState<MarkActionReply, FormData>(async (previous, data) => {
    if (needsReload(previous.kind)||(selection?.mode==='first'&&previous.kind==='success')) return previous;
    const known = (previous.kind === 'success' ? exactWithdrawal(previous.withdrawal) : undefined) ?? withdrawnVersion;
    const request = data.get('action');
    if (known !== undefined && data.get('intent') === 'transition' && data.get('version') === String(known) &&
        (request === 'WITHDRAW' || request === 'RELEASE')) return previous;
    const reply = await (data.get('intent') === 'record' ?
      recordMark(schoolId, exam.id, studentId, data, selection).catch(unconfirmedMarkRecording) :
      changeMark(schoolId, exam.id, studentId, data, selection).catch(unconfirmedMarkTransition));
    if (reply.kind === 'success') {
      selectTransition(null);
      setEditedScope(null);
      if (reply.withdrawal) setWithdrawal(reply.withdrawal);
    }
    const exactCheck=reply.kind==='unconfirmed'&&data.get('intent')==='transition'&&value&&
      data.get('version')===String(value.version)&&data.get('expectedRevision')===String(value.revision)&&
      (request==='APPROVE'||request==='RELEASE')?decisionChecks?.[request]:undefined;
    return exactCheck?{...reply,decisionCheck:exactCheck}:reply;
  }, { kind: 'idle' });
  const maxed = value?.revision === Number.MAX_SAFE_INTEGER || value?.version === Number.MAX_SAFE_INTEGER;
  const terminalFirst=selection?.mode==='first'&&state.kind==='success';
  const blocked = !ready || pending || needsReload(state.kind) || maxed || terminalFirst;
  const mayRecord = exam.state !== 'CANCELLED' && permissions.includes(MARKS_ENTER)&&
    (selection?.mode==='first'?value===null:selection?.mode==='recorded'?value!==null:true);
  const controls: Transition[] = [];
  if (value&&selection?.mode!=='first') {
    if (exam.state !== 'CANCELLED' && permissions.includes(MARKS_APPROVE) && value.approvedVersion === null) {
      controls.push({ action: 'APPROVE', version: value.version, label: 'Approve current version',
        note: 'I confirm that this version has been reviewed. Approval does not release it.' });
    }
    if (permissions.includes(MARKS_PUBLISH)) {
      if (exam.state === 'PUBLISHED' && value.approvedVersion === value.version &&
          value.releasedVersion !== value.version && withdrawnVersion !== value.version) {
        controls.push({ action: 'RELEASE', version: value.version, label: 'Release approved version',
          note: 'I confirm showing this version to the authorized student and linked guardians.' });
      }
      if (value.releasedVersion !== null && value.releasedVersion !== withdrawnVersion) controls.push({ action: 'WITHDRAW', version: value.releasedVersion, label: 'Withdraw released version',
        note: 'I confirm withdrawing the version currently visible in linked portals.' });
    }
  }
  // A refresh can replace this editor's record without remounting it.
  // Never apply an earlier selection to a different mark/version.
  const transitionScope = [schoolId, exam.id, studentId, exam.state, value?.revision ?? 0,...(selection?[selection.mode,selection.after??'',selection.sessionAfter??'']:[])].join(':');
  const chosen = transition?.scope === transitionScope
    ? controls.find(({ action, version }) => action === transition.action && version === transition.version)
    : undefined;
  const navigationBlocked = !ready || pending || needsReload(state.kind);
  const canLeave=()=>!navigationBlocked&&
    (!(editedScope===transitionScope||chosen)||window.confirm('Leave this mark without saving your changes?'));
  const rosterNavigation=useContext(MarkNavigationContext);
  useLayoutEffect(()=>{
    if(!rosterNavigation)return;
    rosterNavigation.current=canLeave;
    return ()=>{if(rosterNavigation.current===canLeave)rosterNavigation.current=null;};
  });
  const go=(href?:string)=>{if(href&&canLeave())window.location.assign(href);};
  // An access refusal requires rechecking this exact mark before another selection.
  if(state.kind==='access-unavailable')return <div className={styles.form}><Feedback state={state} /></div>;
  return <div className={styles.form}>
    {(adjacent?.previous || adjacent?.next) && <nav className={styles.actions} aria-label="Adjacent students on this roster page">
      {adjacent.previous && <button className="button secondary" type="button" disabled={navigationBlocked}
        onClick={() => go(adjacent?.previous)}>Previous student</button>}
      {adjacent.next && <button className="button secondary" type="button" disabled={navigationBlocked}
        onClick={() => go(adjacent?.next)}>Next student</button>}
    </nav>}
    {/* Do not carry a locally edited score or status into a new exact review revision. */}
    {mayRecord && <RecordMarkForm key={schoolId + ':' + exam.id + ':' + studentId + ':' + (value?.revision ?? 0)}
      value={value} maximumPoints={exam.maximumPoints} action={action} blocked={blocked} pending={pending}
      onEdited={(dirty) => setEditedScope(dirty ? transitionScope : null)} />}
    {value && controls.length > 0 && <form key={'transition-' + transitionScope} className={styles.form + ' ' + styles.state}
      action={action} aria-label="Approve, release or withdraw exam mark" onReset={(event) => event.preventDefault()}
      onSubmit={(event) => { if (blocked) event.preventDefault(); }}>
      <h3>Mark workflow</h3>
      <input type="hidden" name="intent" value="transition" />
      <input type="hidden" name="expectedRevision" value={value.revision} />
      {chosen && <input type="hidden" name="version" value={chosen.version} />}
      <label>Mark action<select name="action" value={chosen?.action ?? ''} required disabled={blocked}
        onChange={(event) => {
          const next = controls.find(({ action }) => action === event.target.value);
          selectTransition(next ? { action: next.action, version: next.version, scope: transitionScope } : null);
        }}>
        <option value="">Select action</option>{controls.map((row) => <option key={row.action} value={row.action}>
          {row.label} (version {row.version})
        </option>)}
      </select></label>
      {chosen && <label key={chosen.action} className="role-checkbox"><input type="checkbox" name="confirm" required disabled={blocked} />{chosen.note}</label>}
      <div className={styles.actions}><button type="submit" className="button secondary" disabled={blocked || !chosen}>
        {pending ? 'Saving…' : 'Apply mark action'}</button></div>
    </form>}
    {value && withdrawnVersion === value.version && exam.state === 'PUBLISHED' && permissions.includes(MARKS_PUBLISH) &&
      <p className="hint">Withdrawn version {withdrawnVersion} cannot be released again.
        {!maxed && (mayRecord ? ' Record a corrected version, then have that exact version approved before release.' :
          ' Ask a staff member with mark-entry permission to record a corrected version for approval and release.')}</p>}
    {maxed && <p className="hint">This record reached its version or revision limit and cannot be changed.</p>}
    {!mayRecord && controls.length === 0 && <p className="hint">No mark changes are available with your permissions and this exam’s state.</p>}
    <Feedback state={state} />
    {recordedReturn&&(terminalFirst||needsReload(state.kind))&&<p><a className="button secondary" href={recordedReturn}>Open recorded marks to check current versions</a></p>}
  </div>;
}
