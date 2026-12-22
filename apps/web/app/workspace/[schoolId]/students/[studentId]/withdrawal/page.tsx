import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {key,sessionToken} from '../../../../../../lib/auth';
import {studentRecord} from '../../../../../../lib/student-record-api';
import {withdrawalAvailable,withdrawalCurrent} from '../../../../../../lib/withdrawal-lifecycle-api';
import {hasWithdrawalGrant,wholeSchoolWithdrawal,withdrawalId} from '../../../../../../lib/withdrawal-lifecycle-contracts';
import {openWithdrawal,sealWithdrawalScope,withdrawalMutationFenced} from '../../../../../../lib/withdrawal-lifecycle-ticket';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {WithdrawalForm} from './form';

export const metadata:Metadata={title:'Exact withdrawal review',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function WithdrawalPage({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,studentId}=await params,query=await searchParams;
  if(!withdrawalId.safeParse(schoolId).success||!withdrawalId.safeParse(studentId).success||
    Object.keys(query).some(k=>k!=='selection')||Array.isArray(query.selection))notFound();
  const {school,token}=await signedSchool(schoolId);
  const record=await academicView(studentRecord(token,schoolId,studentId));
  if(record.id!==studentId)notFound();
  let scope=wholeSchoolWithdrawal(schoolId,studentId);
  if(query.selection!==undefined){
    const opened=await openWithdrawal(key(),token,query.selection);
    if(opened?.kind!=='scope'||opened.scope.schoolId!==schoolId||opened.scope.studentId!==studentId)notFound();
    scope=opened.scope;
  }
  const [author,reviewer]=await Promise.all([
    hasWithdrawalGrant(school.permissions,'author')?withdrawalAvailable(token,scope,'author'):false,
    hasWithdrawalGrant(school.permissions,'reviewer')?withdrawalAvailable(token,scope,'reviewer'):false,
  ]);
  if(!author&&!reviewer)notFound();
  // An unavailable or malformed current author read must not open a draft form.
  const authored=author?await withdrawalCurrent(token,scope).then(value=>({value})).catch(()=>null):null;
  const [enabledAuthor,enabledReviewer]=await Promise.all([
    author&&authored!==null?withdrawalAvailable(token,scope,'author'):false,
    reviewer?withdrawalAvailable(token,scope,'reviewer'):false,
  ]);
  if((!enabledAuthor&&!enabledReviewer)||await sessionToken()!==token)notFound();
  const selection=await sealWithdrawalScope(key(),token,scope,true);
  if(await sessionToken()!==token)notFound();
  const fenced=withdrawalMutationFenced(token,scope);
  const back='/workspace/'+schoolId+'/students/'+studentId+(scope.scope==='PLACEMENT'?'/placements':'');
  return <HomeworkFrame schoolId={schoolId} schoolName={school.displayName} title="Exact withdrawal review" caption="Private recorded evidence">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to this student{scope.scope==='PLACEMENT'?'’s recorded placements':' record'}</a></p>
    <section className="panel">
      <h2>{record.displayName}</h2>
      <p>{scope.scope==='SCHOOL'?'School-wide withdrawal evidence':'One exact class and academic-year withdrawal evidence'}</p>
      {scope.scope==='PLACEMENT'&&<dl><dt>Academic year ID</dt><dd>{scope.yearId}</dd><dt>Class ID</dt><dd>{scope.classId}</dd></dl>}
      <p>Separate draft and independent approval. These records do not assert current enrollment or remove placement history,
        accounts, guardian access, physical obligations or financial records.</p>
      <WithdrawalForm key={selection} selection={selection} author={enabledAuthor} reviewer={enabledReviewer} current={enabledAuthor?authored?.value??null:null} fenced={fenced}
        scopeLabel={scope.scope==='SCHOOL'?'School-wide':'Exact class and academic year'}/>
    </section>
  </HomeworkFrame>;
}
