// Test-only setup guide admissions configuration evidence. No real records or mutations.
export function createAdmissionsSetupFixture(){
  const school='a3570000-0000-4000-8000-000000000001',peer='a3570000-0000-4000-8000-000000000002';
  const root='/api/v1/schools/',noStore={'Cache-Control':'no-store'};
  const pipeline={id:'a3570000-0000-4000-8000-000000000010',label:'Hidden setup pipeline label',createdAt:'2091-01-01T08:00:00Z'};
  const first={id:'a3570000-0000-4000-8000-000000000011',pipelineId:pipeline.id,formKey:'hidden-setup-form',
    title:'Hidden setup form title',guidance:'Hidden setup form guidance',
    questions:[{key:'private-question',label:'Hidden setup question',required:true,options:['Hidden setup choice A','Hidden setup choice B']}],
    enabled:true,revision:1};
  const second={...first,id:'a3570000-0000-4000-8000-000000000012',formKey:'hidden-setup-second',enabled:false,revision:0};
  const modes=['absent','active','uncached-form','malformed-form','late-grant','no-configure'];
  let mode='absent',events=[],served=new Set();
  const canConfigure=()=>mode!=='absent'&&mode!=='no-configure'&&!(mode==='late-grant'&&served.size===2);
  return {
    get memberSchools(){return mode==='absent'?[]:[
      {id:school,slug:'exact-admissions-setup-fixture',displayName:'Synthetic Admissions Setup School',
        permissions:['academics.manage',...(canConfigure()?['admissions.configure']:['admissions.read'])]},
      {id:peer,slug:'exact-admissions-setup-peer',displayName:'Synthetic Admissions Setup Peer',
        permissions:['academics.manage','admissions.read']},
    ];},
    async health(request,read,json){
      if(request.method==='POST'){
        let body;
        try{body=JSON.parse(await read(request));}catch{return json(400,{});}
        if(!body||!modes.includes(body.mode)||typeof body.reset!=='boolean')return json(400,{});
        mode=body.mode;
        if(body.reset){events=[];served=new Set();}
      }else if(request.method!=='GET')return json(405,{});
      return json(200,{events});
    },
    async handle({path,request,json,accessToken}){
      const route=path.pathname;
      if(![school,peer].some(id=>route===root+id||route.startsWith(root+id+'/')))return false;
      const respond=(status,body,headers=noStore)=>{
        events.push({method:request.method,path:route,query:path.search,status});
        json(status,body,headers);return true;
      };
      if(request.headers.authorization!=='Bearer '+accessToken)return respond(401,{});
      if(request.method!=='GET')return respond(405,{});
      if(path.search)return respond(400,{});
      if(mode==='absent')return respond(404,{});
      const isPipeline=route===root+school+'/admission-pipelines',isForms=route===root+school+'/admission-forms';
      if(route===root+peer+'/admission-pipelines'||route===root+peer+'/admission-forms')return respond(403,{});
      if(!isPipeline&&!isForms)return respond(404,{});
      if(!canConfigure())return respond(403,{});
      if(mode==='late-grant')served.add(route);
      if(isPipeline)return respond(200,[pipeline]);
      if(mode==='uncached-form')return respond(200,[first,second],{});
      if(mode==='malformed-form')return respond(200,[{...first,enabled:'yes'},second]);
      return respond(200,[first,second]);
    },
  };
}
