import 'server-only';
import {decodeJwt} from 'jose';
import {platformAccessSchema} from './platform-contracts';
import {ownerRotationEndpoint,verifyOwnerRotationReview,verifyOwnerRotationReceipt,
  type OwnerRotationScope,type OwnerRotationSelection} from './reviewed-owner-rotation-contracts';

export function rotationActor(token:string){
  // This value is only used to verify the deterministic receipt ID. The
  // native service validates the bearer role and allowlist on every request.
  const sub=decodeJwt(token).sub;
  if(typeof sub!=='string'||!sub||[...sub].some(c=>c==='\u0000'||(c.length===1&&/[\ud800-\udfff]/.test(c))))return null;
  return sub;
}
async function exactResponse(path:string,token:string,body?:unknown){
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['https:','http:'].includes(base.protocol))throw Error('Invalid API origin');
  return fetch(new URL(path,base.origin),{method:body?'POST':'GET',headers:{Accept:'application/json',
    Authorization:'Bearer '+token,...(body?{'Content-Type':'application/json'}:{})},cache:'no-store',redirect:'error',
    signal:AbortSignal.timeout(8000),body:body?JSON.stringify(body):undefined});
}
const privateCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
async function exactJson(r:Response,allowed:number[],max=8192){
  const cache=r.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase())??[],unique=new Set(cache);
  const age=r.headers.get('age'),encoding=r.headers.get('content-encoding'),length=r.headers.get('content-length');
  const fail=()=>Error('Unverified owner rotation response');
  if(!allowed.includes(r.status)||r.redirected||r.headers.has('content-range')||!unique.has('no-store')||
    unique.size!==cache.length||cache.some(v=>!privateCache.has(v))||(age!==null&&age!=='0')||
    (encoding!==null&&encoding.trim().toLowerCase()!=='identity')||
    (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))){
    void r.body?.cancel().catch(()=>{});throw fail();
  }
  const reader=r.body?.getReader(),buffer=new Uint8Array(max);let size=0;
  try{
    if(reader)for(;;){const {done,value}=await reader.read();if(done)break;
      if(value.byteLength>max-size)throw fail();buffer.set(value,size);size+=value.byteLength;}
    if(length!==null&&Number(length)!==size)throw fail();
    // Exact 404 supplies no historical proof; native error content is not a
    // receipt and is never surfaced, parsed, or treated as current state.
    if(r.status===404)return null;
    if(!reader||!/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(r.headers.get('content-type')?.trim()??''))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(buffer.subarray(0,size));
    const parsed:unknown=JSON.parse(raw),objects:Set<string>[]=[],property=/\s*:/y;
    for(const match of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(match[0]==='{'){objects.push(new Set());continue;}
      if(match[0]==='}'){objects.pop();continue;}
      property.lastIndex=match.index+match[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(match[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();fields.add(name);
    }
    return parsed;
  }finally{if(reader){await reader.cancel().catch(()=>{});reader.releaseLock();}}
}
export async function currentRotationOperator(token:string){
  // Existing platform/access returns the explicit single capability.
  const access=platformAccessSchema.strict().parse(await exactJson(await exactResponse('/api/v1/platform/access',token),[200]));
  return access.canProvision&&rotationActor(token)!==null;
}
export async function readOwnerRotationReview(token:string,scope:OwnerRotationScope){
  return verifyOwnerRotationReview(await exactJson(await exactResponse(ownerRotationEndpoint(scope)+'/rotation-review',token),[200]),scope);
}
export async function readOwnerRotationReceipt(token:string,scope:OwnerRotationScope,operation:string,actor:string){
  const r=await exactResponse(ownerRotationEndpoint(scope)+'/rotation-receipt/'+operation,token);
  if(r.status===404){
    // Only a complete private, noncached native response can mean no
    // exact receipt. Never turn an auth failure or arbitrary transport
    // uncertainty into permission to submit a new mutation.
    await exactJson(r,[404]);return null;
  }
  return verifyOwnerRotationReceipt(await exactJson(r,[200]),scope,operation,actor);
}
export async function submitOwnerRotation(token:string,selection:OwnerRotationSelection){
  const r=await exactResponse(ownerRotationEndpoint(selection.scope)+'/reviewed-rotation',token,{
    operationId:selection.operation,expectedExpiresAt:selection.review.expiresAt,expectedState:selection.review.state,email:selection.email});
  if(r.status!==201){void r.body?.cancel().catch(()=>{});return {status:r.status,body:null};}
  return {status:r.status,body:await exactJson(r,[201]).catch(()=>null)};
}
