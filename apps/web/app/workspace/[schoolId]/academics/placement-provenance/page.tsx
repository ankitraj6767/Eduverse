import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {admissionPlacementReturnPath} from '../../../../../lib/academic-placement-entry';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {key} from '../../../../../lib/auth';
import {getPlacementProvenance} from '../../../../../lib/placement-provenance-api';
import {canReadPlacementProvenance,placementProvenanceQuery,recordedInstantLabel} from '../../../../../lib/placement-provenance-contracts';
import {openPlacementProvenance} from '../../../../../lib/placement-provenance-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import styles from './provenance.module.css';

export const metadata:Metadata={title:'Placement provenance',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function RecordedInstant({value}:{value:string}){
  return <time dateTime={value}>{recordedInstantLabel(value)}</time>;
}
export default async function ExactPlacementProvenancePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=placementProvenanceQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!canReadPlacementProvenance(school.permissions))notFound();
  const selection=await openPlacementProvenance(key(),token,school.id,query.data.selection);
  if(!selection)notFound();
  const {admissionReturn,rosterAfter,...scope}=selection;
  const evidence=await academicView(getPlacementProvenance(token,scope));
  const previous='/workspace/'+school.id+'/academics?'+new URLSearchParams({year:scope.year,class:scope.cls,
    ...(rosterAfter?{after:rosterAfter}:{})});
  const caseBack=admissionReturn&&school.permissions.includes('admissions.read')
    ? admissionPlacementReturnPath(school.id,admissionReturn) : null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private academic staff view" title="Placement provenance">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={previous}>Back to selected class</a></p>
    {caseBack&&<p><a className="text-link" href={caseBack} referrerPolicy="no-referrer">Back to this admission case</a></p>}
    <p>These are recorded facts for one selected placement, not evidence of current enrollment, transfer, withdrawal, eligibility or account access. This view makes no changes.</p>
    <section className="panel" aria-labelledby="placement-evidence">
      <h2 id="placement-evidence">Recorded evidence</h2>
      <dl className={styles.evidence}>
        <div><dt>School date</dt><dd><time dateTime={evidence.schoolToday}>{evidence.schoolToday}</time> ({evidence.timezone})</dd></div>
        <div><dt>Academic year window</dt><dd><time dateTime={evidence.academicYearStartsOn}>{evidence.academicYearStartsOn}</time>
          {' to '}<time dateTime={evidence.academicYearEndsOn}>{evidence.academicYearEndsOn}</time></dd></div>
        <div><dt>Placement recorded at</dt><dd><RecordedInstant value={evidence.placementRecordedAt}/></dd></div>
        <div><dt>Outgoing promotion recorded at</dt><dd>{evidence.outgoingPromotionRecordedAt
          ? <RecordedInstant value={evidence.outgoingPromotionRecordedAt}/>
          : 'No outgoing promotion recorded for this placement.'}</dd></div>
      </dl>
      <p>Timestamps show the returned offsets, not browser-local times or effective enrollment dates.</p>
    </section>
  </HomeworkFrame>;
}
