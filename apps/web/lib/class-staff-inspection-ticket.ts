import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {classStaffCursor,type ClassStaffScope} from './class-staff-inspection-contracts.ts';

const issuer='eduverse-web',audience='eduverse-class-staff-page';
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.object({page:classStaffCursor,binding:z.string().regex(/^[a-f0-9]{64}$/)});

export async function sealClassStaffCursor(key:Uint8Array,token:string,scope:ClassStaffScope,after:string){
  const data=claims.parse({page:{scope,after},binding:binding(token)});
  return new EncryptJWT(data).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}

export async function openClassStaffCursor(key:Uint8Array,token:string,scope:ClassStaffScope,raw:string){
  if(raw.length>4096)return null;
  try{
    const {payload}=await jwtDecrypt(raw,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const data=claims.parse(payload);
    return data.binding===binding(token)&&data.page.scope.school===scope.school&&data.page.scope.year===scope.year&&
      data.page.scope.cls===scope.cls?data.page.after:null;
  }catch{return null;}
}
