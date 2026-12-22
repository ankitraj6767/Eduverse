'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {schoolIdSchema} from '../../../../lib/contracts';
import {readProgramsPublication,changeProgramsPublication} from '../../../../lib/academic-programs-publication-api';
import {ACADEMIC_PROGRAMS_PUBLISH,selectProgramsPublication} from '../../../../lib/academic-programs-publication-contracts';
import {openProgramsPublication} from '../../../../lib/academic-programs-publication-ticket';

export type ProgramsPublicationResult={kind:'idle'|'reload'|'uncertain'|'published'|'withdrawn'};
export async function applyReviewedProgramsPublication(rawSchool:unknown,ticket:unknown,
  _previous:ProgramsPublicationResult,form:FormData):Promise<ProgramsPublicationResult>{
  const reload={kind:'reload'} as const,uncertain={kind:'uncertain'} as const;
  if((await headers()).get('origin')!==appOrigin()||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return reload;
  const parsed=schoolIdSchema.safeParse(rawSchool);
  if(!parsed.success)return reload;
  const school=parsed.data;
  let sent=false,received=false;
  try{
    const token=await sessionToken();
    if(!token)return reload;
    const selection=await openProgramsPublication(key(),token,school,ticket);
    if(!selection)return reload;
    const member=(await memberships(token,{requireCompleteResponse:true})).find(row=>row.id===school);
    if(!member?.permissions.includes(ACADEMIC_PROGRAMS_PUBLISH))return reload;
    const {action,review}=selection;
    const current=selectProgramsPublication(await readProgramsPublication(token,school),action);
    if(!current||current.expectedPublicationRevision!==review.expectedPublicationRevision||
      current.expectedDraftRevision!==review.expectedDraftRevision)return reload;
    sent=true;
    const receipt=await changeProgramsPublication(token,school,action,review);
    received=true;
    const resultingDraft=action==='publish'?review.expectedDraftRevision:null;
    if(receipt.publicationRevision!==review.expectedPublicationRevision+1||receipt.publishedDraftRevision!==resultingDraft)return uncertain;
    const after=await readProgramsPublication(token,school);
    if(after.publicationRevision!==receipt.publicationRevision||after.publishedDraftRevision!==resultingDraft)return uncertain;
    return {kind:action==='publish'?'published':'withdrawn'};
  }catch(cause){
    if(!sent||(!received&&cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status)))return reload;
    return uncertain;
  }
}
