'use server';
import {headers} from 'next/headers';
import {redirect} from 'next/navigation';
import {signedSchool} from '../../../../../lib/academic-view';
import {appOrigin} from '../../../../../lib/auth';
import {ApiError} from '../../../../../lib/api';
import {canInspectClassStaff,classStaffAccount,classStaffPath,classStaffScope,type ExactClassStaffInspection} from '../../../../../lib/class-staff-inspection-contracts';
import {readExactClassStaff} from '../../../../../lib/class-staff-inspection-api';

export type ClassStaffCheck={kind:'idle'}|{kind:'invalid'|'unavailable';message:string}|
  {kind:'verified';subject:string;record:ExactClassStaffInspection};
const invalid:ClassStaffCheck={kind:'invalid',message:'Enter one exact account identifier. No account was checked.'};
const unavailable:ClassStaffCheck={kind:'unavailable',message:'The exact account and class assignment could not be verified. No assignment status is shown.'};

export async function inspectKnownClassStaff(rawSchool:string,rawYear:string,rawClass:string,form:FormData):Promise<ClassStaffCheck>{
  if((await headers()).get('origin')!==appOrigin()||form.getAll('subject').length!==1)return invalid;
  const scope=classStaffScope.safeParse({school:rawSchool,year:rawYear,cls:rawClass});
  const subject=classStaffAccount.safeParse(form.get('subject'));
  if(!scope.success||!subject.success)return invalid;
  const {school,token}=await signedSchool(scope.data.school);
  // Replace a retained private page if its manager authorization has changed.
  if(!canInspectClassStaff(school.permissions)||school.id!==scope.data.school)redirect(classStaffPath(scope.data));
  try{
    const record=await readExactClassStaff(token,scope.data,subject.data);
    return {kind:'verified',subject:subject.data,record};
  }catch(cause){
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    if(cause instanceof ApiError&&cause.status===403)redirect(classStaffPath(scope.data));
    return unavailable;
  }
}
