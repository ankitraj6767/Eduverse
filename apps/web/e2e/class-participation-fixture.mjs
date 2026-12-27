// Test-only private positive participation projection for one distinct synthetic assigned class.
export function createClassParticipationFixture(){
  const school='0ebc1000-0000-4000-8000-000000000001',year='0ebc1000-0000-4000-8000-000000000002',
    classId='0ebc1000-0000-4000-8000-000000000003';
  const base='/api/v1/schools/'+school,cls=base+'/academic-years/'+year+'/classes/'+classId;
  const roster=Array.from({length:25},(_,i)=>({id:'0ebc1000-0000-4000-8000-'+String(i+100).padStart(12,'0'),
    studentNumber:'P-'+String(i+1).padStart(2,'0'),displayName:'Synthetic participation learner '+String(i+1)}));
  const target=roster[24],noStore={'Cache-Control':'no-store'};
  const today=()=>new Date().toISOString().slice(0,10);
  const modes=['absent','enabled','recorded','no-grant','assignment-revoked','malformed-marker','late-grant'];
  let mode='absent',events=[];
  const participationGrant=()=>mode!=='no-grant';
  return {
    get memberSchools(){return mode==='absent'?[]:[{id:school,slug:'exact-participation-fixture',displayName:'Synthetic Exact Activity School',
      permissions:['students.read','class_activities.read',...(participationGrant()?['class_activity_participation.read']:[])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(!modes.includes(body.mode))return json(400,{});
        mode=body.mode;
        if(body.reset)events=[];
      }
      return json(200,{today:today(),events});
    },
    async handle({path,request,json,accessToken}){
      const route=path.pathname;
      if(!route.startsWith(base+'/'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken){json(401,{});return true;}
      events.push({method:request.method,path:route,after:path.searchParams.get('after'),limit:path.searchParams.get('limit')});
      if(request.method!=='GET'){json(405,{});return true;}
      if(mode==='absent'){json(404,{});return true;}
      if(route===base+'/my-classes'){
        json(200,mode==='assignment-revoked'?[]:[{yearId:year,yearLabel:'Synthetic current year',startsOn:'1900-01-01',
          endsOn:'9999-12-31',classId,label:'Synthetic participation group',section:'A',attendanceAvailable:false,canMarkAttendance:false}],noStore);return true;
      }
      if(mode==='assignment-revoked'){json(404,{});return true;}
      if(route===cls+'/students'){
        const after=path.searchParams.get('after'),limit=path.searchParams.get('limit');
        if(!['','P-24'].includes(after)||limit!=='25'){json(400,{});return true;}
        json(200,roster.filter(row=>row.studentNumber>after).slice(0,25),noStore);return true;
      }
      if(!route.startsWith(cls+'/activity-log/')){json(404,{});return true;}
      const tail=route.slice((cls+'/activity-log/').length).split('/');
      if(tail.length===1&&/^\d{4}-\d{2}-\d{2}$/.test(tail[0])){
        json(200,{day:tail[0],timezone:'UTC',categories:['ART']},noStore);return true;
      }
      if(tail.length!==5||tail[0]!==today()||tail[1]!=='ART'||tail[2]!=='students'||tail[3]!==target.id||tail[4]!=='participation'){
        json(404,{});return true;
      }
      if(!participationGrant()){json(403,{});return true;}
      if(mode==='malformed-marker'){json(200,{recorded:false,unexpected:'private fixture extra'},noStore);return true;}
      if(mode==='late-grant'){
        mode='no-grant';json(200,{recorded:false},noStore);return true;
      }
      json(200,{recorded:mode==='recorded'},noStore);return true;
    },
  };
}
