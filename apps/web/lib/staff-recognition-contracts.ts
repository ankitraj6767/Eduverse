import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';

export const RECOGNITION_READ='recognition.records.read';
export const RECOGNITION_DRAFT='recognition.draft';
export const RECOGNITION_REVIEW='recognition.review';
export const RECOGNITION_PUBLISH='recognition.publish';
export const RECOGNITION_GRANTS=[RECOGNITION_READ,RECOGNITION_DRAFT,RECOGNITION_REVIEW,RECOGNITION_PUBLISH];
export const RECOGNITION_PAGE=20;
export const recognitionId=z.uuid().transform(id=>id.toLowerCase());
export const recognitionScope=z.object({schoolId:recognitionId,studentId:recognitionId});
const plain=(max:number)=>z.string().max(max).refine(value=>!/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(value))
  .transform(value=>value.trim()).pipe(z.string().min(1));
export const staffRecognitionCapability=z.object({
  canRead:z.boolean(),canDraft:z.boolean(),canReview:z.boolean(),canPublish:z.boolean(),
  schoolToday:calendarDay,titleGuidance:plain(300),
});
export const recognitionPlacement=z.object({
  academicYearId:recognitionId,academicYearLabel:plain(100),classLabel:plain(100),section:z.string().max(80),
});
export const recognitionDraftContext=z.object({placements:z.array(recognitionPlacement).max(20)
  .refine(rows=>new Set(rows.map(row=>row.academicYearId)).size===rows.length)});
export const recognitionActionFlags=z.object({
  canApprove:z.boolean(),canDecline:z.boolean(),canRelease:z.boolean(),canWithdraw:z.boolean(),
});
export const recognitionKind=z.enum(['ACADEMIC','SPORT','ARTS','SERVICE','TEAMWORK','OTHER_POSITIVE']);
export const recognitionKindLabel={ACADEMIC:'Academic',SPORT:'Sport',ARTS:'Arts',SERVICE:'Service',TEAMWORK:'Teamwork',OTHER_POSITIVE:'Other positive achievement'};
export const recognitionState=z.enum(['DRAFT','APPROVED','DECLINED','RELEASED','WITHDRAWN']);
export const recognitionStateLabel={DRAFT:'Draft',APPROVED:'Approved',DECLINED:'Declined',RELEASED:'Released privately',WITHDRAWN:'Withdrawn'};
export const recognitionTarget=z.enum(['APPROVED','DECLINED','RELEASED','WITHDRAWN']);
const revision=z.number().int().min(0).max(3);
const stateRevision={DRAFT:0,APPROVED:1,DECLINED:1,RELEASED:2,WITHDRAWN:3};
const previous={APPROVED:'DRAFT',DECLINED:'DRAFT',RELEASED:'APPROVED',WITHDRAWN:'RELEASED'} as const;
const capability={APPROVED:'canApprove',DECLINED:'canDecline',RELEASED:'canRelease',WITHDRAWN:'canWithdraw'} as const;
const receipt={id:recognitionId,state:recognitionState,revision};
export const recognitionReceipt=z.object(receipt).refine(row=>stateRevision[row.state]===row.revision);
export const staffRecognitionRow=z.object({
  ...receipt,
  kind:recognitionKind,title:plain(100),academicYearLabel:plain(100),classLabel:plain(100),
  section:z.string().max(80),recordedOn:calendarDay,releasedOn:calendarDay.nullable(),
}).refine(row=>stateRevision[row.state]===row.revision&&
  (row.state==='RELEASED'||row.state==='WITHDRAWN'?row.releasedOn!==null:row.releasedOn===null));
export const recognitionDraftInput=z.object({academicYearId:recognitionId,kind:recognitionKind,title:plain(100)});
export const recognitionStateInput=z.object({state:recognitionTarget,expectedRevision:revision})
  .refine(body=>body.expectedRevision===stateRevision[previous[body.state]]);
export const recognitionKnownRevision=z.enum(['0','1','2']).transform(Number);

export type RecognitionScope=z.output<typeof recognitionScope>;
export type RecognitionPlacement=z.output<typeof recognitionPlacement>;
export type RecognitionRow=z.output<typeof staffRecognitionRow>;
export type RecognitionReceipt=z.output<typeof recognitionReceipt>;
export type RecognitionDraft=z.output<typeof recognitionDraftInput>;
export type RecognitionTarget=z.output<typeof recognitionTarget>;
export type RecognitionUpdate=z.output<typeof recognitionStateInput>;
export type RecognitionCapability=z.output<typeof staffRecognitionCapability>;
export type RecognitionActionFlags=z.output<typeof recognitionActionFlags>;

export function recognitionGrants(permissions:string[],caps:RecognitionCapability){
  return {canRead:caps.canRead&&permissions.includes(RECOGNITION_READ),canDraft:caps.canDraft&&permissions.includes(RECOGNITION_DRAFT),
    canReview:caps.canReview&&permissions.includes(RECOGNITION_REVIEW),canPublish:caps.canPublish&&permissions.includes(RECOGNITION_PUBLISH)};
}
export function recognitionTransitions(grants:Pick<RecognitionCapability,'canReview'|'canPublish'>,review:RecognitionRow|null,actions:RecognitionActionFlags|null){
  const targets=recognitionTarget.options.filter(target=>needsReview(target)?grants.canReview:grants.canPublish);
  if(!review)return targets;
  return targets.filter(target=>review.state===previous[target]&&actions?.[capability[target]]===true);
}
export const needsReview=(target:RecognitionTarget)=>target==='APPROVED'||target==='DECLINED';
export const expectedState=(target:RecognitionTarget)=>previous[target];
export function sameRecognitionReview(a:RecognitionRow,b:RecognitionRow){
  return a.id===b.id&&a.kind===b.kind&&a.title===b.title&&a.state===b.state&&a.revision===b.revision&&
    a.academicYearLabel===b.academicYearLabel&&a.classLabel===b.classLabel&&a.section===b.section&&
    a.recordedOn===b.recordedOn&&a.releasedOn===b.releasedOn;
}
export function sameRecognitionPlacement(a:RecognitionPlacement,b:RecognitionPlacement){
  return a.academicYearId===b.academicYearId&&a.academicYearLabel===b.academicYearLabel&&a.classLabel===b.classLabel&&a.section===b.section;
}
export function staffRecognitionPath(raw:RecognitionScope,record?:string,after?:string){
  const {schoolId,studentId}=recognitionScope.parse(raw);
  const path='/workspace/'+schoolId+'/students/'+studentId+'/recognition'+(record?'/'+recognitionId.parse(record):'');
  return after?path+'?'+new URLSearchParams({after:recognitionId.parse(after)}):path;
}
export function knownRecognitionPath(school:string){
  return '/workspace/'+recognitionId.parse(school)+'/staff-recognition';
}
