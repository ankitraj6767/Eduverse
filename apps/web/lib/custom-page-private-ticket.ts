import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {selectionSchema,scopeOf,same,type Selection,type Scope,type Mode} from './custom-page-private-contracts.ts';
const issuer='eduverse-web',audience='eduverse-private-custom-page-v1';
const claims=z.strictObject({binding:z.string().regex(/^[0-9a-f]{64}$/),selection:selectionSchema});
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealPrivatePageTicket(key:Uint8Array,token:string,selection:Selection){
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(claims.parse({binding:binding(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+600).encrypt(key);
}
export async function openPrivatePageTicket(key:Uint8Array,token:string,scope:Scope,mode:Mode,ticket:string){
  if(ticket.length>65_536)return null;
  try{
    const {payload,protectedHeader}=await jwtDecrypt(ticket,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||
      Object.keys(payload).sort().join(',')!=='aud,binding,exp,iat,iss,selection'||payload.iss!==issuer||payload.aud!==audience||
      typeof payload.iat!=='number'||typeof payload.exp!=='number'||!Number.isSafeInteger(payload.iat)||!Number.isSafeInteger(payload.exp)||
      payload.iat<=0||payload.exp<=payload.iat||payload.exp-payload.iat>600)return null;
    const c=claims.parse({binding:payload.binding,selection:payload.selection});
    return c.binding===binding(token)&&c.selection.mode===mode&&same(scopeOf(c.selection),scope)?c.selection:null;
  }catch{return null;}
}
