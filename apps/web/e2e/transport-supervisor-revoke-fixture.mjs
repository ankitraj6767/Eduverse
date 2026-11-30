// TEST ONLY: isolated exact route grant rows for the existing simulated OIDC staff actor.
const first={id:'74642f83-839e-4d46-8d20-7d3430fbd321',subject:'synthetic-reviewed-supervisor'};
const other={id:'bcca693b-22a4-4bc1-924b-94f5b30da3b1',subject:'synthetic-other-supervisor'};
const manage='transport.supervisors.manage';

export function createTransportSupervisorRevokeFixture(school,route){
  const base='/api/v1/schools/'+school+'/transport/routes/';
  let enabled=false,authorized=false,rows=[],putAttempts=0,otherMethods=0;
  return {
    get permission(){return enabled&&authorized?[manage]:[];},
    health(method,json){
      if(method==='PUT'){
        enabled=authorized=true;
        rows=[{...first,active:true},{...other,active:true}];
        putAttempts=otherMethods=0;
      }else if(method==='PATCH'&&enabled){
        authorized=false;
      }else if(method==='DELETE'){
        enabled=authorized=false;
        rows=[];
        putAttempts=otherMethods=0;
      }else if(method!=='GET')return json(405,{});
      return json(200,{
        putAttempts,otherMethods,
        selectedActive:rows[0]?.active===true,
        otherActive:rows[1]?.active===true,
      });
    },
    async api({path,request,response,read,json,accessToken}){
      if(!enabled||!path.pathname.startsWith(base))return false;
      const exact=path.pathname.slice(base.length).match(/^([0-9a-f-]+)\/supervisors(?:\/([0-9a-f-]+)\/revoke)?$/);
      if(!exact)return false;
      const [,scope,id]=exact;
      const reply=(status,body)=>{response.setHeader('Cache-Control','no-store');json(status,body);return true;};
      if(scope===route&&id&&request.method==='PUT')putAttempts++;
      if(request.headers.authorization!=='Bearer '+accessToken||!authorized)return reply(403,{});
      if(scope!==route)return reply(404,{});
      if(!id&&request.method==='GET'){
        const after=path.searchParams.get('after')??'';
        const limit=Number(path.searchParams.get('limit')??40);
        if(!Number.isInteger(limit)||limit<1||limit>100)return reply(400,{});
        return reply(200,rows.filter((grant)=>grant.active&&grant.id>after).slice(0,limit));
      }
      if(id&&request.method==='PUT'){
        const body=await read(request);
        if(body.length!==0)return reply(400,{});
        const grant=rows.find((item)=>item.id===id);
        if(!grant)return reply(404,{});
        // The real endpoint is idempotent. Count every attempt separately to
        // detect stale Web actions even when the mock's durable state is unchanged.
        grant.active=false;
        return reply(200,grant);
      }
      otherMethods++;
      return reply(405,{});
    },
  };
}
