// Isolated synthetic positive participation recording fixture.
export function createClassParticipationRecordFixture(){
  const school='0ebc1100-0000-4000-8000-000000000001',year='0ebc1100-0000-4000-8000-000000000002',
    classId='0ebc1100-0000-4000-8000-000000000003',target={id:'0ebc1100-0000-4000-8000-000000000004',
      studentNumber:'R-01',displayName:'Synthetic record learner'};
  const base='/api/v1/schools/'+school,cls=base+'/academic-years/'+year+'/classes/'+classId;
  const noStore={'Cache-Control':'no-store'},today=()=>new Date().toISOString().slice(0,10);
  const modes=['absent','read-only','enabled','lost','late-record-grant'];
  let mode='absent',events=[],recorded=false;
  const canRecord=()=>['enabled','lost','late-record-grant'].includes(mode);
  return {
    get memberSchools(){return mode==='absent'?[]:[{id:school,slug:'positive-participation-fixture',displayName:'Synthetic Recording School',
      permissions:['students.read','class_activities.read','class_activity_participation.read',...(canRecord()?['class_activity_participation.record']:[])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(!modes.includes(body.mode))return json(400,{});
        mode=body.mode;
        if(body.reset){events=[];recorded=false;}
      }
      return json(200,{today:today(),events,recorded});
    },
    async handle({path,request,read,json,accessToken}){
      const route=path.pathname;
      if(!route.startsWith(base+'/'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken){json(401,{});return true;}
      if(mode==='absent'){json(404,{});return true;}
      events.push({method:request.method,path:route});
      if(route===base+'/my-classes'&&request.method==='GET'){
        json(200,[{yearId:year,yearLabel:'Synthetic current year',startsOn:'1900-01-01',endsOn:'9999-12-31',
          classId,label:'Synthetic record group',section:'A',attendanceAvailable:false,canMarkAttendance:false}],noStore);return true;
      }
      if(route===cls+'/students'&&request.method==='GET'){
        if(path.searchParams.get('after')!==''||path.searchParams.get('limit')!=='25'){json(400,{});return true;}
        json(200,[target],noStore);return true;
      }
      if(route===cls+'/activity-log/'+today()&&request.method==='GET'){
        json(200,{day:today(),timezone:'UTC',categories:['ART']},noStore);return true;
      }
      if(route!==cls+'/activity-log/'+today()+'/ART/students/'+target.id+'/participation'){json(404,{});return true;}
      if(request.method==='GET'){json(200,{recorded},noStore);return true;}
      if(request.method!=='PUT'){json(405,{});return true;}
      if(!canRecord()){json(403,{});return true;}
      let body;try{body=JSON.parse(await read(request));}catch{json(400,{});return true;}
      if(!body||Array.isArray(body)||typeof body!=='object'||Object.keys(body).length!==0){json(400,{});return true;}
      recorded=true;
      if(mode==='lost'){json(503,{},noStore);return true;}
      if(mode==='late-record-grant')mode='read-only';
      json(204,null,noStore);return true;
    },
  };
}
