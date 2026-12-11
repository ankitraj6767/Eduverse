// TEST ONLY: fixed timetable and exact lesson plan state for a separate synthetic tenant.
export function createDatedLessonPlanFixture() {
  const school='f83a0000-0000-4000-8000-000000000001', year='f83a0000-0000-4000-8000-000000000002';
  const cls='f83a0000-0000-4000-8000-000000000003', term='f83a0000-0000-4000-8000-000000000004';
  const period='f83a0000-0000-4000-8000-000000000005', subject='f83a0000-0000-4000-8000-000000000006';
  const snapshotId='f83a0000-0000-4000-8000-000000000007';
  const lessonOn='2026-11-27',classLabel='Synthetic class',subjectLabel='Geometry';
  const dates={startsOn:'2026-10-01',endsOn:'2026-12-31'};
  const lessons='/academic-years/'+year+'/classes/'+cls+'/terms/'+term+'/timetable/'+period+'/lesson-plans/';
  let mode='off',closed=false,timezone='Asia/Kolkata',schoolToday=lessonOn,record=null,events=[],nextContextUnavailable=false;
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-dated-lessons',displayName:'Synthetic Dated Lessons School',
      permissions:['academics.read',...(mode==='reader'?['lesson_plans.read']:mode==='wrong-grant'?[]:
        mode==='outside-period'?['lesson_plans.assigned']:['lesson_plans.draft'])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','writer','reader','wrong-grant','outside-period'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset){closed=false;timezone='Asia/Kolkata';schoolToday=lessonOn;record=null;events=[];nextContextUnavailable=false;}
        if(typeof body.nextContextUnavailable==='boolean')nextContextUnavailable=body.nextContextUnavailable;
        if(typeof body.closed==='boolean')closed=body.closed;
        if(body.changeZone)timezone='Asia/Singapore';
        if(body.nextDay)schoolToday='2026-11-28';
        if(body.external&&record)record={...record,revision:record.revision+1,objective:'Changed in another review'};
      }
      return json(200,{events,record,schoolToday,timezone,nextContextUnavailable});
    },
    async handle({path,request,read,json,accessToken}){
      const base='/api/v1/schools/'+school;
      if(!path.pathname.startsWith(base+'/academic-years'))return false;
      const url=path.pathname.slice(base.length);
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      if(url==='/academic-years'){json(200,[{id:year,label:'Synthetic academic year',...dates}]);return true;}
      if(url==='/academic-years/'+year+'/classes'){json(200,[{id:cls,yearId:year,label:classLabel,section:'A'}]);return true;}
      if(url==='/academic-years/'+year+'/classes/'+cls+'/timetable-terms'){json(200,[{id:term,label:'Synthetic term',...dates}]);return true;}
      if(url==='/academic-years/'+year+'/classes/'+cls+'/terms/'+term+'/timetable'){
        json(200,[{id:period,subjectId:subject,subjectCode:'GEO',subjectLabel,weekday:5,startsAt:'09:00',endsAt:'10:00',room:null}]);return true;
      }
      if(!url.startsWith(lessons)){json(404,{});return true;}
      const tail=url.slice(lessons.length);
      const canRead=mode==='writer'||mode==='reader',canDraft=mode==='writer'&&!closed&&schoolToday===lessonOn;
      if(tail===lessonOn+'/context'){
        events.push({method:request.method,target:'context'});
        // Only an exact authorized context GET can consume this one-shot fixture fault.
        if(canRead&&request.method==='GET'&&nextContextUnavailable){
          nextContextUnavailable=false;
          json(503,{});return true;
        }
        json(canRead?200:404,canRead?{lessonOn,startsAt:'09:00',endsAt:'10:00',timezone,schoolToday,classLabel,subjectLabel,closed,canDraft}:{});
        return true;
      }
      if(!canRead||tail!==lessonOn){json(404,{});return true;}
      if(request.method==='GET'){
        events.push({method:'GET',target:'record'});
        json(record?200:404,record??{});return true;
      }
      if(request.method!=='PUT'){json(405,{});return true;}
      const body=JSON.parse(await read(request));
      events.push({method:'PUT',target:'record',body});
      if(closed){json(423,{});return true;}
      if(!canDraft){json(403,{});return true;}
      if(body.expectedRevision!==(record?.revision??0)||body.expectedSchoolDay!==schoolToday||body.expectedTimezone!==timezone){
        json(409,{});return true;
      }
      record={snapshotId,revision:(record?.revision??0)+1,lessonOn,plannedTimezone:timezone,
        objective:body.objective,activities:body.activities,wrapUp:body.wrapUp??null};
      json(200,{snapshotId,revision:record.revision});return true;
    },
  };
}
