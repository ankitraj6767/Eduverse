'use server';

import {headers} from 'next/headers';
import {redirect,notFound} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {assignedClasses} from '../../../../../lib/assigned-class-api';
import {appOrigin} from '../../../../../lib/auth';
import {ACTIVITY_READ,ACTIVITY_RECORD,activityCategory,activityDateInRange,activityPath,activityScope,type ActivityScope} from '../../../../../lib/class-activity-contracts';
import {activityAccessDenied,putActivityCategory,readActivityDay} from '../../../../../lib/class-activity-api';

export async function recordCategory(raw:ActivityScope,requestedDay:string,requestedCategory:string,form:FormData) {
  if ((await headers()).get('origin')!==appOrigin()) notFound();
  const scope=activityScope.safeParse(raw),category=activityCategory.safeParse(requestedCategory);
  if(!scope.success||!category.success||form.getAll('confirm').length!==1||form.get('confirm')!=='record')notFound();
  const {school,token}=await signedSchool(scope.data.schoolId);
  if(!school.permissions.includes(ACTIVITY_READ)||!school.permissions.includes(ACTIVITY_RECORD))notFound();
  const row=(await academicView(assignedClasses(token,school.id,{requireCompleteResponse:true})))
    .find(({yearId,classId})=>yearId===scope.data.yearId&&classId===scope.data.classId);
  const day=row&&activityDateInRange(requestedDay,row.startsOn,row.endsOn);
  if(!day)notFound();
  const url=activityPath(scope.data,day);
  let outcome='unavailable';
  try {
    const before=await readActivityDay(token,scope.data,day);
    if(!before.categories.includes(category.data)){
      try { await putActivityCategory(token,scope.data,day,category.data); }
      catch(cause) {
        if(activityAccessDenied(cause))throw cause;
        if(cause instanceof ApiError && cause.status===400)outcome='invalid-date';
      }
    }
  }catch(cause){
    if(activityAccessDenied(cause))await academicView(Promise.reject(cause));
    redirect(url+'&notice=unavailable');
  }
  if(outcome==='invalid-date')redirect(url+'&notice=invalid-date');
  // Redirect to a fresh GET. The receipt is only displayed if that request
  // verifies the category on the same scoped day with current authorization.
  redirect(url+'&check='+category.data);
}
