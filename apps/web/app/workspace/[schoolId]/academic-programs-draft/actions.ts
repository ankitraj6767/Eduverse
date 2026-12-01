'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {schoolIdSchema} from '../../../../lib/contracts';
import {ACADEMIC_PROGRAMS_DRAFT,academicProgramsEditContent,samePrograms} from '../../../../lib/academic-programs-draft-contracts';
import {appendAcademicProgramsDraft,readAcademicProgramsDraft} from '../../../../lib/academic-programs-draft-api';
import {openProgramsDraft} from '../../../../lib/academic-programs-draft-ticket';

export type ProgramsDraftResult={kind:'idle'}|{kind:'saved';revision:number}|{kind:'invalid'|'reload'|'uncertain';message:string};

export async function saveReviewedProgramsDraft(rawSchool:unknown,ticket:unknown,rawContent:unknown,confirmed:boolean):Promise<ProgramsDraftResult>{
  const refused:ProgramsDraftResult={kind:'reload',message:'This edit could not be started for the current school and session. Open the saved draft before starting a new edit.'};
  const stale:ProgramsDraftResult={kind:'reload',message:'A newer draft has been saved. Open the saved draft to compare it before starting a new edit.'};
  const uncertain:ProgramsDraftResult={kind:'uncertain',message:'We couldn’t confirm the save. Open the saved draft to check it. This edit was not retried.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return refused;
  const school=schoolIdSchema.safeParse(rawSchool),data=academicProgramsEditContent.safeParse(rawContent);
  if(!school.success)return refused;
  if(!data.success)return {kind:'invalid',message:'Check the required fields, distinct program names and length limits before reviewing again.'};
  let sent=false;
  try{
    const token=await sessionToken();
    if(!token)return refused;
    const revision=await openProgramsDraft(key(),token,school.data,ticket);
    if(revision===null)return refused;
    const member=(await memberships(token)).find(row=>row.id===school.data);
    if(!member?.permissions.includes(ACADEMIC_PROGRAMS_DRAFT))return refused;
    const before=await readAcademicProgramsDraft(token,school.data);
    if(before.revision!==revision)return stale;
    if(samePrograms(data.data,before.draft))return {kind:'invalid',message:'The reviewed content already matches the saved draft. No new revision was created.'};
    sent=true;
    const result=await appendAcademicProgramsDraft(token,school.data,revision,data.data);
    return {kind:'saved',revision:result.revision};
  }catch(cause){
    if(cause instanceof ApiError){
      if(sent&&cause.status===409)return stale;
      if(sent&&[400,413,415].includes(cause.status))
        return {kind:'invalid',message:'The draft was declined. Use single-line plain text without links or contact details, and check the displayed limits.'};
      if([401,403,404].includes(cause.status))return refused;
    }
    return sent?uncertain:refused;
  }
}
