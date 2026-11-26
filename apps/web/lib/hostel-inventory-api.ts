import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {HOSTEL_PAGE,hostelCapabilities,hostelId,hostelKinds,hostelPathParts,hostelRecords,hostelScopeMatches,
  type HostelView,type HostelRecord} from './hostel-inventory-contracts';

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
