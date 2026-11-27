import 'server-only';
import {response} from './api';
import {canUseStaffTerminology,DEFAULT_STAFF_TERMINOLOGY,effectiveAcademicTerminology,sameStaffTerminologyProfile,staffTerminologyConfig,staffTerminologyView,
  terminologySchoolId,type StaffTerminologyConfig} from './staff-terminology-contracts';

const path=(school:string)=>'/api/v1/schools/'+terminologySchoolId.parse(school)+'/staff-terminology';
export async function getStaffTerminology(token:string,school:string){
  const res=await response(path(school),token);
  if(res.status!==200)throw Error('Staff terminology unavailable');
  return staffTerminologyView.parse(await res.json());
}
export async function writeStaffTerminology(token:string,school:string,raw:StaffTerminologyConfig){
  const input=staffTerminologyConfig.parse(raw);
  const res=await response(path(school),token,input,'PUT');
  const row=staffTerminologyView.parse(await res.json());
  if(res.status!==200||row.revision!==input.expectedRevision+1||row.schoolLocale!==input.expectedSchoolLocale||
    !sameStaffTerminologyProfile(input,row.profile))throw Error('Exact terminology update not confirmed');
  return row;
}
// Advisory, staff academic presentation only. Failure never grants a label or blocks existing academic records.
export async function academicTerminologyLabels(token:string,school:string,permissions:string[]){
  if(!canUseStaffTerminology(permissions))return DEFAULT_STAFF_TERMINOLOGY;
  try{return effectiveAcademicTerminology(await getStaffTerminology(token,school));}
  catch{return DEFAULT_STAFF_TERMINOLOGY;}
}
