// TEST ONLY: independent confidential respondent modes and boolean receipts.
const surveyAt=(n)=>'9466c052-ec4a-435e-90a3-'+String(n).padStart(12,'0');
const privacyNotice='Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const authorGuidance='Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.';
const firstSurvey=surveyAt(1);
const invitations=Array.from({length:25},(_,i)=>({id:surveyAt(i+1),title:'Synthetic staff survey '+String(i+1).padStart(2,'0')}));
const questions=[{prompt:'Preferred review period?',choices:['Shorter review','Longer review']},
  {prompt:'Preferred meeting length?',choices:['Shorter meeting','Longer meeting']}];
export function createMyStaffSurveyFixture({school,accessToken}){
  const tracePath='/health/my-staff-surveys';
  const calls=[];
  let mode=null,record=null,closed=false;
  const grants=()=>mode==='manage-only'?['surveys.manage']:['open','ambiguous'].includes(mode)?['surveys.respond']:[];
  async function health(request,read,json){
    if(request.method==='GET')return json(200,calls);
    if(request.method!=='POST')return json(405,{});
    const data=JSON.parse(await read(request));
    if(![null,'open','ambiguous','manage-only','off'].includes(data.mode))return json(400,{});
    mode=data.mode;
    if(data.reset){calls.length=0;record=null;closed=false;}
    return json(200,{mode});
  }
  async function api(path,request,read,json){
    if(mode===null)return false;
    const cap=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/staff-surveys\/capabilities$/);
    const exact=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-staff-surveys(?:\/([0-9a-f-]+)(?:\/(responses))?)?$/);
    if((cap??exact)?.[1]!==school)return false;
    const reply=(code,body={})=>{json(code,body);return true;};
    if(request.headers.authorization!=='Bearer '+accessToken()||mode==='off')return reply(403);
    if(cap)return reply(200,{canManage:mode==='manage-only',canRespond:mode!=='manage-only',canReadResults:false,privacyNotice,authorGuidance});
    if(mode==='manage-only')return reply(403);
    const [, , survey, submit]=exact;
    if(request.method==='GET'){
      if(!survey){
        calls.push({action:'list'});
        const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??'30');
        return reply(200,invitations.filter(({id})=>id>after&&(!closed||id!==firstSurvey)).slice(0,limit));
      }
      if(submit||!invitations.some(({id})=>id===survey))return reply(404);
      calls.push({action:'ballot'});
      const row=invitations.find(({id})=>id===survey);
      const ballotClosed=survey===firstSurvey&&closed;
      return reply(200,{...row,state:ballotClosed?'CLOSED':'OPEN',submitted:survey===firstSurvey&&!!record,
        questions:ballotClosed?[]:questions,privacyNotice,respondent:'confidential-fixture-staff-identity',picks:record?.picks});
    }
    if(request.method!=='POST'||!submit||survey!==firstSurvey)return reply(404);
    const input=JSON.parse(await read(request));
    calls.push({action:'submit',input});
    if(record)return JSON.stringify(record)===JSON.stringify(input)?reply(200,{submitted:true}):reply(409);
    if(closed)return reply(409);
    if(!/^[a-f0-9-]{36}$/.test(input.operationId??'')||JSON.stringify(input.picks)!=='[1,0]')return reply(400);
    record=input;
    if(mode==='ambiguous'){closed=true;return reply(503);}
    return reply(201,{submitted:true});
  }
  return {tracePath,health,api,grants};
}
