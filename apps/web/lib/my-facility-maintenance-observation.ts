import { confirmMyMaintenance, myMaintenanceCaps, myMaintenanceItem, myMaintenanceReceipt,
  myMaintenanceUrl, maintenanceStateLabel } from './my-facility-maintenance-contracts.ts';
import { openMyMaintenanceWithExpiry, sealMyMaintenance } from './my-facility-maintenance-ticket.ts';
import { compareOwnMaintenanceStatus } from './my-facility-status-followup.ts';

export type MaintenanceObservation =
  {kind:'denied';message:string} |
  {kind:'observed';message:string;url:string;deadline:number;remainingMs:number};
const unavailable:MaintenanceObservation={kind:'denied',message:
  'The exact recorded report could not be verified. This does not establish that it was absent. Do not resend the report.'};
type Dependencies={
  origin:()=>string;
  requestOrigin:()=>Promise<string|null>;
  currentToken:()=>Promise<string|null>;
  key:()=>Uint8Array;
  memberships:(token:string)=>Promise<{id:string;permissions:readonly string[]}[]>;
  read:(path:string,token:string,body?:unknown,method?:'GET'|'POST')=>Promise<Response>;
};

const directives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
async function exactPrivate(r:Response,fields:readonly string[],max:number){
  const cache=r.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase())??[];
  const unique=new Set(cache),length=r.headers.get('content-length'),age=r.headers.get('age'),encoding=r.headers.get('content-encoding');
  const fail=()=>Error('Unverified recorded maintenance observation');
  if(r.status!==200||r.redirected||r.headers.has('content-range')||!unique.has('no-store')||cache.length!==unique.size||
     cache.some(v=>!directives.has(v))||(age!==null&&age!=='0')||(encoding!==null&&encoding.trim().toLowerCase()!=='identity')||
     (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))||
     !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(r.headers.get('content-type')?.trim()??'')){
    void r.body?.cancel().catch(()=>{});throw fail();
  }
  const reader=r.body?.getReader(),bytes=new Uint8Array(max);let size=0;
  try{
    if(!reader)throw fail();
    for(;;){const {done,value}=await reader.read();if(done)break;if(value.byteLength>max-size)throw fail();bytes.set(value,size);size+=value.byteLength;}
    if(length!==null&&Number(length)!==size)throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,size));
    const parsed:unknown=JSON.parse(raw);
    // All expected values are primitive; reject duplicate/escaped field names,
    // unknown keys and noncanonical raw numeric and ID representations.
    if(!parsed||typeof parsed!=='object'||Array.isArray(parsed)||
      Object.keys(parsed).length!==fields.length||
      fields.some(field=>!Object.hasOwn(parsed,field))||
      Object.values(parsed).some(v=>typeof v==='object'))throw fail();
    const seen=new Set<string>(),property=/[ \t\r\n]*:/y;
    for(const match of raw.matchAll(/"(?:[^"\\]|\\.)*"/gs)){
      property.lastIndex=match.index+match[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(match[0]);
      if(!fields.includes(name)||seen.has(name)||match[0]!==JSON.stringify(name))throw fail();
      seen.add(name);
      const value=raw.slice(property.lastIndex);
      if(name==='revision'&&!/^[ \t\r\n]*[0-3](?=[ \t\r\n]*[,}])/.test(value))throw fail();
      if(name==='id'&&!/^[ \t\r\n]*"[a-f0-9-]{36}"(?=[ \t\r\n]*[,}])/.test(value))throw fail();
    }
    if(seen.size!==fields.length)throw fail();
    return parsed;
  }finally{if(reader){await reader.cancel().catch(()=>{});reader.releaseLock();}}
}

const proofFields=['id','state','revision'] as const;
const pointFields=[...proofFields,'kind','summary','reportedAt','changedAt'] as const;
export async function verifyOwnMaintenanceObservation(deps:Dependencies,raw:unknown):Promise<MaintenanceObservation>{
  try{
    if(await deps.requestOrigin()!==deps.origin())return unavailable;
    const input=confirmMyMaintenance.safeParse(raw);
    if(!input.success)return unavailable;
    const {school,selection}=input.data;
    const token=await deps.currentToken();
    if(!token)return unavailable;
    const original=await openMyMaintenanceWithExpiry(deps.key(),token,school,selection);
    if(!original||original.selection.kind!=='review-report')return unavailable;
    const review=original.selection,base='/api/v1/schools/'+school+'/facilities';
    const own=base+'/categories/'+review.category+'/items/'+review.facility+'/maintenance/my-requests';
    const fresh=async()=>{
      if(await deps.currentToken()!==token||!await openMyMaintenanceWithExpiry(deps.key(),token,school,selection))return false;
      const rows=await deps.memberships(token);
      if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length)return false;
      const member=rows.filter(row=>row.id===school);
      if(member.length!==1||!member[0].permissions.includes('facilities.maintenance.report')||
        new Set(member[0].permissions).size!==member[0].permissions.length)return false;
      const caps=myMaintenanceCaps.parse(await exactPrivate(await deps.read(base+'/maintenance/capabilities',token),
        ['canReport','canRead','canManage'],512));
      return caps.canReport&&await deps.currentToken()===token&&
        !!await openMyMaintenanceWithExpiry(deps.key(),token,school,selection);
    };
    if(!await fresh())return unavailable;
    // Exactly this original operation and its original fields; never call the creation endpoint.
    const receipt=myMaintenanceReceipt.parse(await exactPrivate(await deps.read(own+'/recorded-observation',token,
      {kind:review.issue,summary:review.summary,operationId:review.operation},'POST'),proofFields,512));
    if(!await fresh())return unavailable;
    const row=myMaintenanceItem.parse(await exactPrivate(await deps.read(own+'/'+receipt.id,token),pointFields,2048));
    if(row.id!==receipt.id||row.kind!==review.issue||row.summary!==review.summary||
      row.state!==receipt.state||row.revision!==receipt.revision||compareOwnMaintenanceStatus(row,row)!=='unchanged')return unavailable;
    const url=myMaintenanceUrl(school,await sealMyMaintenance(deps.key(),token,school,
      {kind:'detail',category:review.category,facility:review.facility,request:receipt.id}));
    if(!await fresh())return unavailable;
    const now=Date.now(),deadline=Math.min(original.expiresAt,now+60_000);
    if(deadline<=now)return unavailable;
    return {kind:'observed',url,deadline,remainingMs:deadline-now,message:
      'A matching recorded report was observed. Status at the check: '+maintenanceStateLabel[row.state]+
      '. This is not a new submission or proof of physical repairs.'};
  }catch{return unavailable;}
}
