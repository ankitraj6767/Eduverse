import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {cursorSchema} from './contracts.ts';
import {placementTransitionScope,type PlacementTransitionScope} from './placement-transition-context.ts';

const issuer='eduverse-web',audience='eduverse-placement-transition-context-v1',ttl='8m';
const claims=z.object({actor:z.string().regex(/^[0-9a-f]{64}$/),scope:placementTransitionScope,
  after:cursorSchema.min(1).optional(),historyFrom:cursorSchema.optional(),
}).refine(({after,historyFrom})=>after===undefined||historyFrom===undefined);
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
function sealTransitionSelection(key:Uint8Array,token:string,selection:Pick<z.input<typeof claims>,'scope'|'after'|'historyFrom'>){
  return new EncryptJWT(claims.parse({actor:binding(token),...selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export function sealPlacementTransition(key:Uint8Array,token:string,scope:PlacementTransitionScope,after?:string){
  return sealTransitionSelection(key,token,{scope,after});
}
export function sealHistoryPlacementTransition(key:Uint8Array,token:string,scope:PlacementTransitionScope,historyFrom:string){
  return sealTransitionSelection(key,token,{scope,historyFrom:cursorSchema.parse(historyFrom)});
}
export async function openPlacementTransition(key:Uint8Array,token:string,school:string,selection:string){
  if(typeof selection!=='string'||selection.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(selection,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const data=claims.parse(payload);
    if(data.actor!==binding(token)||data.scope.school!==school)return null;
    return {scope:data.scope,after:data.after,historyFrom:data.historyFrom};
  }catch{return null;}
}
