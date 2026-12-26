import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {admissionPlacementReturnPath,openAdmissionPlacementHistory} from '../../../../../../lib/academic-placement-entry';
import {enrollmentForCaseStatus} from '../../../../../../lib/admissions';
import {key} from '../../../../../../lib/auth';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {ApiError,response} from '../../../../../../lib/api';
import {cursorSchema,schoolIdSchema} from '../../../../../../lib/contracts';
import {canReadRecordedPlacementHistory,readRecordedPlacementHistory,recordedPlacementHistoryApiPath,
  recordedPlacementHistoryPath,recordedPlacementRosterPath} from '../../../../../../lib/recorded-placement-history';
import {canReadPlacementTransitionContext,placementTransitionPath,placementTransitionScope} from '../../../../../../lib/placement-transition-context';
import {sealHistoryPlacementTransition} from '../../../../../../lib/placement-transition-context-ticket';
import {canReadPlacementProvenance,placementProvenancePath,placementProvenanceScope} from '../../../../../../lib/placement-provenance-contracts';
import {sealPlacementProvenance} from '../../../../../../lib/placement-provenance-ticket';
import {canPreviewPlacementReport,placementReportScope,placementReportUrl,sealPlacementReport}
  from '../../../../../../lib/placement-report-preview';
import {studentRecord} from '../../../../../../lib/student-record-api';
import {withdrawalAvailable} from '../../../../../../lib/withdrawal-lifecycle-api';
import {hasWithdrawalGrant,wholeSchoolWithdrawal,withdrawalPath,withdrawalScope} from '../../../../../../lib/withdrawal-lifecycle-contracts';
import {sealWithdrawalScope} from '../../../../../../lib/withdrawal-lifecycle-ticket';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Recorded academic placements',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function RecordedStudentPlacements({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,studentId}=await params;
  const studentKey=schoolIdSchema.safeParse(studentId);
  const query=await searchParams;
  const from=cursorSchema.safeParse(query.from??'');
  if(!studentKey.success||!from.success||Object.keys(query).some(name=>name!=='from'&&name!=='admission'))notFound();
  const {school,token}=await signedSchool(schoolId);
  if(!canReadRecordedPlacementHistory(school.permissions))notFound();
  const record=await academicView(studentRecord(token,school.id,studentKey.data));
  const view=await academicView(response(recordedPlacementHistoryApiPath(school.id,record.id),token))
    .then(readRecordedPlacementHistory).catch((error:unknown)=>{
      if(error instanceof ApiError&&(error.status===429||error.status>=500)||
        error instanceof TypeError||error instanceof DOMException&&['AbortError','TimeoutError'].includes(error.name))return null;
      throw error;
    });
  // The sealed hint can't grant history or case access. Keep ordinary history
  // independent if the optional currently authorized enrollment cannot match.
  const origin=school.permissions.includes('admissions.read')&&typeof query.admission==='string'
    ? await openAdmissionPlacementHistory(key(),query.admission,token,school.id,record.id) : undefined;
  const enrolled=view&&origin ? await enrollmentForCaseStatus(token,school.id,origin.caseId).catch(()=>null) : null;
  const caseBack=origin&&enrolled?.studentId===record.id&&enrolled.studentNumber===record.studentNumber
    ? admissionPlacementReturnPath(school.id,origin) : null;
  const retry=recordedPlacementHistoryPath(school.id,record.id,from.data);
  // The history reader and optional transition ticket accept different scope shapes.
  // A row that cannot supply a ticket scope still belongs in the verified history.
  const transitionScopes=view&&canReadPlacementTransitionContext(school.permissions)
    ? view.items.flatMap(row=>{
      const scope=placementTransitionScope.safeParse({
        school:school.id,year:row.yearId,cls:row.classId,student:record.id,
      });
      return scope.success?[scope.data]:[];
    }) : [];
  const transitions=new Map(await Promise.all(transitionScopes.map(async scope=>[
    scope.year,placementTransitionPath(school.id,await sealHistoryPlacementTransition(key(),token,scope,from.data)),
  ] as const)));
  // Only already verified history rows may issue an exact read-only ticket.
  // The destination independently reauthorizes the same school/learner/placement.
  const provenanceScopes=view&&canReadPlacementProvenance(school.permissions)
    ? view.items.flatMap(row=>{
      const scope=placementProvenanceScope.safeParse({
        school:school.id,year:row.yearId,cls:row.classId,student:record.id,
      });
      return scope.success?[scope.data]:[];
    }) : [];
  const provenanceLinks=new Map(await Promise.all(provenanceScopes.map(async scope=>[
    scope.year,placementProvenancePath(school.id,await sealPlacementProvenance(key(),token,scope)),
  ] as const)));
  const reportScopes=view&&canPreviewPlacementReport(school.permissions)
    ? view.items.flatMap(row=>{
      const scope=placementReportScope.safeParse({
        school:school.id,year:row.yearId,classId:row.classId,student:record.id,
      });
      return scope.success?[scope.data]:[];
    }) : [];
  const reportChecks=new Map(await Promise.all(reportScopes.map(async scope=>[
    scope.year,placementReportUrl(school.id,await sealPlacementReport(key(),token,scope)),
  ] as const)));
  // Check only the known learner's school-wide feature access for navigation;
  // an individual placement must prove exact scope on its destination.
  const whole=wholeSchoolWithdrawal(school.id,record.id);
  const withdrawalAccess=view?await Promise.all([
    hasWithdrawalGrant(school.permissions,'author')?withdrawalAvailable(token,whole,'author'):false,
    hasWithdrawalGrant(school.permissions,'reviewer')?withdrawalAvailable(token,whole,'reviewer'):false,
  ]):[];
  const withdrawalScopes=view&&withdrawalAccess.some(Boolean)?view.items.flatMap(row=>{
    const scope=withdrawalScope.safeParse({schoolId:school.id,studentId:record.id,scope:'PLACEMENT',yearId:row.yearId,classId:row.classId});
    return scope.success?[scope.data]:[];
  }):[];
  const withdrawals=new Map(await Promise.all(withdrawalScopes.map(async scope=>[
    scope.yearId,withdrawalPath(scope,await sealWithdrawalScope(key(),token,scope)),
  ] as const)));
  const back='/workspace/'+school.id+'/students/'+record.id+(from.data?'?'+new URLSearchParams({from:from.data}):'');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Recorded academic placements" caption="Private student record">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to this student record</a></p>
    {caseBack&&<p><a className="text-link" href={caseBack} referrerPolicy="no-referrer">Back to this admission case</a></p>}
    <section className="panel" aria-labelledby="recorded-placements">
      <h2 id="recorded-placements">{view?record.displayName:'Could not verify recorded placements'}</h2>
      {!view?<><p role="status">No placement records are shown. Retry the same student’s history.</p>
        <a className="button secondary" href={origin&&typeof query.admission==='string' ? retry+(from.data?'&':'?')+new URLSearchParams({admission:query.admission}) : retry}>Retry this placement history</a></>:<>
        <p>These are recorded class placements by academic year. They do not confirm current enrollment, transfers or promotions.</p>
        {['students.read','academics.read','academics.manage'].every(grant=>school.permissions.includes(grant))&&
          <p><a className="button secondary" href={'/workspace/'+school.id+'/students/'+record.id+'/placements/reviewed'} referrerPolicy="no-referrer">
            Review a selected manual placement</a></p>}
        {view.items.length?<ol className="academic-list">{view.items.map(row=><li key={row.yearId}>
          <div><strong>{row.yearLabel}</strong>
            <p><time dateTime={row.startsOn}>{row.startsOn}</time> to <time dateTime={row.endsOn}>{row.endsOn}</time></p>
            <p>{row.classLabel} · Section {row.section}</p>
          </div>
          <div>
            <a className="text-link" href={recordedPlacementRosterPath(school.id,row.yearId,row.classId)}
              aria-label={'Open class roster for '+row.classLabel+' section '+row.section+', '+row.yearLabel}>Open class roster</a>
            {withdrawals.has(row.yearId)&&<p><a className="text-link" href={withdrawals.get(row.yearId)}
              referrerPolicy="no-referrer">Review withdrawal for this exact placement</a></p>}
            {transitions.has(row.yearId)&&<p><a className="text-link" href={transitions.get(row.yearId)}
              referrerPolicy="no-referrer" aria-label={'Review transition context for '+row.yearLabel}>
              Review transition context</a></p>}
            {provenanceLinks.has(row.yearId)&&<p><a className="text-link" href={provenanceLinks.get(row.yearId)}
              referrerPolicy="no-referrer" aria-label={'View recorded placement details for '+row.yearLabel}>
              View recorded placement details</a></p>}
            {reportChecks.has(row.yearId)&&<p><a className="text-link" href={reportChecks.get(row.yearId)}
              referrerPolicy="no-referrer" aria-label={'Check report-card terms for '+row.yearLabel}>
              Check report-card terms for this placement</a></p>}
          </div>
        </li>)}</ol>:<p>No academic placements were returned for this student.</p>}
        {view.mayHaveOlderRows&&<p>Showing up to 100 recorded placements. Older records may not be shown.</p>}
      </>}
    </section>
  </HomeworkFrame>;
}
