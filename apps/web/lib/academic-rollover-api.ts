import 'server-only';
import {response} from './api';
import {matchesRolloverOfferings,rolloverCapability,rolloverExactReason,rolloverId,rolloverPreview,rolloverScope,rolloverSnapshot,
  type RolloverScope} from './academic-rollover-contracts';

const base=(school:string)=>'/api/v1/schools/'+rolloverId.parse(school);
function exact(raw:RolloverScope,student?:string,expected?:string){
  const {school,sourceYearId,sourceClassId,targetYearId,targetClassId}=rolloverScope.parse(raw);
  const params=new URLSearchParams({targetYearId,targetClassId});
  if(expected!==undefined)params.set('expectedSnapshot',rolloverSnapshot.parse(expected));
  return base(school)+'/academic-years/'+sourceYearId+'/classes/'+sourceClassId+'/rollover-preview'+
    (student?'/students/'+rolloverId.parse(student):'')+'?'+params;
}
export async function getAcademicRolloverCapability(token:string,school:string){
  return rolloverCapability.parse(await(await response(base(school)+'/academic-rollover/capabilities',token)).json());
}
export async function getRolloverPreview(token:string,scope:RolloverScope){
  const preview=rolloverPreview.parse(await(await response(exact(scope),token)).json());
  if(!matchesRolloverOfferings(scope,preview))throw Error('Unexpected exact source and target combinations');
  return preview;
}
export async function explainRolloverLearner(token:string,scope:RolloverScope,student:string,snapshot:string){
  const reason=rolloverExactReason.parse(await(await response(exact(scope,student,snapshot),token)).json());
  if(reason.snapshot!==snapshot)throw Error('Unexpected academic rollover snapshot');
  return reason.reason;
}
