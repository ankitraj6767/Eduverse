import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {key,sessionToken} from '../../../../../lib/auth';
import {exactActiveMemberConferenceReservation} from '../../../../../lib/member-conference-api';
import {memberConferenceUrl} from '../../../../../lib/member-conference-contracts';
import {openMemberConference,sealMemberConference} from '../../../../../lib/member-conference-ticket';
import {availableMoveSlots,currentConferenceGuardian,readConferenceMove} from '../../../../../lib/conference-reschedule-api';
import {moveBasic,moveScope,moveQuery,moveUrl,sameScope,sameMoveBasis,sameMoveCoordinates,sameMoveSlot,
  type MoveBasic,type MoveSlot,type MoveReview} from '../../../../../lib/conference-reschedule-contracts';
import {openConferenceMove,sealConferenceMove,conferenceMoveEpochs,conferenceMoveBlocked,finishConferenceMove} from '../../../../../lib/conference-reschedule-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {ConferenceMoveForm} from './form';

export const metadata:Metadata={title:'Reschedule own conference reservation',robots:{index:false,follow:false},
  referrer:'same-origin',formatDetection:{telephone:false,address:false,email:false}};
export const dynamic='force-dynamic';
const PAGE=24;
function originalItem(r:MoveBasic):MoveBasic{
  return moveBasic.parse({id:r.id,label:r.label,facilitatorLabel:r.facilitatorLabel,startsAt:r.startsAt,endsAt:r.endsAt,timezone:r.timezone});
}
function SlotDetails({item}:{item:MoveSlot}){
  return <dl><div><dt>Conference</dt><dd><bdi>{item.label}</bdi></dd></div>
    <div><dt>Facilitator</dt><dd><bdi>{item.facilitatorLabel}</bdi></dd></div>
    <div><dt>School-local date and time</dt><dd><time dateTime={item.startsAt}>{item.serviceOn} {item.localStart}</time> to <time dateTime={item.endsAt}>{item.localEnd}</time></dd></div>
    <div><dt>School time zone</dt><dd>{item.timezone}</dd></div></dl>;
}
function ReviewTimes({review}:{review:MoveReview}){
  return <><section aria-labelledby="original-reservation"><h3 id="original-reservation">Original reservation</h3><SlotDetails item={review.source}/></section>
    <section aria-labelledby="replacement-reservation"><h3 id="replacement-reservation">Replacement time</h3><SlotDetails item={review.target}/></section></>;
}
export default async function RescheduleOwnConference({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=moveQuery.safeParse(await searchParams);if(!query.success)notFound();
  const schoolId=(await params).schoolId,token=await sessionToken();if(!token)redirect('/workspace');
  const selection=await openMemberConference(key(),query.data.selection,token,schoolId);
  if(selection?.kind!=='reservation-status')notFound();
  const parsed=moveScope.safeParse({school:schoolId,child:selection.child,booking:selection.booking,childAfter:selection.childAfter,
    slotsAfter:selection.slotsAfter,ownAfter:selection.ownAfter});
  if(!parsed.success)notFound();const scope=parsed.data;
  let current=await academicView(currentConferenceGuardian(token,scope));if(!current)notFound();
  const back=memberConferenceUrl(scope.school,await sealMemberConference(key(),token,scope.school,{
    kind:'child',child:scope.child,childAfter:scope.childAfter,slotsAfter:scope.slotsAfter,ownAfter:scope.ownAfter}));
  let choices:{item:MoveSlot;href:string}[]|null=null,review:MoveReview|null=null,confirmation:string|null=null,checkHref:string|null=null,failed=false;
  const blocked=conferenceMoveBlocked(token,scope.school,scope.child,'cancel',scope.booking);
  const choice=query.data.choice?await openConferenceMove(key(),token,schoolId,query.data.choice):null;
  if(query.data.choice&&(!choice||!sameScope(scope,choice.scope)))notFound();
  if(query.data.check){
    if(choice?.kind!=='review')notFound();
    const exact=await readConferenceMove(token,scope,choice.review.target.id).catch(()=>null);
    current=await currentConferenceGuardian(token,scope).catch(()=>null);if(!current||await sessionToken()!==token)notFound();
    if(exact&&sameMoveBasis(choice.review,exact)&&exact.recordedReceipt){review=exact;finishConferenceMove(token,choice);}
    else failed=true;
  }else if(blocked){
    failed=true;
  }else{
    if(choice&&choice.kind!=='choice')notFound();
    const original=await exactActiveMemberConferenceReservation(token,scope.school,scope.child,scope.booking).catch(()=>null);
    const source=original?.active&&original.canCancel?(()=>{try{return originalItem(original);}catch{return null;}})():null;
    if(source){
      const rows=await availableMoveSlots(token,scope).catch(()=>null);
      if(rows){
        const visible=rows.slice(0,PAGE);
        if(choice?.kind==='choice'){
          const target=visible.find(v=>sameMoveSlot(v,choice.target));
          const epochs=target?conferenceMoveEpochs(token,scope,target.id):null;
          if(target&&epochs&&sameMoveCoordinates(source,choice.source)&&source.id===choice.source.id){
            const exact=await readConferenceMove(token,scope,target.id).catch(()=>null);
            // A display-label match is not authority. Only the native exact
            // same-class/year/facilitator review may enable confirmation.
            if(exact&&sameMoveCoordinates(exact.source,source)&&sameMoveSlot(exact.target,target)&&!exact.recordedReceipt){
              confirmation=await sealConferenceMove(key(),token,{kind:'review',scope,review:exact},epochs).catch(()=>null);
              if(confirmation){
                review=exact;
                const freshSelection=await sealMemberConference(key(),token,schoolId,{kind:'reservation-status',
                  child:scope.child,booking:scope.booking,childAfter:scope.childAfter,slotsAfter:scope.slotsAfter,ownAfter:scope.ownAfter});
                checkHref=moveUrl(schoolId,freshSelection,confirmation,true);
              }
            }
          }
          failed=!review;
        }else{
          // Existing linked child's bounded available page only. A matching
          // display label narrows choices, but does not prove educator identity.
          choices=await Promise.all(visible.filter(v=>v.facilitatorLabel===source.facilitatorLabel&&!conferenceMoveBlocked(token,scope.school,scope.child,'book',v.id)).map(async item=>({
            item,href:moveUrl(schoolId,query.data.selection,await sealConferenceMove(key(),token,{kind:'choice',scope,source,target:item})),
          })));
        }
      }else failed=true;
    }else failed=true;
    current=await currentConferenceGuardian(token,scope).catch(()=>null);if(!current||await sessionToken()!==token)notFound();
  }
  if(await sessionToken()!==token)notFound();
  if(confirmation&&review&&(conferenceMoveBlocked(token,scope.school,scope.child,'cancel',scope.booking)||
    conferenceMoveBlocked(token,scope.school,scope.child,'book',review.target.id))){
    confirmation=null;review=null;checkHref=null;failed=true;
  }
  return <HomeworkFrame schoolId={schoolId} schoolName={current.school.displayName} caption="Private school portal" title="Reschedule conference reservation">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to this child’s conferences</a></p>
    <section className="panel" aria-labelledby="reschedule-review">
      <h2 id="reschedule-review">{query.data.check?'Check exact recorded move':review?'Review exact conference reschedule':'Choose a replacement time'}</h2>
      {failed?<p role="status">{query.data.check?'The exact recorded move could not be verified. It may already be recorded. No reservation change was submitted by this check.':
        blocked?'An exact conference change is unresolved for this original reservation. Check recorded evidence only; no confirmation is available.':
        'The original reservation or selected replacement could not be verified. No confirmation is available.'}</p>:<>
        {(review||choices)&&<p><strong>Linked child:</strong> <bdi>{current.child.displayName}</bdi></p>}
        {review&&<><ReviewTimes review={review}/>
          {review.recordedReceipt?<><p role="status">The exact recorded reschedule is verified.</p>
            <p>{review.recordedReceipt.destinationCancelled?'A cancellation of the replacement has since been recorded.':'No cancellation of the replacement was recorded at this check.'} This is historical evidence, not proof of a current or upcoming appointment.</p></>:
            <p>Both times were reviewed by the server for this exact linked child and same booked facilitator, class and academic year. Availability is checked again on confirmation.</p>}
        </>}
        {choices&&<><p>Choose from the current available page for this linked child. Only a native exact meeting-scope review can confirm a valid replacement.</p>
          {choices.length?<ul className="academic-list">{choices.map(({item,href})=><li key={item.id}><div><SlotDetails item={item}/>
            <a className="button secondary" href={href}>Review replacement time</a></div></li>)}</ul>:
            <p>No matching display-label time appears on this page. Return to this child’s conferences to check other available pages.</p>}</>}
        {confirmation&&checkHref&&<ConferenceMoveForm key={confirmation} school={schoolId} ticket={confirmation} checkHref={checkHref}/>}
      </>}
      <p>No meeting notification, email or external calendar event is sent.</p>
      {query.data.check&&<p><a className="text-link" href={moveUrl(schoolId,query.data.selection,query.data.choice,true)}>Check this exact recorded move again</a></p>}
    </section>
  </HomeworkFrame>;
}
