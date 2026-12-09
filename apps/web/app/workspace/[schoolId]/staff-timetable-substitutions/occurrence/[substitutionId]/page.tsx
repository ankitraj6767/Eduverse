import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {getSubstitutionActions,getSubstitutionContext,getSubstitutionRecord} from '../../../../../../lib/staff-substitution-api';
import {canUseSubstitutionTarget,staffSubstitutionPath,substitutionLabel,substitutionOccurrence,substitutionOptionalCursor} from '../../../../../../lib/staff-substitution-contracts';
import {substitutionId} from '../../../../../../lib/teacher-substitution-capability-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {staffSubstitutionAccess} from '../../access';
import {ChangeTeacherCover} from '../../forms';

export const metadata:Metadata={title:'Exact teacher substitution',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactTeacherSubstitution({params,searchParams}:{
  params:Promise<{schoolId:string;substitutionId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const raw=await params,query=await searchParams;
  const recordId=substitutionId.safeParse(raw.substitutionId),selected=substitutionOccurrence.safeParse(query);
  if(!recordId.success||!selected.success)notFound();
  const {school,token,grants}=await staffSubstitutionAccess(raw.schoolId,'canRead');
  const scope={school:school.id,...selected.data};
  const [context,record,flags]=await Promise.all([
    academicView(getSubstitutionContext(token,scope)),academicView(getSubstitutionRecord(token,scope,recordId.data)),
    grants.canDraft||grants.canPublish?academicView(getSubstitutionActions(token,scope,recordId.data)):null,
  ]);
  const assign=flags&&canUseSubstitutionTarget(grants,record,'ASSIGNED',flags);
  const cancel=flags&&canUseSubstitutionTarget(grants,record,'CANCELLED',flags);
  // Cursors only suggest which occurrence pages to reopen. The exact read above never uses them.
  const coverCursor=substitutionOptionalCursor.safeParse(query.coverAfter);
  const candidateCursor=substitutionOptionalCursor.safeParse(query.candidateAfter);
  const coverAfter=coverCursor.success&&coverCursor.data&&coverCursor.data<record.id?coverCursor.data:undefined;
  const candidateAfter=grants.canDraft&&context.canDraftHere&&candidateCursor.success?candidateCursor.data:undefined;
  const back=staffSubstitutionPath(school.id,scope,undefined,{coverAfter,candidateAfter});
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Manual timetable" title="Exact teacher substitution">
    <p><a href={back}>Back to this dated occurrence</a></p>
    <section className="panel" aria-labelledby="exact-cover-heading">
      <h2 id="exact-cover-heading">{record.candidateLabel}</h2>
      <p>{context.classLabel} · {context.subjectLabel}</p>
      <p>Current timetable: {context.coverOn} · {context.startsAt} to {context.endsAt} ({context.timezone})</p>
      <p>{substitutionLabel[record.state]} · Revision {record.revision} · Substitution {record.id}</p>
      {record.timezone!==context.timezone&&<p>Recorded proposal timezone: {record.timezone}. The hours above show the current timetable, not the original proposal.</p>}
      {!assign&&!cancel&&<p>No change is available for this exact record. Its status, separate reviewer requirement, teacher availability or school schedule may prevent action.</p>}
      {assign&&<ChangeTeacherCover scope={scope} context={context} record={record} target="ASSIGNED"/>}
      {cancel&&<ChangeTeacherCover scope={scope} context={context} record={record} target="CANCELLED"/>}
    </section>
  </HomeworkFrame>;
}
