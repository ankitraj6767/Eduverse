import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { key } from '../../../../lib/auth';
import {
  APPROVE_ASSIGNED_REPORT, assignedDraftCohorts, assignedDraftHref, assignedDraftLearners,
  assignedDraftPath, assignedDraftStatus, openAssignedDraft, sameAssignedDraftSession,
  sealAssignedDraft, temporaryAssignedDraftRead, type AssignedDraftState,
} from '../../../../lib/assigned-report-draft-api';
import { HomeworkFrame } from '../homework/frame';
import {assignedReviewPreflightHref,currentAssignedReviewPreflightSchool,mayCheckAssignedReviewIntent,sealAssignedReviewPreflight,type AssignedReviewPreflightIntent} from '../../../../lib/assigned-report-review-preflight';
import { AssignedDraftPreviewPanel } from './preview-panel';
import { RestoreAssignedDraftScope } from './restore-scope';

export const dynamic = 'force-dynamic';
export const metadata: Metadata = {
  title:'Assigned report drafts',robots:{index:false,follow:false},referrer:'no-referrer',
};

export default async function AssignedReportDrafts({params,searchParams}:{
  params:Promise<{schoolId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}) {
  const {schoolId} = await params;
  const query = await searchParams;
  if (Object.keys(query).some((item) => item !== 'selected')) notFound();
  const {school,token} = await signedSchool(schoolId);
  if (!school.permissions.includes(APPROVE_ASSIGNED_REPORT)) notFound();
  const raw = query.selected;
  const selected = raw === undefined ? null : await openAssignedDraft(key(),token,school.id,raw);
  if ((raw !== undefined && selected === null) || selected?.step === 'preview') notFound();

  const start = assignedDraftPath(school.id);
  const retry = typeof raw === 'string' ? assignedDraftHref(school.id,raw) : start;
  const choice = async (next:AssignedDraftState) => assignedDraftHref(school.id,await sealAssignedDraft(key(),token,next));
  const cohortsReturn = (cohortsAfter:string|undefined) => cohortsAfter ?
    choice({step:'cohorts',schoolId:school.id,cohortsAfter}) : Promise.resolve(start);
  const reprove = async () => {
    const latest = await signedSchool(schoolId);
    if (!sameAssignedDraftSession(token,latest.token,latest.school.permissions)) notFound();
    return latest.school.permissions;
  };

  async function view() {
    if (selected?.step === 'preview') notFound();
    if (selected?.step === 'status') {
      const {exact,recorded} = await academicView(assignedDraftStatus(token,selected.learner));
      const currentPermissions = await reprove();
      const {schoolId,yearId,termId,classId} = selected.learner;
      const back = await choice({step:'learners',cohort:{schoolId,yearId,termId,classId},
        cohortsAfter:selected.cohortsAfter,learnersAfter:selected.learnersAfter});
      const ticket = await sealAssignedDraft(key(),token,{step:'preview',exact});
      const intents: {kind:AssignedReviewPreflightIntent;href:string}[]=[];
      const intentSchool=recorded?await currentAssignedReviewPreflightSchool(token,school.id,'APPROVE').catch(()=>null):null;
      if(intentSchool)for(const kind of ['APPROVE','RELEASE'] as const){
        if(!mayCheckAssignedReviewIntent(school.permissions,kind)||!mayCheckAssignedReviewIntent(currentPermissions,kind)||
          !mayCheckAssignedReviewIntent(intentSchool.permissions,kind))continue;
        try{intents.push({kind,href:assignedReviewPreflightHref(school.id,await sealAssignedReviewPreflight(key(),token,exact,kind))});}catch{/* Exact intent check unavailable; existing preview remains read-only. */}
      }
      return <section aria-label="Saved draft selection">
        <p>Saved draft version {exact.currentDraftVersion}. Preview is read-only.</p>
        {recorded ? <>
          <dl>
            <dt>Approved version</dt><dd>{recorded.approvedVersion === null ? 'Not recorded' : 'Version '+recorded.approvedVersion}</dd>
            <dt>Released version</dt><dd>{recorded.releasedVersion === null ? 'Not recorded' : 'Version '+recorded.releasedVersion}</dd>
          </dl>
          <p>These are the recorded review versions, not confirmation of guardian access or delivery.</p>
        </> : <p role="status">The recorded approval and release versions could not be verified.</p>}
        <AssignedDraftPreviewPanel href={start+'/preview'} ticket={ticket} statusHref={retry}/>
        {intents.length>0&&<section aria-label="Check recorded review intent"><p>Optional read-only checks of this exact saved draft’s recorded review state. They do not approve or release anything.</p>
          {intents.map(({kind,href})=><p key={kind}><a href={href}>{kind==='APPROVE'?'Check recorded approval intent':'Check recorded release intent'}</a></p>)}</section>}
        <p><a href={back}>Back to this learner page</a></p>
      </section>;
    }
    if (selected?.step === 'learners') {
      const page = await academicView(assignedDraftLearners(token,selected.cohort,selected.learnersAfter));
      await reprove();
      const links = await Promise.all(page.rows.map(async (row,index) => {
        const names = page.rows.filter((item) => item.displayName === row.displayName);
        return {name:names.length > 1 ? row.displayName+' (learner '+(index + 1)+' on this page)' : row.displayName,
          href:await choice({step:'status',learner:{...selected.cohort,studentId:row.studentId},
            cohortsAfter:selected.cohortsAfter,learnersAfter:selected.learnersAfter})};
      }));
      const next = page.next ? await choice({...selected,learnersAfter:page.next}) : null;
      const back = await cohortsReturn(selected.cohortsAfter);
      return <section aria-label="Learners with saved reports">
        <h2>Choose a learner with a saved report</h2>
        {links.length ? <ul>{links.map(({name,href}) => <li key={href}><a href={href}>{name}</a></li>)}</ul> :
          <p>No learners with saved reports were found on this page.</p>}
        {next && <p><a href={next}>Next learner page</a></p>}
        <p><a href={back}>Back to this cohort page</a></p>
      </section>;
    }

    const cohortsAfter = selected?.cohortsAfter;
    const page = await academicView(assignedDraftCohorts(token,school.id,cohortsAfter));
    await reprove();
    const links = await Promise.all(page.rows.map(async ({schoolId,yearId,termId,classId,yearLabel,termLabel,classLabel,section}) =>
      ({label:[classLabel,section,termLabel,yearLabel].filter(Boolean).join(' · '),
        href:await choice({step:'learners',cohort:{schoolId,yearId,termId,classId},cohortsAfter})})));
    const next = page.next ? await choice({step:'cohorts',schoolId:school.id,cohortsAfter:page.next}) : null;
    return <section aria-label="Assigned report cohorts">
      <h2>Choose an assigned class and term</h2>
      {links.length ? <ul>{links.map(({label,href}) => <li key={href}><a href={href}>{label}</a></li>)}</ul> :
        <p>No assigned classes with saved reports were found on this page.</p>}
      {next && <p><a href={next}>Next cohort page</a></p>}
    </section>;
  }

  let body:React.ReactNode;
  try {
    body = await view();
  } catch (error) {
    if (!temporaryAssignedDraftRead(error)) throw error;
    body = <section aria-label="Assigned draft selection unavailable">
      <p role="status">This selection could not be verified. No draft or choices are shown.</p>
      <a href={retry}>Retry this exact selection</a>
    </section>;
  }
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
      caption="Private school reporting" title="Assigned report drafts">
    <p id="assigned-draft-reproof" role="status" hidden>Checking current access…</p>
    <div id="assigned-draft-view">{body}</div>
    <RestoreAssignedDraftScope/>
  </HomeworkFrame>;
}
