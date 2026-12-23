import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../lib/auth';
import {academicRolloverPath} from '../../../../../lib/academic-rollover-contracts';
import {currentSelectedCohortAuthority,readSelectedCohortRoster} from '../../../../../lib/selected-cohort-rollover-api';
import {selectedCohortScope,selectedCohortPageQuery,selectedCohortPagePath,type SelectedRosterRow} from '../../../../../lib/selected-cohort-rollover-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {SelectedCohortForm} from './form';
export const metadata:Metadata={title:'Selected learner rollover exception preview',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function SelectedCohortPage({params,searchParams}:{params:Promise<{schoolId:string}>;
 searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const query=selectedCohortPageQuery.safeParse(await searchParams);if(!query.success)notFound();
 const {roster,...choice}=query.data;
 const scope=selectedCohortScope.safeParse({school:(await params).schoolId,...choice});if(!scope.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 let school=await currentSelectedCohortAuthority(token,scope.data).catch(()=>null);
 if(!school||await sessionToken()!==token)notFound();
 let rows:SelectedRosterRow[]=[],rosterUnavailable=false;
 if(roster){
   if(!school.permissions.includes('academics.read'))rosterUnavailable=true;
   else try{rows=await readSelectedCohortRoster(token,scope.data);}catch{rosterUnavailable=true;}
   school=await currentSelectedCohortAuthority(token,scope.data).catch(()=>null);
   if(!school||await sessionToken()!==token)notFound();
   if(!school.permissions.includes('academics.read')){rows=[];rosterUnavailable=true;}
 }
 const back=academicRolloverPath(scope.data.school,choice);
 const sourceRoster='/workspace/'+scope.data.school+'/academics?'+new URLSearchParams({year:choice.sourceYearId,class:choice.sourceClassId});
 return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Academic planning" title="Selected learner rollover exception preview" beforeMain={<RetainedReportGuard/>}>
   <p><a className="text-link" href={back}>Return to selected classes</a></p>
   <section className="panel" aria-labelledby="exact-selected-classes">
    <h2 id="exact-selected-classes">Exact source and target references</h2>
    <dl><dt>Source academic year</dt><dd style={{overflowWrap:'anywhere'}}>{choice.sourceYearId}</dd>
     <dt>Source class</dt><dd style={{overflowWrap:'anywhere'}}>{choice.sourceClassId}</dd>
     <dt>Target academic year</dt><dd style={{overflowWrap:'anywhere'}}>{choice.targetYearId}</dd>
     <dt>Target class</dt><dd style={{overflowWrap:'anywhere'}}>{choice.targetClassId}</dd></dl>
    <p>The preview checks an explicit selection of already-known learner IDs. It does not list the full cohort, modify records, or apply a rollover.</p>
    {school.permissions.includes('academics.read')&&<>
      <p><a href={sourceRoster}>Open the existing exact source roster separately</a></p>
      {!roster&&<p><a href={selectedCohortPagePath(scope.data,true)}>Load the first page of that source roster for selection</a></p>}
      {roster&&!rosterUnavailable&&<p>Showing only the first page of the existing roster (up to 24 learners). Use other exact known UUIDs if needed; the page is not a complete cohort.</p>}
    </>}
    {rosterUnavailable&&<p role="status">The current source roster page could not be verified. No roster details are shown; you may enter exact IDs you already know.</p>}
   </section>
   <SelectedCohortForm key={JSON.stringify(scope.data)} scope={scope.data} roster={rows}/>
 </HomeworkFrame>;
}
