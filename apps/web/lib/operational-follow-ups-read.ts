import {STAFF_FOLLOWUPS_OWN,sameFollowUpClock,type FollowUpCapability} from './operational-follow-ups-contracts.ts';

const invalid=()=>Error('Incomplete own follow-up read.');
/** Bounded whole DTO parsing with the native exact no-store response contract. */
export async function boundedFollowUpJson(reply:Response,maximum=24*1024):Promise<unknown>{
  const mime=reply.headers.get('content-type')?.trim()??'';
  const length=reply.headers.get('content-length');
  const encoding=reply.headers.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||reply.headers.has('content-range')||
     reply.headers.get('cache-control')?.trim().toLowerCase()!=='no-store'||
     !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)||
     (length!==null&&(!/^\d{1,7}$/.test(length)||Number(length)>maximum))||!reply.body){
    void reply.body?.cancel().catch(()=>{});
    throw invalid();
  }
  const reader=reply.body.getReader(),decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  let bytes=0,raw='';
  try{
    for(;;){
      const next=await reader.read();
      if(next.done)break;
      bytes+=next.value.byteLength;
      if(bytes>maximum)throw invalid();
      raw+=decoder.decode(next.value,{stream:true});
    }
    if(length!==null&&(!encoding||encoding==='identity')&&Number(length)!==bytes)throw invalid();
    raw+=decoder.decode();
    const value:unknown=JSON.parse(raw);
    // Native capability/point replies are flat objects; list replies are arrays of flat objects.
    // JSON.parse has validated grammar, so quoted tokens cannot represent structural braces.
    const groups:(Set<string>|null)[]=[];
    let previous='';
    for(const [token] of raw.matchAll(/"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:]/g)){
      if(token==='{'||token==='['){
        if(groups.length>=2)throw invalid();
        groups.push(token==='{'?new Set():null);
      }else if(token==='}'||token===']'){
        groups.pop();
      }else if(token===':'){
        const keys=groups.at(-1);
        if(!keys||!previous.startsWith('"'))throw invalid();
        const name:string=JSON.parse(previous);
        if(keys.has(name))throw invalid();
        keys.add(name);
      }
      previous=token;
    }
    return value;
  }catch{throw invalid();}
  finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}

type OwnMembership={id:string;permissions:readonly string[]};
/** Last observation before rendering any private row. No retries or writes. */
export async function proveCurrentOwnFollowUpRead(token:string,school:string,basis:FollowUpCapability,checks:{
  session:()=>Promise<string|null>;
  memberships:(token:string)=>Promise<readonly OwnMembership[]>;
  capability:(token:string,school:string)=>Promise<FollowUpCapability>;
}):Promise<boolean>{
  try{
    if(await checks.session()!==token)return false;
    const rows=(await checks.memberships(token)).filter(row=>row.id===school);
    if(rows.length!==1||!rows[0].permissions.includes(STAFF_FOLLOWUPS_OWN))return false;
    if(!sameFollowUpClock(basis,await checks.capability(token,school)))return false;
    return await checks.session()===token;
  }catch{return false;}
}
