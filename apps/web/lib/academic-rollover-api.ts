import 'server-only';
import {ApiError,response} from './api';
import {calendarDay} from './calendar-event-contracts';
import {matchesRolloverOfferings,rolloverCapability,rolloverExactReason,rolloverId,rolloverPreview,rolloverScope,rolloverSnapshot,
  type RolloverScope} from './academic-rollover-contracts';

const base=(school:string)=>'/api/v1/schools/'+rolloverId.parse(school);
function exact(raw:RolloverScope,student?:string,expected?:string,expectedDay?:string){
  const {school,sourceYearId,sourceClassId,targetYearId,targetClassId}=rolloverScope.parse(raw);
  const params=new URLSearchParams({targetYearId,targetClassId});
  if(expected!==undefined)params.set('expectedSnapshot',rolloverSnapshot.parse(expected));
  if(expectedDay!==undefined)params.set('expectedSchoolDay',calendarDay.parse(expectedDay));
  return base(school)+'/academic-years/'+sourceYearId+'/classes/'+sourceClassId+'/rollover-preview'+
    (student?'/students/'+rolloverId.parse(student):'')+'?'+params;
}
// A valid-looking fragment cannot prove a current capability, cohort or learner result.
export class IncompleteAcademicRolloverRead extends ApiError {
  constructor(){super(502);}
}
async function wholeRolloverJson(reply:Response):Promise<unknown>{
  if(reply.status!==200||reply.headers.has('Content-Range')||
    reply.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    void reply.body?.cancel().catch(()=>{});
    throw new IncompleteAcademicRolloverRead();
  }
  try{return await reply.json();}catch{throw new IncompleteAcademicRolloverRead();}
}
export async function getAcademicRolloverCapability(token:string,school:string){
  return rolloverCapability.parse(await wholeRolloverJson(await response(base(school)+'/academic-rollover/capabilities',token)));
}
export async function getRolloverPreview(token:string,scope:RolloverScope){
  const preview=rolloverPreview.parse(await wholeRolloverJson(await response(exact(scope),token)));
  if(!matchesRolloverOfferings(scope,preview))throw Error('Unexpected exact source and target combinations');
  return preview;
}
export async function explainRolloverLearner(token:string,scope:RolloverScope,student:string,snapshot:string,schoolDay:string){
  const reason=rolloverExactReason.parse(await wholeRolloverJson(await response(exact(scope,student,snapshot,schoolDay),token)));
  if(reason.snapshot!==snapshot)throw Error('Unexpected academic rollover snapshot');
  return reason.reason;
}

export class IncompleteRecordedPromotionRead extends Error {}

// No expectedSnapshot/day: an explicit, fresh observation for this known learner;
// the native endpoint compares the persisted target in one read-only snapshot.
export async function readRecordedRolloverTarget(token:string,scope:RolloverScope,student:string){
  const reply=await response(exact(scope,student),token);
  if(reply.status!==200||reply.headers.has('Content-Range')||
    reply.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    void reply.body?.cancel().catch(()=>{});
    throw new IncompleteRecordedPromotionRead();
  }
  let payload:unknown;
  try{payload=await reply.json();}catch{throw new IncompleteRecordedPromotionRead();}
  const parsed=rolloverExactReason.safeParse(payload);
  if(!parsed.success)throw new IncompleteRecordedPromotionRead();
  return parsed.data.reason==='ALREADY_PROMOTED'?'matching' as const:
    parsed.data.reason==='OTHER_PROMOTION'?'other' as const:'not-matching' as const;
}
