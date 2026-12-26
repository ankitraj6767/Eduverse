import 'server-only';
import {z} from 'zod';
import {memberships} from './api';
import {sessionToken} from './auth';
import {privatePageActor,privatePagesEnabled} from './custom-page-private-api';
import {scopeSchema,modeSchema,pageKey,type Mode} from './custom-page-private-contracts';
import {customPublicSchoolSlug} from './custom-public-page-contracts';

export const chooserSchoolId=scopeSchema.shape.school;
export const knownCustomPageChoice=z.strictObject({school:chooserSchoolId,page:pageKey,mode:modeSchema});
export function customPageChooserModes(permissions:readonly string[]):Mode[]{
  const modes:Mode[]=[];
  if(permissions.includes('website.custom-pages.draft'))modes.push('draft');
  if(permissions.includes('website.custom-pages.publish'))modes.push('review');
  return modes;
}

/** A chooser never reads or proves a native page or native module setting. */
export async function currentCustomPageChooser(token:string,school:string){
  try{
    if(!privatePagesEnabled()||!chooserSchoolId.safeParse(school).success||
      token!==await sessionToken()||!privatePageActor(token))return null;
    const rows=await memberships(token,{requireCompleteResponse:true});
    if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length)return null;
    const exact=rows.filter(row=>row.id===school);
    if(exact.length!==1||!customPublicSchoolSlug.safeParse(exact[0]!.slug).success||
      token!==await sessionToken())return null;
    const member=exact[0]!,modes=customPageChooserModes(member.permissions);
    if(!modes.length||new Set(member.permissions).size!==member.permissions.length)return null;
    return {id:member.id,displayName:member.displayName,modes};
  }catch{return null;}
}
