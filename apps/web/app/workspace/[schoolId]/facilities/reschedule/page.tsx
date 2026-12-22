import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {key,sessionToken} from '../../../../../lib/auth';
import {facilityUrl} from '../../../../../lib/facility-contracts';
import {sealFacility} from '../../../../../lib/facility-ticket';
import {facilityTimeText} from '../../../../../lib/facility-time';
import {facilityMoveQuery,facilityMovePath,sameFacilityMoveReview,type FacilityMoveInterval,type FacilityMoveReceipt} from '../../../../../lib/facility-reschedule-contracts';
import {openFacilityMoveAttempt,facilityMoveEpochs,facilityMoveSourceBlocked,finishFacilityMove} from '../../../../../lib/facility-reschedule-ticket';
import {currentFacilityMoveBooker,readFacilityMoveReview,readFacilityMoveReceipt} from '../../../../../lib/facility-reschedule-api';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {FacilityMoveTimeForm,FacilityMoveConfirmForm} from './forms';

export const metadata:Metadata={title:'Reschedule own facility reservation',robots:{index:false,follow:false},referrer:'same-origin',
  formatDetection:{telephone:false,address:false,email:false}};
export const dynamic='force-dynamic';
function Interval({value}:{value:FacilityMoveInterval}){
  return <dl><dt>Starts</dt><dd><time dateTime={value.startsAt}>{facilityTimeText(value.startsAt,value.timezone)}</time></dd>
    <dt>Ends</dt><dd><time dateTime={value.endsAt}>{facilityTimeText(value.endsAt,value.timezone)}</time></dd></dl>;
}
export default async function FacilityMovePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId}=await params,query=facilityMoveQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const attempt=await openFacilityMoveAttempt(key(),token,schoolId,query.data.selection),selection=attempt?.selection;
  if(!attempt||!selection||query.data.check&&selection.kind!=='review')notFound();
  const scope=selection.scope;
  let current=await academicView(currentFacilityMoveBooker(token,scope));if(!current)notFound();
  const back=facilityUrl(scope.school,await sealFacility(key(),token,scope.school,{kind:'reservation-form',action:'book',
    exact:{category:scope.category,facility:scope.facility}}));
  let receipt:FacilityMoveReceipt|null=null,ready=false,failed=false;
  if(selection.kind==='review'){
    if(query.data.check){
      receipt=await readFacilityMoveReceipt(token,scope,selection.review).catch(()=>null);
      failed=!receipt;
    }else{
      const checked=await readFacilityMoveReview(token,scope,selection.review.source,selection.review.target).catch(()=>null);
      const epochs=facilityMoveEpochs(token,scope,selection.review.target);
      ready=!!checked&&sameFacilityMoveReview(selection.review,checked)&&!!epochs&&!!attempt.epochs&&
        epochs[0]===attempt.epochs[0]&&epochs[1]===attempt.epochs[1];failed=!ready;
    }
    current=await currentFacilityMoveBooker(token,scope).catch(()=>null);if(!current||await sessionToken()!==token)notFound();
    if(!query.data.check&&ready){const finalEpochs=facilityMoveEpochs(token,scope,selection.review.target);
      if(current.caps.timezone!==selection.review.target.timezone||!finalEpochs||!attempt.epochs||
        finalEpochs[0]!==attempt.epochs[0]||finalEpochs[1]!==attempt.epochs[1]){ready=false;failed=true;}}
  }
  else if(facilityMoveSourceBlocked(token,scope))failed=true;
  if(await sessionToken()!==token)notFound();
  if(receipt)finishFacilityMove(token,attempt);
  const source=selection.kind==='source'?selection.source:selection.review.source;
  const checkHref=selection.kind==='review'?facilityMovePath(scope.school,query.data.selection,true):null;
  return <HomeworkFrame schoolId={scope.school} schoolName={current.school.displayName} caption="Private staff reservation" title="Reschedule own facility reservation">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to room reservations</a></p>
    <section className="panel" aria-labelledby="facility-move">
      <h2 id="facility-move">{query.data.check?'Exact recorded room reschedule':ready?'Review same-room replacement':'Choose a replacement time'}</h2>
      {failed?<p role="status">{query.data.check?'The exact recorded reschedule could not be verified. It may already be recorded. This check did not change a reservation.':
        'The exact original or reviewed target no longer verifies. No confirmation is available.'}</p>:<>
        <p>Category <code>{scope.category}</code> · Room <code>{scope.facility}</code></p>
        <h3>{selection.kind==='source'?'Originally selected own reservation (previously checked)':'Original reservation'}</h3>
        <Interval value={source}/>
        {selection.kind==='source'?<FacilityMoveTimeForm school={scope.school} selection={query.data.selection}
          schoolToday={current.caps.schoolToday} timezone={current.caps.timezone}/>:
          <><h3>Replacement in the same room</h3><Interval value={selection.review.target}/>
            {receipt?<><p role="status">The exact recorded reschedule is verified.</p>
              <p>{receipt.destinationCancelled?'A cancellation of the replacement has since been recorded.':'No cancellation of the replacement was recorded at this check.'} This is historical evidence, not proof of current availability or an upcoming reservation.</p></>:
              ready&&checkHref&&<><p>Reviewed original revision 0. The server checks current booking authority, exact room and time availability again on confirmation.</p>
                <FacilityMoveConfirmForm school={scope.school} selection={query.data.selection} checkHref={checkHref}/></>}
          </>}
      </>}
      {query.data.check&&checkHref&&<p><a className="button secondary" href={checkHref}>Check this exact recorded reschedule again</a></p>}
      <p>No other room, booking owner, notification or external calendar is changed by this action.</p>
    </section>
  </HomeworkFrame>;
}
