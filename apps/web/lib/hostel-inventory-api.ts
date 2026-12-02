import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {HOSTEL_PAGE,hostelBed,hostelCapabilities,hostelId,hostelKinds,hostelPathParts,hostelRecords,hostelScopeMatches,
  type HostelView,type HostelRecord,type HostelRoom} from './hostel-inventory-contracts';

const base=(school:string)=>'/api/v1/schools/'+hostelId.parse(school)+'/hostel';
function entry(school:string,parts:string[]){return base(school)+hostelPathParts.parse(parts).map((id,i)=>'/'+hostelKinds[i]+'s/'+id).join('');}
function visibility(includeInactive:boolean){return includeInactive?'?includeInactive=true':'';}
export async function hostelInventoryCapabilities(token:string,school:string){
  return hostelCapabilities.parse(await(await response(base(school)+'/inventory-capabilities',token)).json());
}
export async function listHostelInventory(token:string,school:string,parts:string[],view:HostelView):Promise<HostelRecord[]>{
  const kind=hostelKinds[parts.length];
  if(!kind)throw new Error('Unexpected hostel collection');
  const query=new URLSearchParams({limit:String(HOSTEL_PAGE+1),...(view.after?{after:hostelId.parse(view.after)}:{}),
    ...(view.includeInactive?{includeInactive:'true'}:{})});
  const rows=z.array(hostelRecords[kind]).max(HOSTEL_PAGE+1)
    .parse(await(await response(entry(school,parts)+'/'+kind+'s?'+query,token)).json());
  if(rows.some((row,i)=>!hostelScopeMatches(row,parts,view.includeInactive)||row.id<=(i?rows[i-1].id:view.after??'')))
    throw new Error('Unexpected hostel inventory scope');
  return rows;
}
export async function exactHostelInventory(token:string,school:string,parts:string[],includeInactive:boolean){
  const kind=hostelKinds[parts.length-1];
  if(!kind)throw new Error('Unexpected hostel record');
  const row=hostelRecords[kind].parse(await(await response(entry(school,parts)+visibility(includeInactive),token)).json());
  if(row.id!==parts.at(-1)||!hostelScopeMatches(row,parts,includeInactive))throw new Error('Unexpected hostel inventory identity');
  return row;
}
export class HostelCapacityUnavailable extends Error {}
export async function checkActiveHostelCapacity(token:string,school:string,path:[string,string],reviewed:HostelRoom){
  if(!reviewed.active||reviewed.id!==path[1]||reviewed.buildingId!==path[0])throw new HostelCapacityUnavailable();
  const result=await response(entry(school,path)+'/beds?limit=31',token);
  if(result.status!==200||result.headers.has('Content-Range')||
    !result.headers.get('Cache-Control')?.toLowerCase().split(',').some(value=>value.trim()==='no-store')||
    result.headers.get('Content-Type')?.split(';')[0]?.trim().toLowerCase()!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new HostelCapacityUnavailable();
  }
  const beds=z.array(hostelBed).max(30).safeParse(await result.json().catch(()=>null));
  if(!beds.success||beds.data.length>reviewed.capacity||
    beds.data.some((row,i)=>!hostelScopeMatches(row,path,false)||i>0&&row.id<=beds.data[i-1].id))
    throw new HostelCapacityUnavailable();
  const current=await exactHostelInventory(token,school,path,false);
  if(!('capacity' in current)||current.revision!==reviewed.revision||current.capacity!==reviewed.capacity)
    throw new HostelCapacityUnavailable();
  return {configured:reviewed.capacity,active:beds.data.length,remaining:reviewed.capacity-beds.data.length};
}
export async function writeHostelInventory(token:string,school:string,parts:string[],mode:'create'|'update',input:Record<string,string|number|boolean>){
  const create=mode==='create',kind=hostelKinds[parts.length-(create?0:1)];
  if(!kind)throw new Error('Unexpected hostel inventory write');
  const result=await response(entry(school,parts)+(create?'/'+kind+'s':''),token,input,create?'POST':'PUT');
  const row=hostelRecords[kind].parse(await result.json());
  if(result.status!==(create?201:200)||!hostelScopeMatches(row,parts,true)||
    (create?row.code!==input.code||!row.active||row.revision!==0:
      row.id!==parts.at(-1)||row.active!==input.active||row.revision!==Number(input.expectedRevision)+1)||
    ('label' in row&&row.label!==input.label)||('floorLabel' in row&&row.floorLabel!==input.floorLabel)||('capacity' in row&&row.capacity!==input.capacity))
    throw new Error('Hostel inventory change not confirmed');
  return row;
}
