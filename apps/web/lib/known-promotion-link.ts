import {z} from 'zod';
import {canReadPlacementProvenance,placementProvenancePath,placementProvenanceQuery} from './placement-provenance-contracts.ts';
import {openPlacementProvenanceWithExpiry} from './placement-provenance-ticket.ts';

const timestamp=z.iso.datetime({offset:true});
const projection=z.strictObject({promotionRecordedAt:timestamp.nullable()});
export type PromotionLinkResult={kind:'unavailable'}|{kind:'observed',promotionRecordedAt:string|null,deadline:number,remainingMs:number};
const unavailable:PromotionLinkResult={kind:'unavailable'};
type Membership={id:string,permissions:readonly string[]};
type Dependencies={
  origin:()=>string;
  requestOrigin:()=>Promise<string|null>;
  key:()=>Uint8Array;
  currentToken:()=>Promise<string|null>;
  memberships:(token:string)=>Promise<Membership[]>;
  read:(path:string,token:string)=>Promise<Response>;
};
function selectionFromLink(raw:string,school:string,origin:string){
  if(typeof raw!=='string'||raw.length>2200||!raw.startsWith(origin+'/'))return null;
  try{
    const url=new URL(raw);
    if(url.origin!==origin||url.username||url.password||url.hash||
      url.pathname!==new URL(placementProvenancePath(school,'placeholder'),origin).pathname)return null;
    const pairs=[...url.searchParams.entries()];
    if(pairs.length!==1||pairs[0][0]!=='selection')return null;
    const parsed=placementProvenanceQuery.safeParse({selection:pairs[0][1]});
    return parsed.success?parsed.data.selection:null;
  }catch{return null;}
}
async function readProjection(res:Response){
  const media=res.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase();
  if(res.status!==200||res.headers.has('Content-Range')||media!=='application/json'||
    res.headers.get('Cache-Control')?.trim().toLowerCase()!=='no-store'||!res.body){
    await res.body?.cancel().catch(()=>{});
    throw new Error('Incomplete promotion link');
  }
  const reader=res.body.getReader(),decoder=new TextDecoder('utf-8',{fatal:true});
  let data='',size=0,finished=false;
  try{
    for(;;){
      const part=await reader.read();
      if(part.done){finished=true;data+=decoder.decode();break;}
      size+=part.value.byteLength;
      if(size>512)throw new Error('Incomplete promotion link');
      data+=decoder.decode(part.value,{stream:true});
    }
  }finally{
    if(!finished)await reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
  // Reject duplicate keys, extra properties and noncanonical property spelling before parsing.
  if(!/^\s*\{\s*"promotionRecordedAt"\s*:\s*(null|"[^"\\]*")\s*\}\s*$/.test(data))
    throw new Error('Incomplete promotion link');
  return projection.parse(JSON.parse(data) as unknown);
}

// Takes only two already issued placement selections; never fetch the pasted URL or a catalogue.
export async function verifyKnownPromotionLink(deps:Dependencies,school:string,sourceTicket:string,targetLink:string):Promise<PromotionLinkResult>{
  try{
    if(await deps.requestOrigin()!==deps.origin())return unavailable;
    const token=await deps.currentToken();
    if(!token)return unavailable;
    const targetTicket=selectionFromLink(targetLink,school,deps.origin());
    if(!targetTicket)return unavailable;
    const sourceProof=await openPlacementProvenanceWithExpiry(deps.key(),token,school,sourceTicket);
    const targetProof=await openPlacementProvenanceWithExpiry(deps.key(),token,school,targetTicket);
    if(!sourceProof||!targetProof)return unavailable;
    const source=sourceProof.selection,target=targetProof.selection;
    if(source.student!==target.student||source.year===target.year)return unavailable;
    const current=async()=>{
      if(await deps.currentToken()!==token)return false;
      const matches=(await deps.memberships(token)).filter(item=>item.id===school);
      return matches.length===1&&canReadPlacementProvenance(matches[0].permissions)&&await deps.currentToken()===token;
    };
    if(!await current())return unavailable;
    const path='/api/v1/schools/'+source.school+'/academic-years/'+source.year+'/classes/'+source.cls+
      '/students/'+source.student+'/placement-provenance/promotion-link/'+target.year+'/'+target.cls;
    const observed=await readProjection(await deps.read(path,token));
    if(!await current()||!await openPlacementProvenanceWithExpiry(deps.key(),token,school,sourceTicket)||
      !await openPlacementProvenanceWithExpiry(deps.key(),token,school,targetTicket))return unavailable;
    const now=Date.now(),deadline=Math.min(now+60_000,sourceProof.expiresAt,targetProof.expiresAt);
    if(deadline<=now)return unavailable;
    return {kind:'observed',promotionRecordedAt:observed.promotionRecordedAt,deadline,remainingMs:deadline-now};
  }catch{return unavailable;}
}
