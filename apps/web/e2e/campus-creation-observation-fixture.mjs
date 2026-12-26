// Synthetic test-only campus observation tenant; never deploy this fixture.
// Dispatched only by the ordinary fixture after existing signed staff authentication.
export function createCampusCreationObservationFixture(){
  const school='0ebc2000-0000-4000-8000-000000000001',id='0ebc2000-0000-4000-8000-000000000002';
  const base='/api/v1/schools/'+school+'/campuses',observation=base+'/creation/observation';
  const proposal={code:'EXACT_CAMPUS',label:'Synthetic Observation Campus'};
  const modes=['absent','enabled','malformed','deny','late-deny','no-match'];
  let mode='absent',stored=null,events=[];
  const both=()=>mode!=='deny';
  const grants=()=>['campuses.directory.manage',...(both()?['campuses.directory.read']:[])];
  return {
    get memberSchools(){return mode==='absent'?[]:[{id:school,slug:'campus-creation-observation-test',
      displayName:'Synthetic Campus Observation School',permissions:grants()}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(!modes.includes(body.mode))return json(400,{});
        mode=body.mode;
        if(body.reset){stored=null;events=[];}
      }
      return json(200,{events});
    },
    async api(path,request,response,read,json){
      const route=path.pathname;
      if(route!==base&&!route.startsWith(base+'/'))return false;
      const call={method:request.method,path:route,query:path.search};events.push(call);
      const reply=(status,body)=>{response.setHeader('Cache-Control','no-store');json(status,body);return true;};
      if(mode==='absent')return reply(404,{});
      if(request.method==='GET'&&route===base+'/capabilities')return reply(200,{canRead:both(),canManage:true});
      if(request.method==='GET'&&route===base)return both()?reply(200,stored?[stored]:[]):reply(403,{});
      if(request.method==='GET'&&route===base+'/'+id)return both()&&stored?reply(200,stored):reply(404,{});
      if(request.method!=='POST'||(route!==base&&route!==observation))return reply(405,{});
      let input;
      try{input=JSON.parse(await read(request));}catch{return reply(400,{});}
      call.body=input;
      if(typeof input!=='object'||input===null||Object.keys(input).length!==2||
        input.code!==proposal.code||input.label!==proposal.label)return reply(400,{});
      if(route===base){
        if(stored)return reply(409,{});
        stored={id,...proposal,state:'ACTIVE',revision:0};
        // Commit the exact synthetic record, but the client receives only an ambiguous response.
        return reply(503,{});
      }
      if(!both())return reply(403,{});
      if(!stored||mode==='no-match')return reply(404,{});
      if(mode==='malformed')return reply(200,{id,revision:0,unexpected:'PRIVATE UNEXPECTED OBSERVATION'});
      if(mode==='late-deny'){mode='deny';return reply(200,{id,revision:0});}
      return reply(200,{id,revision:0});
    },
  };
}
