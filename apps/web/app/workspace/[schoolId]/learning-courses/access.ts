import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {academicClasses,academicYears} from '../../../../lib/api';
import {assignedClasses} from '../../../../lib/assigned-class-api';
import {ACADEMICS_READ} from '../../../../lib/contracts';
import {schoolLearningCapability,staffLearningOptions} from '../../../../lib/learning-staff-api';
import {LEARNING_MANAGE,LEARNING_READ,type LearningScope} from '../../../../lib/learning-staff-contracts';

export async function staffLearningAccess(raw:string, write=false) {
  const access=await signedSchool(raw);
  const mayManage=access.school.permissions.includes(LEARNING_MANAGE);
  if(!mayManage&&(write||!access.school.permissions.includes(LEARNING_READ))) notFound();
  const caps=await academicView(schoolLearningCapability(access.token,access.school.id));
  if(!caps.canRead||(write&&!caps.canManage)) notFound();
  return {...access,mayManage:mayManage&&caps.canManage};
}
export async function scopedLearningAccess(scope:LearningScope,write=false) {
  const access=await staffLearningAccess(scope.schoolId,write);
  const options=await academicView(staffLearningOptions(access.token,scope));
  const canManage=access.mayManage&&options.canManage;
  if(write&&!canManage) notFound();
  return {...access,options,canManage};
}
export async function learningClassChoices(access:Awaited<ReturnType<typeof staffLearningAccess>>,yearId?:string) {
  const wide=access.school.permissions.includes(ACADEMICS_READ);
  if(wide) {
    const years=await academicView(academicYears(access.token,access.school.id));
    const year=years.find(({id})=>id===yearId);
    if(yearId&&!year) notFound();
    const choices=year?await academicView(academicClasses(access.token,access.school.id,year.id)):[];
    return {wide,years,choices:choices.map(({id,label,section,yearId:idOfYear})=>
      ({classId:id,yearId:idOfYear,label,section,yearLabel:year!.label}))};
  }
  const assignments=await academicView(assignedClasses(access.token,access.school.id));
  if(yearId&&!assignments.some((row)=>row.yearId===yearId)) notFound();
  return {wide,years:[],choices:yearId?assignments.filter((row)=>row.yearId===yearId):assignments};
}
export function exactLearningAudience(options:{classLabel:string;section:string;yearLabel:string}) {
  return options.classLabel+' · Section '+options.section+' · '+options.yearLabel;
}
