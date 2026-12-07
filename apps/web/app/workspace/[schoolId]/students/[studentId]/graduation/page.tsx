import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {key} from '../../../../../../lib/auth';
import {getCurrentGraduation,getExactGraduation,getGraduationActions,getGraduationCapabilities,getGraduationContext,getGraduationPlacements,IncompleteCurrentGraduation,IncompleteExactGraduation} from '../../../../../../lib/graduation-api';
import {GRADUATION_GRANTS,graduationGrants,graduationPath,graduationQuery,graduationScope,placementIsCurrent,
  type GraduationSelection} from '../../../../../../lib/graduation-contracts';
import {openGraduation,sealGraduation} from '../../../../../../lib/graduation-ticket';
import {studentRecord} from '../../../../../../lib/student-record-api';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {GraduationReview,type GraduationReviewOption} from './review';
import styles from './graduation.module.css';

export const metadata:Metadata={title:'Private graduation record',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const states={DRAFT:'Draft',RELEASED:'Released internally',CANCELLED:'Cancelled'} as const;

export default async function StudentGraduationPage({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const parsed=graduationScope.safeParse(await params);
  const query=graduationQuery.safeParse(await searchParams);
  if(!parsed.success||!query.success)notFound();
  const scope=parsed.data;
  const {school,token}=await signedSchool(scope.schoolId);
  if(!school.permissions.includes('students.read')||!GRADUATION_GRANTS.some((grant)=>school.permissions.includes(grant)))notFound();
  const cap=await academicView(getGraduationCapabilities(token,school.id));
  const grants=graduationGrants(school.permissions,cap);
  if(!Object.values(grants).some(Boolean))notFound();
  // Use only for proof of the existing selected student; do not expose identity again.
  await academicView(studentRecord(token,scope.schoolId,scope.studentId));
  const raw=query.data.selection;
  const selection=raw?await openGraduation(key(),token,scope,raw):null;
  if((raw&&!selection)||(selection&&selection.kind!=='placement'&&selection.kind!=='record'))notFound();

  const from=grants.canRead&&selection?.kind!=='placement'?query.data.from:undefined;
  const root=graduationPath(scope,undefined,from);
  const href=async(choice:GraduationSelection)=>graduationPath(scope,await sealGraduation(key(),token,scope,choice),
    choice.kind==='record'?from:undefined);

  const exact=selection?.kind==='record';
  const result=selection?.kind==='record'
    ? grants.canRead?await academicView(getExactGraduation(token,scope,selection.id).catch((cause:unknown)=>{
      if(cause instanceof IncompleteExactGraduation)return null;
      throw cause;
    })):notFound()
    : !selection&&grants.canRead?await academicView(getCurrentGraduation(token,scope)).catch((cause:unknown)=>{
      if(cause instanceof IncompleteCurrentGraduation)return 'unverified' as const;
      throw cause;
    }):null;
  const unverifiedOverview=result==='unverified';
  const record=unverifiedOverview?null:result;
  const recordLink=record&&!exact?await href({kind:'record',id:record.id}):null;
  const context=selection?.kind==='placement'
    ? grants.canDraft?await academicView(getGraduationContext(token,scope,selection.source).catch((cause:unknown)=>{
      if(cause instanceof ApiError&&[404,409].includes(cause.status))return null;
      throw cause;
    })):notFound() : null;
  const options:GraduationReviewOption[]=[];
  if(selection?.kind==='placement'&&context&&context.schoolToday===cap.schoolToday){
    options.push({action:'Draft',details:'Record a private draft for the reviewed placement on '+context.schoolToday+' ('+context.timezone+'). A different authorized staff member must release it.',
      ticket:await sealGraduation(key(),token,scope,{kind:'draft',source:selection.source,clock:{expectedSchoolDay:context.schoolToday,expectedTimezone:context.timezone}})});
  }
  if(exact&&record?.state==='DRAFT'&&record.revision===1&&(grants.canDraft||grants.canRelease)){
    const flags=await academicView(getGraduationActions(token,scope,record.id));
    if(grants.canRelease&&flags.canRelease&&flags.schoolToday&&flags.timezone)options.push({action:'Release',
      details:'Release this exact immutable internal record on '+flags.schoolToday+' ('+flags.timezone+'). This does not close enrollment or move the learner.',
      ticket:await sealGraduation(key(),token,scope,{kind:'release',id:record.id,revision:1,
        clock:{expectedSchoolDay:flags.schoolToday,expectedTimezone:flags.timezone}})});
    if(flags.canCancel)options.push({action:'Cancel draft',
      details:'Cancel this unreleased draft. This is terminal for this draft and does not affect enrollment or attendance.',
      ticket:await sealGraduation(key(),token,scope,{kind:'cancel',id:record.id,revision:1})});
  }
  const placements=!selection&&!record&&!unverifiedOverview&&grants.canDraft
    ? (await academicView(getGraduationPlacements(token,scope))).filter((placement)=>placementIsCurrent(placement,cap.schoolToday)) : [];
  const placementLinks=await Promise.all(placements.map(async({yearId,classId,yearLabel,classLabel,section})=>({
    yearLabel,classLabel,section,link:await href({kind:'placement',source:{academicYearId:yearId,classId}}),
  })));
  const profile='/workspace/'+scope.schoolId+'/students/'+scope.studentId+
    (from?'?'+new URLSearchParams({from}):'');

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Exact private staff record" title="Graduation record">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={profile}>Back to student record</a>{selection&&<> · <a className="text-link" href={root}>Graduation overview</a></>}</p>
    <p>This is a dated internal record for one reviewed placement. It does not change enrollment, placement, attendance, alumni status, or issue a public credential.</p>
    {exact&&!record&&<section className="panel" aria-labelledby="grad-exact-unverified">
      <h2 id="grad-exact-unverified">Exact graduation record could not be verified</h2>
      <p role="status">No record dates or status are confirmed by this check.</p>
      <a className="button secondary" href={graduationPath(scope,raw,from)}>Retry this exact record</a>
    </section>}
    {record&&<section className="panel" aria-labelledby="grad-record">
      <h2 id="grad-record">{exact?'Exact graduation record':'Current graduation record'}</h2>
      <p><strong>{states[record.state]}</strong></p>
      <dl className={styles.details}>
        <div><dt>Academic year</dt><dd>{record.academicYearLabel}</dd></div>
        <div><dt>Class</dt><dd>{record.classLabel} · {record.section}</dd></div>
        <div><dt>Drafted on</dt><dd><time dateTime={record.draftedOn}>{record.draftedOn}</time></dd></div>
        {record.releasedOn&&<div><dt>Released on</dt><dd><time dateTime={record.releasedOn}>{record.releasedOn}</time></dd></div>}
      </dl>
      {recordLink&&<a className="button secondary" href={recordLink}>Review exact graduation record</a>}
      {exact&&record.state==='DRAFT'&&!options.length&&<p>No graduation change is available for your current grants and this exact placement.</p>}
      {exact&&record.state!=='DRAFT'&&<p>This record is terminal and read-only.</p>}
    </section>}
    {unverifiedOverview&&<section className="panel" aria-labelledby="grad-overview-unverified">
      <h2 id="grad-overview-unverified">Current graduation record could not be verified</h2>
      <p role="status">No record dates or status are confirmed by this check.</p>
      <a className="button secondary" href={root}>Retry this student’s graduation overview</a>
    </section>}
    {!selection&&!record&&!unverifiedOverview&&<section className="panel" aria-labelledby="grad-overview">
      <h2 id="grad-overview">Graduation overview</h2>
      {grants.canRead?<p>No current draft or released record is available.</p>:<p>Your account does not have permission to read graduation records.</p>}
      {grants.canDraft&&<>
        <p>Choose the exact current placement for school today: <time dateTime={cap.schoolToday}>{cap.schoolToday}</time>.</p>
        {placementLinks.length?<ul className={styles.placements} role="list" aria-label="Current school placements">
          {placementLinks.map(({yearLabel,classLabel,section,link})=><li key={link}>
            <span>{yearLabel} · {classLabel} · {section}</span><a className="button secondary" href={link}>Review {yearLabel} · {classLabel} · {section}</a>
          </li>)}</ul>:<p>No currently dated placement is available for review.</p>}
      </>}
    </section>}
    {selection?.kind==='placement'&&<section className="panel" aria-labelledby="grad-placement">
      <h2 id="grad-placement">Review exact placement</h2>
      {context&&context.schoolToday===cap.schoolToday?<dl className={styles.details}>
        <div><dt>Academic year</dt><dd>{context.academicYearLabel}</dd></div>
        <div><dt>Class</dt><dd>{context.classLabel} · {context.section}</dd></div>
        <div><dt>School date</dt><dd><time dateTime={context.schoolToday}>{context.schoolToday}</time> · {context.timezone}</dd></div>
      </dl>:<p role="alert">This placement or school date is no longer eligible. Choose a current placement from the overview.</p>}
    </section>}
    {options.length>0&&<GraduationReview scope={scope} options={options} reloadPath={graduationPath(scope,raw,from)}/>}
  </HomeworkFrame>;
}
