// TEST ONLY: a synthetic exact selected learner, dated placement and authority flags.
export function createGraduationFixture() {
  const school='e6817667-bafa-4124-86ac-000000000001',learner='e6817667-bafa-4124-86ac-000000000002';
  const year='e6817667-bafa-4124-86ac-000000000003',cls='e6817667-bafa-4124-86ac-000000000004';
  const id='e6817667-bafa-4124-86ac-000000000005',past='e6817667-bafa-4124-86ac-000000000006';
  const source={academicYearId:year,classId:cls,academicYearLabel:'Synthetic academic year',classLabel:'Synthetic class',section:'A'};
  const day='2026-11-27';
  let today=day,timezone='Asia/Kolkata',mode='off',record=null,events=[];
  const canRead=()=>['author','releaser','reader'].includes(mode);
  const canDraft=()=>['author','drafter-only'].includes(mode);
  const canRelease=()=>['author','releaser'].includes(mode);
  const receipt=()=>({id:record.id,state:record.state,revision:record.revision});
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-graduation-campus',displayName:'Synthetic Graduation Campus',
      permissions:['students.read',...(mode==='disabled'||canDraft()?['academics.read','graduation.draft']:[]),
        ...(canRead()?['graduation.read']:[]),...(canRelease()?['academics.read','graduation.release']:[])].filter((grant,i,all)=>all.indexOf(grant)===i)}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','author','reader','releaser','drafter-only','disabled'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset){record=null;events=[];today=day;timezone='Asia/Kolkata';}
        if(body.changeZone)timezone='Asia/Singapore';
        if(body.nextDay)today='2026-11-28';
      }
      return json(200,{record,events,mode,today,timezone});
    },
    async handle({path,request,read,json,accessToken}){
      const base='/api/v1/schools/'+school;
      if(!path.pathname.startsWith(base+'/'))return false;
      const route=path.pathname.slice(base.length);
      if(route!=='/graduation/capabilities'&&!route.startsWith('/students/'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      if(route==='/graduation/capabilities'){
        json(mode==='disabled'?403:200,{canRead:canRead(),canDraft:canDraft(),canRelease:canRelease(),schoolToday:today});return true;
      }
      const stem='/students/'+learner;
      if(route!==stem&&!route.startsWith(stem+'/')){json(404,{});return true;}
      const sub=route.slice(stem.length);
      if(!sub){json(200,{id:learner,displayName:'DO NOT REPEAT SYNTHETIC LEARNER',studentNumber:'NO-NUMBER-EXPORT',revision:0});return true;}
      if(sub==='/placements'){
        events.push({method:request.method,target:'placements'});
        if(!canDraft()){json(403,{});return true;}
        json(200,[
          {yearId:year,yearLabel:source.academicYearLabel,startsOn:'2026-07-01',endsOn:'2027-06-01',classId:cls,classLabel:source.classLabel,section:source.section},
          {yearId:past,yearLabel:'Old synthetic year',startsOn:'2025-07-01',endsOn:'2026-06-01',classId:cls,classLabel:'Old synthetic class',section:'B'},
        ]);return true;
      }
      if(sub==='/graduation/context'){
        events.push({method:request.method,target:'context'});
        if(!canDraft()){json(403,{});return true;}
        if(path.searchParams.get('academicYearId')!==year||path.searchParams.get('classId')!==cls){json(404,{});return true;}
        json(200,{...source,schoolToday:today,timezone});return true;
      }
      if(sub==='/graduation'){
        events.push({method:request.method,target:'current'});
        if(request.method==='GET'){json(!canRead()?403:!record||record.state==='CANCELLED'?404:200,!canRead()?{}:record??{});return true;}
        if(!canDraft()||request.method!=='POST'){json(403,{});return true;}
        const body=JSON.parse(await read(request));
        events.at(-1).body=body;
        if(record?.state!=='CANCELLED'&&record){json(409,{});return true;}
        if(Object.keys(body).length!==4||body.academicYearId!==year||body.classId!==cls||body.expectedSchoolDay!==today||body.expectedTimezone!==timezone){
          json(409,{});return true;
        }
        record={id,...source,draftedOn:today,releasedOn:null,state:'DRAFT',revision:1};
        json(201,receipt());return true;
      }
      const exact='/graduation/'+id;
      if(!record||!(sub===exact||sub.startsWith(exact+'/'))){json(404,{});return true;}
      const operation=sub.slice(exact.length+1);
      if(!operation){
        events.push({method:request.method,target:'record'});
        json(canRead()?200:403,canRead()?record:{});return true;
      }
      if(operation==='actions'){
        events.push({method:request.method,target:'actions'});
        if(!canRead()||(!canDraft()&&!canRelease())){json(403,{});return true;}
        const allowedRelease=record.state==='DRAFT'&&mode==='releaser';
        json(200,{canRelease:allowedRelease,canCancel:record.state==='DRAFT',
          schoolToday:allowedRelease?today:null,timezone:allowedRelease?timezone:null});return true;
      }
      const body=JSON.parse(await read(request));
      events.push({method:request.method,target:operation,body});
      if(record.state!=='DRAFT'||body.expectedRevision!==1){json(409,{});return true;}
      if(operation==='release'){
        if(mode!=='releaser'||Object.keys(body).length!==3||body.expectedSchoolDay!==today||body.expectedTimezone!==timezone){json(409,{});return true;}
        record={...record,state:'RELEASED',revision:2,releasedOn:today};
      }else if(operation==='cancel'){
        if(!(canDraft()||canRelease())||Object.keys(body).length!==1){json(409,{});return true;}
        record={...record,state:'CANCELLED',revision:2};
      }else{json(404,{});return true;}
      json(200,receipt());return true;
    }
  };
}
