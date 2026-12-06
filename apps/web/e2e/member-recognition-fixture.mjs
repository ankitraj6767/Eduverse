// TEST ONLY: synthetic positively released records for exact self and verified child.
const id=(n)=>'fdaa2f4c-1464-4c38-b356-'+String(n).padStart(12,'0');
const syntheticSport='Synthetic relay personal-best award';
const rows=Array.from({length:25},(_,i)=>({
  id:id(i+1),kind:i===0?'TEAMWORK':i===1?'SPORT':'ACADEMIC',
  title:i===0?'Project contribution <strong>fixture</strong>':i===1?syntheticSport:'Synthetic academic recognition '+(i+1),
  recordedOn:'2026-11-26',releasedOn:'2026-11-27',author:'fixture-recognition-author',
}));
export function createMemberRecognitionFixture({school,child,studentToken,familyToken,studentActive,guardianActive}){
  const tracePath='/health/member-recognition';
  const calls=[];
  let mode=null;
  async function health(request,read,json){
    if(request.method==='GET')return json(200,calls);
    if(request.method!=='POST')return json(405,{});
    const input=JSON.parse(await read(request));
    if(![null,'on','off','withdrawn','revoked','partial-own-sport'].includes(input.mode))return json(400,{});
    mode=input.mode;
    if(input.reset)calls.length=0;
    return json(200,{mode});
  }
  async function api(path,request,json){
    if(mode===null)return false;
    const exact=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-recognition(?:\/(capabilities)|\/children\/([0-9a-f-]+)(?:\/([0-9a-f-]+))?|\/([0-9a-f-]+))?$/);
    if(exact?.[1]!==school)return false;
    const send=(status,body={})=>{json(status,body);return true;};
    if(request.method!=='GET')return send(405);
    const [, , capability, target, childRecord, selfRecord]=exact;
    const canReadSelf=request.headers.authorization==='Bearer '+studentToken()&&studentActive()&&mode!=='off';
    const canReadLinkedChildren=request.headers.authorization==='Bearer '+familyToken()&&guardianActive()&&!['off','revoked'].includes(mode);
    if(capability)return send(200,{canReadSelf,canReadLinkedChildren});
    if(target?(!canReadLinkedChildren||target!==child):!canReadSelf)return send(404);
    const record=childRecord??selfRecord;
    const current=rows.filter(({id:value})=>mode!=='withdrawn'||value!==id(1)).map((row)=>({...row,studentId:child}));
    if(record){
      calls.push({action:'detail',linked:!!target});
      const row=current.find(({id})=>id===record);
      if(!row)return send(404);
      if(mode==='partial-own-sport'&&!target&&record===id(2))return send(206,row);
      return send(200,row);
    }
    const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??'30');
    calls.push({action:'list',linked:!!target,after});
    return send(200,current.filter(({id})=>id>after).slice(0,limit));
  }
  return {tracePath,health,api};
}
