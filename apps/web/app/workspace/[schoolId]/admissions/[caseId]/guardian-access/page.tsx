import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {z} from 'zod';
import {admissionPlacementReturnPath} from '../../../../../../lib/academic-placement-entry';
import {
  admissionGuardianHandoffPath,admissionGuardianHandoffQuery,canUseAdmissionGuardianHandoff,currentAdmissionGuardianAuthority,currentAdmissionGuardianLinks,currentAdmissionGuardianTarget,
  canContinueRecordedPlacementToGuardian,currentRecordedPlacementGuardianScope,IncompleteAdmissionGuardianEvidence,
  openAdmissionGuardianHandoff,openRecordedPlacementGuardianEntry,recordedPlacementGuardianPath,recordedPlacementGuardianQuery,sealAdmissionGuardianHandoff,
} from '../../../../../../lib/admission-guardian-handoff';
import {ApiError} from '../../../../../../lib/api';
import {key} from '../../../../../../lib/auth';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {GuardianInviteForm} from '../../../students/[studentId]/guardians/forms';
import {onAdmissionError,schoolForAdmissions} from '../../access';

export const metadata:Metadata={title:'Set up guardian access after enrollment',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

const retryableConnectionCodes=new Set([
  'ECONNRESET','ECONNREFUSED','EPIPE','ETIMEDOUT','UND_ERR_CONNECT_TIMEOUT','UND_ERR_SOCKET',
]);

function interruptedGuardianRead(error:unknown){
  return error instanceof TypeError&&error.message==='fetch failed'&&
    error.cause instanceof Error&&'code' in error.cause&&typeof error.cause.code==='string'&&
    retryableConnectionCodes.has(error.cause.code);
}

function recover(error:unknown){
  if(error instanceof IncompleteAdmissionGuardianEvidence||
    error instanceof z.ZodError||error instanceof ApiError&&(error.status===429||error.status>=500)||
    error instanceof DOMException&&error.name==='TimeoutError'||interruptedGuardianRead(error)) return null;
  onAdmissionError(error);
}
export default async function AdmissionGuardianAccess({params,searchParams}:{
  params:Promise<{schoolId:string;caseId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const route=await params,caseId=schoolIdSchema.safeParse(route.caseId);
  const query=z.union([admissionGuardianHandoffQuery,recordedPlacementGuardianQuery]).safeParse(await searchParams);
  if(!caseId.success||!query.success)notFound();
  const {token,school}=await schoolForAdmissions(route.schoolId);
  if(!canUseAdmissionGuardianHandoff(school.permissions))notFound();
  if('recordedPlacement' in query.data){
    if(!canContinueRecordedPlacementToGuardian(school.permissions))notFound();
    const entry=await openRecordedPlacementGuardianEntry(key(),token,school.id,query.data.recordedPlacement);
    if(!entry||entry.source.caseId!==caseId.data)notFound();
    const checked=await currentRecordedPlacementGuardianScope(token,entry).then(scope=>({scope})).catch(recover);
    if(checked){
      if(!checked.scope)notFound();
      redirect(admissionGuardianHandoffPath(school.id,caseId.data,await sealAdmissionGuardianHandoff(key(),token,checked.scope)));
    }
    const back=admissionPlacementReturnPath(school.id,entry.source);
    const retry=recordedPlacementGuardianPath(school.id,caseId.data,query.data.recordedPlacement);
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private admissions and guardian access" title="Continue from recorded placement">
      <p><a className="text-link" href={back}>Back to this admission case</a></p>
      <section className="panel">
        <h2>Could not verify the selected placement and enrollment</h2>
        <p role="status">No student details or invitation actions are available through this selection.</p>
        <a className="button secondary" href={retry}>Check this placement handoff again</a>
      </section>
    </HomeworkFrame>;
  }
  const scope=await openAdmissionGuardianHandoff(key(),token,school.id,query.data.selection);
  if(!scope||scope.source.caseId!==caseId.data)notFound();
  const checked=await currentAdmissionGuardianTarget(token,scope).then(student=>({student})).catch(recover);
  if(checked&&!checked.student)notFound();
  const student=checked?.student??null;
  const links=student?await currentAdmissionGuardianLinks(token,scope).catch(recover):null;
  // The target, enrollment and guardian list use independent grants. A
  // previously verified target cannot authorize display after the list read.
  const authority=student&&links?await currentAdmissionGuardianAuthority(token,school.id)
    .catch(recover):null;
  if(authority===false)notFound();
  const back=admissionPlacementReturnPath(school.id,scope.source);
  const retry=admissionGuardianHandoffPath(school.id,caseId.data,query.data.selection);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private admissions and guardian access" title="Set up guardian access after enrollment">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to this admission case</a></p>
    {student&&links&&authority?<>
      <section className="panel" aria-labelledby="admission-enrolled-student">
        <h2 id="admission-enrolled-student">Student from the approved admission</h2>
        <p><strong>{student.displayName}</strong> · Student number {student.studentNumber}</p>
        <p>Enrollment recorded <time dateTime={scope.enrolledAt}>{new Date(scope.enrolledAt).toISOString().slice(0,10)} UTC</time>.</p>
        <p>{links.visible ? (links.more?'At least ':'')+String(links.visible)+(links.visible===1?' active guardian account was':' active guardian accounts were')+
          ' returned for this student.' : 'No active guardian accounts were returned for this student.'}</p>
        <p>An invitation is not a linked account. The intended person must redeem the code with the matching verified email account.
          This does not determine legal custody or confirm message delivery.</p>
        <a href={'/workspace/'+school.id+'/students/'+student.id+'/guardians'}>Open the full Guardian Access workspace</a>
      </section>
      <GuardianInviteForm schoolId={school.id} studentId={student.id} admission={{selection:query.data.selection,retry}}/>
    </>:<section className="panel">
      <h2>Could not verify the exact enrollment or current guardian access</h2>
      <p role="status">No student details or invitation actions are available until the selected records can be checked.</p>
      <a className="button secondary" href={retry}>Check this guardian setup again</a>
    </section>}
  </HomeworkFrame>;
}
