import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {cursorSchema} from './contracts.ts';
import {placementTransitionScope,type PlacementTransitionScope} from './placement-transition-context.ts';

const issuer='eduverse-web',audience='eduverse-placement-transition-context-v1',ttl='8m';
const claims=z.object({actor:z.string().regex(/^[0-9a-f]{64}$/),scope:placementTransitionScope,after:cursorSchema.min(1).optional()});
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealPlacementTransition(key:Uint8Array,token:string,scope:PlacementTransitionScope,after?:string){
  return new EncryptJWT(claims.parse({actor:binding(token),scope,after})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openPlacementTransition(key:Uint8Array,token:string,school:string,selection:string){
  if(typeof selection!=='string'||selection.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(selection,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const data=claims.parse(payload);
    return data.actor===binding(token)&&data.scope.school===school?{scope:data.scope,after:data.after}:null;
  }catch{return null;}
}
