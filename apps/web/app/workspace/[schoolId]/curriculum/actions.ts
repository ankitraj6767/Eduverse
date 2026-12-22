'use server';

import {headers} from 'next/headers';
import {revalidatePath} from 'next/cache';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {curriculumCreateScope,curriculumCreateDraft,curriculumCreateEpoch,validCurriculumDraft,storedCurriculumFields,
  sameCurriculumYear,sealCurriculumCreate,openCurriculumCreate,claimCurriculumCreate,finishCurriculumCreate,
  type CurriculumCreateSelection} from '../../../../lib/curriculum-create-review';
import {currentCurriculumManager,readReviewedCurriculumRecords,submitReviewedCurriculum,recordedCurriculumReceipt,
  definitiveCurriculumRejection} from '../../../../lib/curriculum-reviewed-create-api';

type Review=ReturnType<typeof storedCurriculumFields>;
export type CurriculumState={kind:'idle'|'success'|'error'|'unconfirmed';message?:string}
  |{kind:'review';selection:string;fields:Review;yearLabel:string};
const fail=(message:string):CurriculumState=>({kind:'error',message});
const uncertain:CurriculumState={kind:'unconfirmed',message:'We could not confirm the save. Reload the list before trying again. Do not resend this review.'};
const permission=()=>fail('You do not have permission to change this curriculum.');
const exactValue=(form:FormData,name:string)=>{const values=form.getAll(name);return values.length===1?values[0]:undefined;};

export async function prepareCurriculum(schoolId:string,yearId:string,kind:'term'|'subject',form:FormData):Promise<CurriculumState>{
  if((await headers()).get('origin')!==appOrigin())return fail('Request not permitted.');
  const scope=curriculumCreateScope.safeParse({school:schoolId,year:yearId});
  const draft=curriculumCreateDraft.safeParse(kind==='term'?{kind,fields:{label:exactValue(form,'label'),startsOn:exactValue(form,'startsOn'),endsOn:exactValue(form,'endsOn')}}:
    {kind,fields:{label:exactValue(form,'label'),code:exactValue(form,'code')}});
  if(!scope.success)return fail('Academic year not available.');
  if(!draft.success)return fail(kind==='term'?'Enter a term name and dates within the academic year. The end cannot be before the start.':'Enter a subject name and a valid subject code.');
  const token=await sessionToken();if(!token)return fail('Sign in again before saving.');
  try{
    const year=await currentCurriculumManager(token,scope.data);
    if(!year)return permission();
    const value:CurriculumCreateSelection={scope:scope.data,year,draft:draft.data};
    if(!validCurriculumDraft(value))return fail(kind==='term'?'Enter a term name and dates within the academic year. The end cannot be before the start.':'Enter a valid subject name and code.');
    const epoch=curriculumCreateEpoch(token,value);
    if(!epoch)return fail('An exact creation is unresolved. Check the recorded list before another review.');
    const rows=await readReviewedCurriculumRecords(token,value);
    const expected=storedCurriculumFields(value.draft);
    if(rows.some(row=>expected.kind==='term'?'startsOn' in row&&row.label===expected.label:'code' in row&&row.code===expected.code))
      return fail(kind==='term'?'A term with that name already exists for this year.':'A subject with that code already exists for this year.');
    const current=await currentCurriculumManager(token,scope.data);
    if(!current||!sameCurriculumYear(year,current)||token!==await sessionToken())return fail('The exact school or academic year changed. Review again.');
    return {kind:'review',selection:await sealCurriculumCreate(key(),token,value,epoch),fields:expected,yearLabel:year.label};
  }catch{return fail('The exact school and curriculum could not be verified. No create was submitted.');}
}

export async function saveCurriculum(schoolId:string,yearId:string,kind:'term'|'subject',form:FormData):Promise<CurriculumState>{
  if((await headers()).get('origin')!==appOrigin())return fail('Request not permitted.');
  const scope=curriculumCreateScope.safeParse({school:schoolId,year:yearId});
  const review=exactValue(form,'review');
  if(!scope.success||typeof review!=='string'||exactValue(form,'confirmed')!=='yes')return fail('Review and confirm the exact creation first.');
  const token=await sessionToken();if(!token)return fail('Sign in again before saving.');
  try{
    const attempt=await openCurriculumCreate(key(),token,scope.data,review);
    if(!attempt||attempt.selection.draft.kind!==kind)return fail('The exact review is unavailable or changed. No create was submitted.');
    const selection=attempt.selection,current=await currentCurriculumManager(token,scope.data);
    if(!current||!sameCurriculumYear(selection.year,current)||token!==await sessionToken())return permission();
    if(!claimCurriculumCreate(token,attempt))return fail('An exact creation is unresolved or the review changed. Check the recorded list.');
    let receipt;
    try{receipt=await submitReviewedCurriculum(token,selection);}
    catch(cause){
      if(definitiveCurriculumRejection(cause)){
        finishCurriculumCreate(token,attempt);
        return fail('The exact creation was not accepted. Reload the list and review again.');
      }
      return uncertain;
    }
    if(token!==await sessionToken())return uncertain;
    const records=await readReviewedCurriculumRecords(token,selection);
    const after=await currentCurriculumManager(token,scope.data);
    if(!after||!sameCurriculumYear(selection.year,after)||token!==await sessionToken()||
      !recordedCurriculumReceipt(records,receipt))return uncertain;
    finishCurriculumCreate(token,attempt);
    revalidatePath('/workspace/'+schoolId+'/curriculum');
    revalidatePath('/workspace/'+schoolId+'/timetable');
    return {kind:'success',message:kind==='term'?'Academic term created.':'Subject created.'};
  }catch{return uncertain;}
}
