// TEST ONLY: isolated institution-profile actor and exact reviewed metadata CAS.
const school='c1a3fe00-7201-4000-8000-000000000001';
const base='/api/v1/schools/'+school+'/',point=base+'institution-profile';
const cookie='fixture-institution-profile-observation';
const health='/health/institution-profile-observation';
const blank=()=>({schoolId:school,revision:0,institutionCategory:null,curriculumFramework:null});
const expected={expectedRevision:0,expectedInstitutionCategory:null,expectedCurriculumFramework:null,institutionCategory:'INTERNATIONAL',curriculumFramework:'IB'};
export function createInstitutionProfileObservationFixture(){
  const member=Object.freeze({token:'synthetic-institution-profile-'+crypto.randomUUID(),subject:'synthetic-institution-profile-observer'});
  let current=blank(),mode='normal',trace=[],pending=null,delivered=0;
  function selected(request){
    const values=(request.headers.cookie||'').split(/;\s*/).filter(part=>part.startsWith(cookie+'='));
    return values.length===0?false:values.length===1&&values[0]===cookie+'=enabled'?true:null;
  }
  function identity(wanted){return wanted===true?member:null;}
  async function route({path,request,response,read,json}){
    if(path.pathname===health){
      if(path.search){json(400,{});return true;}
      if(request.method==='POST'){
        let input;try{input=JSON.parse(await read(request));}catch{json(400,{});return true;}
        if(!input||Object.keys(input).length!==1||typeof input.operation!=='string'){json(400,{});return true;}
        switch(input.operation){
          case 'reset':
            if(pending){json(409,{});return true;}
            current=blank();mode='normal';trace=[];delivered=0;break;
          case 'release':
            if(!pending){json(409,{});return true;}
            pending();pending=null;mode='normal';break;
          case 'pause':
            if(pending||current.revision!==1){json(409,{});return true;}
            mode='pause';break;
          case 'revoke':case 'default-off':
            if(pending){json(409,{});return true;}
            mode=input.operation;break;
          default:json(400,{});return true;
        }
      }else if(request.method!=='GET'){json(405,{});return true;}
      json(200,{revision:current.revision,mode,pending:pending!==null,delivered,trace});return true;
    }
    const own=request.headers.authorization==='Bearer '+member.token;
    if(!own){
      if(path.pathname.startsWith(base)){json(403,{});return true;}
      return false;
    }
    response.setHeader('Cache-Control','no-store');
    if(path.search){json(400,{});return true;}
    if(path.pathname==='/api/v1/me/schools'){
      json(request.method==='GET'?200:405,request.method==='GET'?[{id:school,slug:'fixture-institution-profile',displayName:'Fixture Institution Profile School',
        permissions:mode==='revoke'?[]:['schools.profile.configure']}]:{});return true;
    }
    if(path.pathname===base+'workspace-appearance'&&request.method==='GET'){
      json(200,{schoolId:school,schemaVersion:1,accent:'#245EA8'});return true;
    }
    if(path.pathname!==point){json(404,{});return true;}
    const method=request.method;
    if(method==='GET'){
      trace.push({method});
      if(mode==='revoke'||mode==='default-off'){json(403,{});return true;}
      if(mode==='pause'){
        if(pending){json(409,{});return true;}
        const snapshot={...current};
        await new Promise(resolve=>{pending=resolve;});
        if(!response.destroyed){json(200,snapshot);delivered++;}
      }else json(200,current);
      return true;
    }
    if(method!=='PUT'){json(405,{});return true;}
    let body;try{body=JSON.parse(await read(request));}catch{json(400,{});return true;}
    trace.push({method,body});
    if(mode!=='normal'||current.revision!==0||!body||Object.keys(body).length!==Object.keys(expected).length||
      Object.entries(expected).some(([k,v])=>body[k]!==v)){json(409,{});return true;}
    current={schoolId:school,revision:1,institutionCategory:expected.institutionCategory,curriculumFramework:expected.curriculumFramework};
    // A real committed state with no usable HTTP receipt, not a fabricated success response.
    response.destroy();return true;
  }
  return {selected,identity,route};
}
