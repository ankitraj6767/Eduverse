// Test only: exact authenticated staff-only API projection, no learner data.
export function createClassActivityFixture(){
  const school='cab10000-0000-4000-8000-000000000001',year='cab10000-0000-4000-8000-000000000002',classId='cab10000-0000-4000-8000-000000000003';
  const base='/api/v1/schools/'+school,cls=base+'/academic-years/'+year+'/classes/'+classId;
  let mode='absent', events=[], recorded=new Map();
  return {
    get memberSchools(){return mode==='absent'?[]:[{id:school,slug:'group-activity-test',displayName:'Synthetic Activity School',
      permissions:mode==='no-grant'?[]:['class_activities.read',...(mode==='read-only'?[]:['class_activities.record'])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(!['absent','enabled','off','malformed','read-only','no-grant','assignment-revoked','lost-write'].includes(body.mode))return json(400,{});
        mode=body.mode;
        if(body.reset){events=[];recorded=new Map();}
      }
      return json(200,{events});
    },
    async handle({path,request,read,json,accessToken}){
      const route=path.pathname;
      if(!route.startsWith(base+'/'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken){json(401,{});return true;}
      if(route===base+'/my-classes'){
        json(200, mode==='assignment-revoked'?[]:[{yearId:year,yearLabel:'Synthetic year',startsOn:'2025-01-01',endsOn:'2025-12-31',
          classId,label:'Synthetic group',section:'A',attendanceAvailable:false,canMarkAttendance:false}]);return true;
      }
      if(route===cls+'/students'){json(200,[]);return true;}
      if(!route.startsWith(cls+'/activity-log/'))return false;
      const [day,category]=route.slice((cls+'/activity-log/').length).split('/');
      events.push({method:request.method,day,category:category??null});
      if(mode==='off'||mode==='no-grant'){json(403,{});return true;}
      if(mode==='assignment-revoked'){json(404,{});return true;}
      if(request.method==='GET'){
        json(200,{day:mode==='malformed'?'2025-02-01':day,timezone:'Asia/Kolkata',categories:recorded.get(day)??[]},{'Cache-Control':'no-store'});
        return true;
      }
      if(request.method==='PUT'){
        if(mode==='read-only'){json(403,{});return true;}
        if(!['ART','GROUP_PLAY','MOVEMENT','MUSIC','OUTDOOR_PLAY','STORY_TIME'].includes(category)||
          request.headers['content-type']!=='application/json'||(await read(request))!=='{}'){json(400,{});return true;}
        recorded.set(day,[...new Set([...(recorded.get(day)??[]),category])].sort());
        if(mode==='lost-write'){json(503,{});return true;}
        json(204,null,{'Cache-Control':'no-store'});return true;
      }
      json(405,{});return true;
    },
  };
}
