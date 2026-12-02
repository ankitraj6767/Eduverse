// TEST ONLY: synthetic member menu snapshots; never imported by the deployed app.
const id=(n)=>'8ba7ff52-97db-49dc-abdb-'+String(n).padStart(12,'0');
const disclaimer='Published menu information only. Contact the school for ingredient questions; not allergy or dietary guidance.';
const today='2026-11-27';
const rows=Array.from({length:25},(_,i)=>({
  id:id(i+1),categoryLabel:'Synthetic lunch '+String(i+1).padStart(2,'0'),servingOn:today,startsAt:'11:05',endsAt:'12:35',
  timezone:'Asia/Kolkata',foods:i===0?['Steamed rice <b>fixture</b>','Beans']:['Rice'],disclaimer,price:'fixture-price-private',
}));
export function createMemberCanteenFixture({school,accessToken,studentToken,familyToken}){
  const tracePath='/health/member-canteen';
  const calls=[];
  let mode=null;
  async function health(request,read,json){
    if(request.method==='GET')return json(200,calls);
    if(request.method!=='POST')return json(405,{});
    const input=JSON.parse(await read(request));
    if(![null,'on','off','withdrawn'].includes(input.mode))return json(400,{});
    mode=input.mode;
    if(input.reset)calls.length=0;
    return json(200,{mode});
  }
  async function api(path,request,json,wireResponse){
    if(mode===null)return false;
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-canteen\/(capabilities|menus)(?:\/([0-9a-f-]+))?$/);
    if(match?.[1]!==school)return false;
    const response=(status,body={})=>{
      wireResponse.setHeader('Cache-Control','no-store');
      json(status,body);return true;
    };
    const bearer=request.headers.authorization;
    if(![accessToken(),studentToken(),familyToken()].some((token)=>bearer==='Bearer '+token))return response(403);
    if(request.method!=='GET')return response(405);
    if(match[2]==='capabilities')return response(200,{enabled:mode!=='off',schoolToday:mode==='off'?null:today,disclaimer});
    if(mode==='off')return response(403);
    const exact=match[3];
    const available=rows.filter((row)=>mode!=='withdrawn'||row.id!==id(1));
    if(exact){
      calls.push({action:'detail'});
      const row=available.find((row)=>row.id===exact);
      return row?response(200,row):response(404);
    }
    const from=path.searchParams.get('from'),to=path.searchParams.get('to'),after=path.searchParams.get('after')??'';
    const limit=Number(path.searchParams.get('limit')??'30');
    calls.push({action:'list',from,to,after});
    if(!from||!to||from<'2026-10-28'||to>'2027-02-25'||from>to||Date.parse(to)-Date.parse(from)>30*86_400_000)return response(400);
    return response(200,available.filter((row)=>row.servingOn>=from&&row.servingOn<=to&&row.id>after).slice(0,limit));
  }
  return {tracePath,health,api};
}
