import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {academicYears} from '../../../../lib/api';
import {canManageSubjectGroups,canReadSubjectGroups} from '../../../../lib/subject-group-contracts';

export async function subjectGroupsAccess(schoolId:string,requireManage=false){
  const access=await signedSchool(schoolId);
  const manage=canManageSubjectGroups(access.school.permissions);
  if(!canReadSubjectGroups(access.school.permissions)||(requireManage&&!manage))notFound();
  return {...access,manage};
}
export async function subjectGroupYearAccess(schoolId:string,yearId:string,requireManage=false){
  const access=await subjectGroupsAccess(schoolId,requireManage);
  const year=(await academicView(academicYears(access.token,access.school.id))).find(row=>row.id===yearId);
  if(!year)notFound();
  return {...access,year};
}
