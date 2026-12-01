import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {academicClasses,academicYears,ApiError} from '../../../../lib/api';
import {assignedClasses} from '../../../../lib/assigned-class-api';
import {ACADEMICS_READ} from '../../../../lib/contracts';
import {staffConferenceCapabilities} from '../../../../lib/staff-conference-api';
import {CONFERENCE_ASSIGNED,CONFERENCE_GRANTS,CONFERENCE_MANAGE,type StaffConferenceScope} from '../../../../lib/staff-conference-contracts';

export async function staffConferenceAccess(schoolId:string){
  const access=await signedSchool(schoolId);
  const permissions=access.school.permissions;
  if(!CONFERENCE_GRANTS.some(grant=>permissions.includes(grant)))notFound();
  const caps=await academicView(staffConferenceCapabilities(access.token,access.school.id));
  const broad=permissions.includes(CONFERENCE_MANAGE)&&caps.canPlanForOthers;
  if(!broad&&!permissions.includes(CONFERENCE_ASSIGNED))notFound();
  return {...access,canManageReservations:broad,hasCatalogue:broad&&permissions.includes(ACADEMICS_READ),timezone:caps.timezone};
}
type Access=Awaited<ReturnType<typeof staffConferenceAccess>>;
export async function conferenceChoices(access:Access,yearId?:string){
  const {token,school,hasCatalogue}=access;
  if(!hasCatalogue){
    const assignments=await academicView(assignedClasses(token,school.id));
    const choices=yearId?assignments.filter(row=>row.yearId===yearId):assignments;
    if(yearId&&!choices.length)notFound();
    return {years:[],choices:choices.map(row=>({...row,canSelfPlan:true}))};
  }
  // For catalogue-authorized managers, own assignments only decide whether self-planning is available.
  // The exact class catalogue and conference endpoint still verify the independent management lane.
  const assignments=await academicView(assignedClasses(token,school.id).catch((cause:unknown)=>{
    if((cause instanceof ApiError&&[502,503,504].includes(cause.status))||
      (cause instanceof DOMException&&cause.name==='TimeoutError'))return null;
    throw cause;
  }));
  const years=await academicView(academicYears(token,school.id));
  const year=years.find(item=>item.id===yearId);
  if(yearId&&!year)notFound();
  if(!year)return {years,choices:[]};
  const visible=await academicView(academicClasses(token,school.id,year.id));
  return {years,choices:visible.filter(item=>item.yearId===year.id).map(({id,label,section})=>({
    classId:id,label,section,yearId:year.id,yearLabel:year.label,startsOn:year.startsOn,endsOn:year.endsOn,
    canSelfPlan:assignments?.some(row=>row.classId===id&&row.yearId===year.id)??null,
  }))};
}
export async function exactConferenceClass(access:Access,scope:StaffConferenceScope){
  if(access.school.id!==scope.school)notFound();
  const {choices}=await conferenceChoices(access,scope.year);
  const exact=choices.find(row=>row.yearId===scope.year&&row.classId===scope.cls);
  if(!exact)notFound();
  return exact;
}
