'use server';

import {headers} from 'next/headers';
import {notFound,redirect} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {appOrigin,key} from '../../../../lib/auth';
import {getMyStaffLeaveCapability} from '../../../../lib/my-staff-leave-api';
import {myStaffLeaveReference,myStaffLeaveUrl,type MyStaffLeaveSelection} from '../../../../lib/my-staff-leave-contracts';
import {sealMyStaffLeave} from '../../../../lib/my-staff-leave-ticket';

export async function openKnownOwnLeave(rawSchool:string,data:FormData) {
  if((await headers()).get('origin')!==appOrigin())notFound();
  const {school,token}=await signedSchool(rawSchool);
  if(!(await academicView(getMyStaffLeaveCapability(token,school.id))).canRequest)notFound();
  const input=data.getAll('reference');
  const reference=myStaffLeaveReference.safeParse(input.length===1?input[0]:undefined);
  // Handing off an exact selection says nothing about whether a request exists.
  // Only the subsequent current-authorized own detail GET can return its record.
  const view:MyStaffLeaveSelection=reference.success
    ? {kind:'known-detail',leave:reference.data} : {kind:'known',invalid:true};
  redirect(myStaffLeaveUrl(school.id,await sealMyStaffLeave(key(),token,school.id,view)));
}
