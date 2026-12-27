// Isolated synthetic own-assigned conference schedule; never a booking or provider action.
export function createOwnConferenceScheduleFixture(){
  const uid=n=>'b9fd1900-0000-4000-8000-'+String(n).padStart(12,'0'),
    school=uid(1),peer=uid(2),year=uid(3),cls=uid(4),root='/api/v1/schools/',
    prefix=root+school,own=prefix+'/academic-years/'+year+'/classes/'+cls+'/my-conference-slots';
  const noStore={'Cache-Control':'no-store'},assignedGrant='conferences.slots.assigned',manager='conferences.slots.manage';
  const group={yearId:year,classId:cls,yearLabel:'Synthetic conference year',label:'Synthetic own conference class',
    section:'A',startsOn:'2028-01-01',endsOn:'2028-12-31',attendanceAvailable:false,canMarkAttendance:false};
  const clock=minutes=>String(Math.floor(minutes/60)).padStart(2,'0')+':'+String(minutes%60).padStart(2,'0');
  const rows=Array.from({length:21},(_,i)=>({id:uid(100+i),label:'Hidden synthetic slot label',
    facilitatorLabel:'Hidden synthetic facilitator label',startsAt:'2028-02-29T'+clock(600+30*i)+':00+05:30',
    endsAt:'2028-02-29T'+clock(620+30*i)+':00+05:30',timezone:'Asia/Kolkata',
    state:i===2?'CANCELLED':'OPEN',revision:i===2?1:0,reserved:i===1}));
  const modes=['absent','active','manager-only','no-assignment','module-off','late-grant','malformed','uncached','empty'];
  let mode='absent',events=[],revoked=false;
  const authorized=()=>mode!=='absent'&&mode!=='manager-only'&&!revoked;
  return {
    get memberSchools(){
      return mode==='absent'?[]:[
        {id:school,slug:'own-conference-schedule-fixture',displayName:'Synthetic Own Conference School',
          permissions:authorized()?[assignedGrant,manager]:[manager]},
        {id:peer,slug:'own-conference-schedule-peer',displayName:'Synthetic Own Conference Peer',permissions:[manager]},
      ];
    },
    async health(request,read,json){
      if(request.method==='POST'){
        let body;try{body=JSON.parse(await read(request));}catch{return json(400,{});}
        if(!body||!modes.includes(body.mode)||typeof body.reset!=='boolean')return json(400,{});
        mode=body.mode;if(body.reset){events=[];revoked=false;}
      }else if(request.method!=='GET')return json(405,{});
      return json(200,{events});
    },
    async handle({path,request,json,accessToken}){
      const route=path.pathname;
      if(![school,peer].some(id=>route===root+id||route.startsWith(root+id+'/')))return false;
      const reply=(status,body,headers=noStore)=>{
        events.push({method:request.method,path:route,query:path.search,status});
        json(status,body,headers);return true;
      };
      if(request.headers.authorization!=='Bearer '+accessToken)return reply(401,{});
      if(request.method!=='GET')return reply(405,{});
      if(mode==='absent')return reply(404,{});
      if(route===prefix+'/my-classes'&&!path.search)return reply(200,mode==='no-assignment'?[]:[group]);
      if(route===prefix+'/conference-capabilities'&&!path.search){
        return mode==='module-off'?reply(403,{}):reply(200,{canPlanForOthers:true,timezone:'Asia/Kolkata'});
      }
      if(route!==own)return reply(404,{});
      if(!authorized()||['no-assignment','module-off'].includes(mode))return reply(403,{});
      if(path.search!=='?limit=21'&&path.search!=='?limit=21&after='+uid(119))return reply(400,{});
      if(mode==='late-grant')revoked=true;
      if(mode==='malformed')return reply(200,[{...rows[0],unexpected:'Hidden synthetic malformed field'}]);
      if(mode==='uncached')return reply(200,[rows[0]],{});
      if(mode==='empty')return reply(200,[]);
      return reply(200,path.searchParams.has('after')?[rows[20]]:rows);
    },
  };
}
