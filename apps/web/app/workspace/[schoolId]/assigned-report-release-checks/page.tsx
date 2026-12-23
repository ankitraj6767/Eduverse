import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../lib/auth';
import {ApiError} from '../../../../lib/api';
import {currentReleaseReviewer,releaseReviewerId,releaseReviewerPath,releaseReviewerHref,sealReleaseReviewer,openReleaseReviewer,
 releaseReviewerCohorts,releaseReviewerLearners,releaseReviewerStatus,observeReleaseReviewer,type ReleaseReviewerState} from '../../../../lib/assigned-report-release-reviewer';
import {HomeworkFrame} from '../homework/frame';
import {RetainedReportGuard} from '../my-report-cards/print-controls';

export const dynamic='force-dynamic';
export const metadata:Metadata={title:'Assigned report release checks',robots:{index:false,follow:false},referrer:'no-referrer'};
export default async function AssignedReportReleaseChecks({params,searchParams}:{
 params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
 const school=releaseReviewerId.safeParse((await params).schoolId),query=await searchParams;
 if(!school.success||Object.keys(query).some(k=>k!=='selected'))notFound();
 const activeToken=await sessionToken();if(!activeToken)redirect('/workspace');
 const token:string=activeToken;
 const raw=query.selected,selected=raw===undefined?null:await openReleaseReviewer(key(),token,school.data,raw);
 if(raw!==undefined&&!selected)notFound();
 const schoolId=school.data,start=releaseReviewerPath(schoolId);
 const reader=await currentReleaseReviewer(token,schoolId).catch(()=>null);if(!reader)notFound();
 const choice=async(next:ReleaseReviewerState)=>releaseReviewerHref(schoolId,await sealReleaseReviewer(key(),token,next));
 const retry=typeof raw==='string'?releaseReviewerHref(schoolId,raw):start;
 const backToCohorts=async(after?:string)=>after?choice({step:'cohorts',schoolId,cohortsAfter:after}):start;
 async function view(){
  if(selected?.step==='release'){
   const result=await observeReleaseReviewer(token,selected.exact);
   const {schoolId,yearId,termId,classId,studentId}=selected.exact;
   const back=await choice({step:'status',learner:{schoolId,yearId,termId,classId,studentId},cohortsAfter:selected.cohortsAfter,learnersAfter:selected.learnersAfter});
   return <section aria-label="Recorded release intent observation">
    <h2>Recorded release intent</h2>
    <p role="status">{result==='MATCHES_RECORDED_STATE'?'The selected release intent matches the recorded version state.':'The selected release intent does not match the recorded version state.'}</p>
    <p>Current selected draft version {selected.exact.currentDraftVersion}. The observation is not approval, release, source verification, guardian delivery, permission to act or a successful write. No report was changed.</p>
    <p><a href={back}>Back to the exact recorded versions</a></p>
   </section>;
  }
  if(selected?.step==='status'){
   const v=await releaseReviewerStatus(token,selected.learner);
   const {schoolId,yearId,termId,classId}=selected.learner;
   const back=await choice({step:'learners',cohort:{schoolId,yearId,termId,classId},cohortsAfter:selected.cohortsAfter,learnersAfter:selected.learnersAfter});
   const check=await choice({step:'release',exact:v.selection,cohortsAfter:selected.cohortsAfter,learnersAfter:selected.learnersAfter});
   return <section aria-label="Recorded report versions">
    <h2>Recorded versions for the selected report</h2>
    <dl><dt>Current draft version</dt><dd>Version {v.selection.currentDraftVersion}</dd>
     <dt>Approved version</dt><dd>{v.approvedVersion===null?'Not recorded':'Version '+v.approvedVersion}</dd>
     <dt>Released version</dt><dd>{v.releasedVersion===null?'Not recorded':'Version '+v.releasedVersion}</dd></dl>
    <p>No report content, approval, publication or family delivery is confirmed by these pointers.</p>
    <p><a className="button secondary" href={check}>Check recorded release intent (read only)</a></p>
    <p><a href={back}>Back to the selected cohort learners</a></p>
   </section>;
  }
  if(selected?.step==='learners'){
   const page=await releaseReviewerLearners(token,selected.cohort,selected.learnersAfter);
   const links=await Promise.all(page.rows.map(async(row,index)=>({name:page.rows.filter(x=>x.displayName===row.displayName).length>1?
      row.displayName+' (learner '+(index+1)+' on this page)':row.displayName,
    href:await choice({step:'status',learner:{...selected.cohort,studentId:row.studentId},cohortsAfter:selected.cohortsAfter,learnersAfter:selected.learnersAfter})})));
   const next=page.next?await choice({...selected,learnersAfter:page.next}):null,back=await backToCohorts(selected.cohortsAfter);
   return <section aria-label="Assigned eligible report learners"><h2>Choose a learner with an existing saved draft</h2>
    {links.length?<ul>{links.map(v=><li key={v.href}><a href={v.href}>{v.name}</a></li>)}</ul>:<p>No eligible learners were returned on this page.</p>}
    {next&&<p><a href={next}>Next learner page</a></p>}
    <p><a href={back}>Back to the selected cohort page</a></p>
   </section>;
  }
  const after=selected?.cohortsAfter,page=await releaseReviewerCohorts(token,schoolId,after);
  const links=await Promise.all(page.rows.map(async v=>({label:[v.classLabel,v.section,v.termLabel,v.yearLabel].filter(Boolean).join(' · '),
   href:await choice({step:'learners',cohort:{schoolId:v.schoolId,yearId:v.yearId,termId:v.termId,classId:v.classId},cohortsAfter:after})})));
  const next=page.next?await choice({step:'cohorts',schoolId,cohortsAfter:page.next}):null;
  return <section aria-label="Assigned eligible report cohorts"><h2>Choose an assigned class and term</h2>
   {links.length?<ul>{links.map(v=><li key={v.href}><a href={v.href}>{v.label}</a></li>)}</ul>:<p>No eligible assigned cohorts were returned on this page.</p>}
   {next&&<p><a href={next}>Next cohort page</a></p>}
  </section>;
 }
 let body:React.ReactNode;
 try{body=await view();}catch(error){
  if(error instanceof ApiError&&[401,403,404].includes(error.status))notFound();
  body=<section aria-label="Release observation unavailable"><p role="status">The exact selected recorded state could not be verified. No choices or version observations are shown.</p>
   <p><a href={retry}>Retry this exact selection</a></p></section>;
 }
 if(!await currentReleaseReviewer(token,schoolId).catch(()=>null)||await sessionToken()!==token)notFound();
 return <HomeworkFrame schoolId={reader.id} schoolName={reader.displayName} caption="Private assigned report review" title="Assigned report release checks" beforeMain={<RetainedReportGuard/>}>
  <p><a href={start}>Start with assigned cohorts</a></p>
  <p>Read-only recorded version checks under current publication authority and exact class assignment. No draft content, change, release or family delivery is provided here.</p>
  {body}
 </HomeworkFrame>;
}
