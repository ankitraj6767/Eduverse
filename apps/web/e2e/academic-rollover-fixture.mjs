// TEST ONLY: synthetic aggregate rollover, school metadata and exact-known diagnostics.
const guided='d27906c9-0b71-48d8-8897-c58e33f44da5';
const manual='057531d7-43ef-4ca1-9942-73c7d6b7fcf2';
const disabled='16f218be-b299-41e7-9ed9-ba1ba3a42a04';
const limited='bedbda10-5624-4e7e-b269-c1f0c3542494';
const noGrant='05a0b16b-28a9-45a4-8b67-d194bb591a8b';
const sourceYear='dad77867-fa0a-4bbc-b6c9-f2077fc7f2ab';
const sourceClass='ca0d2cc9-ff21-4c74-9a00-11d12cc660a8';
const targetYear='07e86f85-7d1b-450f-9cb7-7f6d3b46ae66';
const targetClass='1f138a85-fc1c-4682-a4c7-dd3cf0fcd731';
const known='c2014e67-d0ad-4fd2-8637-67cf918875cc';
const campuses=[guided,manual,disabled,limited,noGrant];
const source={yearId:sourceYear,yearLabel:'2090',startsOn:'2090-01-01',endsOn:'2090-12-31',
  classId:sourceClass,classLabel:'Fictional <b>Source</b>',section:'A'};
const target={yearId:targetYear,yearLabel:'2091',startsOn:'2091-01-01',endsOn:'2091-12-31',
  classId:targetClass,classLabel:'Fictional Target',section:'B'};
const counts={total:6,readyNewPlacement:2,readyExistingTargetPlacement:1,alreadyPromoted:1,
  otherPromotion:1,targetClassConflict:1,targetNotNextYear:0};
const now='2090-06-01',oldSnapshot='a'.repeat(64),newSnapshot='b'.repeat(64);
const yearDto=row=>({id:row.yearId,label:row.yearLabel,startsOn:row.startsOn,endsOn:row.endsOn});
const classDto=row=>({id:row.classId,yearId:row.yearId,label:row.classLabel,section:row.section});

export function createAcademicRolloverFixture(){
  let changed=false;
  const trace=[];
  const memberSchools=campuses.map((id,i)=>({id,slug:'fictional-academic-rollover-'+i,displayName:'Fictional Rollover School '+i,
    permissions:['students.read','academics.manage',...(id!==noGrant?['academic_rollover.preview']:[]),...(id===guided?['academics.read']:[])],
  }));
  async function api(path,request,response,_read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(students|academic-rollover\/capabilities|academic-years(?:\/([0-9a-f-]+)\/classes(?:\/([0-9a-f-]+)\/rollover-preview(?:\/students\/([0-9a-f-]+))?)?)?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,op,year,classId,student]=match,method=request.method;
    trace.push({school,op,year,classId,student,method,expected:path.searchParams.get('expectedSnapshot')});
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(method!=='GET')return reply(405,{});
    if(op==='students')return reply(200,[]);
    if(op==='academic-rollover/capabilities')return school===noGrant||school===disabled?reply(403,{}):reply(200,{enabled:true});
    if(op==='academic-years')return school===guided?reply(200,[yearDto(target),yearDto(source)]):reply(403,{});
    if(!classId){
      const row=year===sourceYear?source:year===targetYear?target:null;
      return school!==guided?reply(403,{}):row?reply(200,[classDto(row)]):reply(404,{});
    }
    if(school===disabled||school===noGrant)return reply(403,{});
    if(year!==sourceYear||classId!==sourceClass||path.searchParams.get('targetYearId')!==targetYear||path.searchParams.get('targetClassId')!==targetClass)
      return reply(404,{});
    if(school===limited)return reply(422,{});
    const snapshot=school===manual&&changed?newSnapshot:oldSnapshot;
    if(!student)return reply(200,{source,target,schoolToday:now,policy:'manual-next-year-v1',targetIsNextYear:true,snapshot,counts});
    if(student!==known)return reply(404,{});
    if(school===manual&&!changed){changed=true;return reply(409,{});}
    if(path.searchParams.get('expectedSnapshot')!==snapshot)return reply(409,{});
    return reply(200,{reason:'READY_EXISTING_TARGET_PLACEMENT',canUseManualPromotion:true,snapshot});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
