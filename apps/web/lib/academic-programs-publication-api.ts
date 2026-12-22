import 'server-only';
import {response} from './api';
import {schoolIdSchema} from './contracts';
import {readPrivateProgramsBody} from './academic-programs-draft-api';
import {programsPublicationAction,programsPublicationReceipt,programsPublicationReview,programsPublicationSelection,
  type ProgramsPublicationAction,type ProgramsPublicationSelection} from './academic-programs-publication-contracts';

const path=(id:string)=>'/api/v1/schools/'+schoolIdSchema.parse(id)+'/website/pages/academic-programs/publication';
export async function readProgramsPublication(token:string,id:string) {
  const text=await readPrivateProgramsBody(await response(path(id),token),48*1024);
  return programsPublicationReview.parse(JSON.parse(text));
}
export async function changeProgramsPublication(token:string,id:string,action:ProgramsPublicationAction,review:ProgramsPublicationSelection) {
  const change=programsPublicationAction.parse(action),exact=programsPublicationSelection.parse(review);
  const text=await readPrivateProgramsBody(await response(path(id)+'/'+change,token,exact,'PUT'),256);
  // Do not let duplicate properties become a plausible mutation receipt.
  const parts=text.trim().replace(/^\{([\s\S]*)\}$/,'$1').split(',').map(part=>part.trim());
  if(parts.length!==2||!parts.some(part=>/^"publicationRevision"\s*:\s*[1-9][0-9]{0,15}$/.test(part))||
    !parts.some(part=>/^"publishedDraftRevision"\s*:\s*(?:null|[1-9][0-9]{0,15})$/.test(part)))throw Error('Invalid publication receipt');
  return programsPublicationReceipt.parse(JSON.parse(text));
}
