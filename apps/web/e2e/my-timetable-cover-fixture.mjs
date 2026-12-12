// TEST ONLY: own timetable profile and confirmed cover, kept apart from staff administration.
const id=(n)=>'770d154f-abbc-4fd5-b908-'+String(n).padStart(12,'0');
const day='2026-11-27';
const timezone='Asia/Kolkata';
const rows=Array.from({length:25},(_,i)=>({
  id:id(i+1),yearId:id(51),classId:id(52),termId:id(53),periodId:id(54),coverOn:day,startsAt:'08:35',endsAt:'09:20',timezone,
  subjectLabel:'Synthetic mathematics '+String(i+1).padStart(2,'0'),classLabel:'Synthetic assigned class',
  leaveReason:'fixture-cover-private-reason',
}));
export function createOwnTimetableCoverFixture({school,accessToken}){
  const tracePath='/health/my-timetable-cover';
  const calls=[];
  let mode=null,enabled=false,exists=false,strict=false,pointMode='ok',nextOverlay=null;
  const grants=()=>mode==='on'?['timetable_substitutions.cover']:mode==='staff-only'?['timetable_substitutions.read']:[];
  const profile=()=>({id:exists?id(101):null,label:exists?'fixture-cover-profile-person':null,enabled});
  async function health(request,read,json){
    if(request.method==='GET')return json(200,calls);
    if(request.method!=='POST')return json(405,{});
    const input=JSON.parse(await read(request));
    if(![null,'on','staff-only','off'].includes(input.mode))return json(400,{});
    mode=input.mode;
    if(input.reset||mode===null){if(input.reset)calls.length=0;exists=false;enabled=false;strict=false;pointMode='ok';nextOverlay=null;}
    if(typeof input.strict==='boolean')strict=input.strict;
    if(['ok','range','partial','absent','mismatch','legacy'].includes(input.pointMode))pointMode=input.pointMode;
    if(['partial','ranged','unavailable','denied'].includes(input.nextOverlay))nextOverlay=input.nextOverlay;
    if(typeof input.enabled==='boolean'){enabled=input.enabled;if(enabled)exists=true;}
    return json(200,{mode});
  }
  async function api(path,request,read,json,response){
    if(mode===null)return false;
    const cap=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/timetable-substitutions\/capabilities$/);
    const own=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-timetable-substitutions(?:\/(profile))?$/);
    const selected=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-timetable-substitutions\/occurrences\/([0-9a-f-]+)\/([0-9a-f-]+)\/([0-9a-f-]+)\/([0-9a-f-]+)\/(\d{4}-\d{2}-\d{2})\/([0-9a-f-]+)$/);
    if((cap??own??selected)?.[1]!==school)return false;
    const reply=(status,body={})=>{
      if(strict)response?.setHeader('Cache-Control','no-store');
      json(status,body);return true;
    };
    if(request.headers.authorization!=='Bearer '+accessToken()||mode==='off')return reply(403);
    if(cap)return reply(200,{canRead:mode==='staff-only',canDraft:false,canPublish:false,canCover:mode==='on',schoolToday:day,timezone});
    if(mode!=='on')return reply(403);
    if(selected){
      if(request.method!=='GET'||path.search)return reply(405);
      const [, ,yearId,classId,termId,periodId,coverOn,id]=selected;
      calls.push({action:'point',yearId,classId,termId,periodId,coverOn,id});
      const exact=rows.find((r)=>r.id===id&&r.yearId===yearId&&r.classId===classId&&r.termId===termId&&r.periodId===periodId&&r.coverOn===coverOn);
      if(!exact||!enabled||pointMode==='absent')return reply(404);
      const {leaveReason:_private,...projection}=exact;
      if(pointMode==='range')response?.setHeader('Content-Range','bytes 0-4/8');
      if(pointMode==='partial')return reply(206,projection);
      if(pointMode==='mismatch')return reply(200,{...projection,id:rows[0].id});
      return reply(200,projection);
    }
    if(own[2]){
      if(request.method==='GET'){calls.push({action:'profile'});return reply(200,profile());}
      if(request.method!=='PUT')return reply(405);
      const input=JSON.parse(await read(request));calls.push({action:'write',input});
      if(typeof input.enabled!=='boolean'||Object.keys(input).length!==1)return reply(400);
      enabled=input.enabled;exists=true;
      return reply(200,profile());
    }
    if(request.method!=='GET')return reply(405);
    const from=path.searchParams.get('from'),to=path.searchParams.get('to'),after=path.searchParams.get('after')??'';
    const limit=Number(path.searchParams.get('limit')??'30');
    calls.push({action:'overlay',from,to,after});
    if(!from||!to||from<'2026-10-28'||to>'2026-12-27'||from>to||Date.parse(to)-Date.parse(from)>30*86_400_000)return reply(400);
    response?.setHeader('Cache-Control','no-store');
    if(after&&nextOverlay){
      const problem=nextOverlay;
      nextOverlay=null;
      if(problem==='partial')return reply(206,[]);
      if(problem==='unavailable')return reply(503);
      if(problem==='denied')return reply(403);
      response?.setHeader('Content-Range','bytes 0-1/4');
      return reply(200,[]);
    }
    const matching=enabled?rows.filter((row)=>row.id>after&&row.coverOn>=from&&row.coverOn<=to).slice(0,limit):[];
    if(!strict||pointMode==='legacy')return reply(200,matching);
    return reply(200,matching.map(({leaveReason:_private,...projection})=>projection));
  }
  return {tracePath,health,api,grants};
}
