// TEST ONLY: a dedicated synthetic academic staff membership and exact class agenda.
export function createClassAgendaFixture() {
  const school='f84a0000-0000-4000-8000-000000000001',year='f84a0000-0000-4000-8000-000000000002';
  const cls='f84a0000-0000-4000-8000-000000000003',shared='f84a0000-0000-4000-8000-000000000004';
  const startsOn='2026-10-01',endsOn='2026-12-31',base='/api/v1/schools/'+school;
  const term={id:'f84a0000-0000-4000-8000-000000000005',label:'Synthetic autumn term',startsOn:'2026-10-01',endsOn:'2026-11-30'};
  const period={id:'f84a0000-0000-4000-8000-000000000006',subjectId:'f84a0000-0000-4000-8000-000000000007',
    subjectCode:'ART',subjectLabel:'Synthetic art',weekday:5,startsAt:'08:00',endsAt:'08:45',room:null};
  const overlap={id:shared,title:'Assessment briefing',kind:'EVENT',startsOn:'2026-11-20',endsOn:'2026-11-29'};
  const exam={id:shared,title:'Assessment briefing',examOn:'2026-11-27',startsAt:'09:05',endsAt:'10:20'};
  let mode='off',events=[];
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-class-agenda',displayName:'Synthetic Class Agenda School',
      permissions:[...(mode==='wrong-grant'?[]:['academics.read']),'calendar.read','exams.read']}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','visible','partial','invalid','truncated','wrong-grant'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset)events=[];
      }
      return json(200,{events,mode});
    },
    async handle({path,request,json,accessToken}){
      if(!path.pathname.startsWith(base+'/academic-years'))return false;
      const route=path.pathname.slice(base.length);
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'||mode==='wrong-grant'){json(403,{});return true;}
      if(route==='/academic-years'&&request.method==='GET'){
        json(200,[{id:year,label:'Synthetic agenda year',startsOn,endsOn}]);return true;
      }
      if(route==='/academic-years/'+year+'/classes'&&request.method==='GET'){
        json(200,[{id:cls,yearId:year,label:'Synthetic agenda class',section:'A'}]);return true;
      }
      const classPath='/academic-years/'+year+'/classes/'+cls;
      if(route===classPath+'/timetable-terms'&&request.method==='GET'){
        json(200,[term]);return true;
      }
      if(route===classPath+'/terms/'+term.id+'/timetable'&&request.method==='GET'){
        json(200,[period]);return true;
      }
      if(route!==classPath+'/agenda'){json(404,{});return true;}
      const from=path.searchParams.get('from'),to=path.searchParams.get('to');
      events.push({method:request.method,from,to});
      if(request.method!=='GET'){json(405,{});return true;}
      if(!from||!to||from<startsOn||to>endsOn||to<from||(Date.parse(to)-Date.parse(from))/86_400_000>30){json(400,{});return true;}
      const result={from,to,timezone:'Asia/Kolkata',calendar:null,exams:null};
      if(mode==='partial'){
        result.exams={items:[],truncated:false};
      }else if(mode==='truncated'){
        result.calendar={items:Array.from({length:50},(_,i)=>({id:'f84a0000-0000-4000-8000-'+String(i+100).padStart(12,'0'),
          title:'Authorized event '+(i+1),kind:'EVENT',startsOn:from,endsOn:from})),truncated:true};
        result.exams={items:[],truncated:false};
      }else{
        const visibleOverlap={items:overlap.startsOn<=to&&overlap.endsOn>=from?[overlap]:[],truncated:false};
        result.calendar=mode==='invalid' ? {...visibleOverlap,items:[{...overlap,room:'DO NOT DISPLAY SYNTHETIC ROOM'}]} : visibleOverlap;
        result.exams={items:exam.examOn>=from&&exam.examOn<=to?[exam]:[],truncated:false};
      }
      json(200,result);return true;
    },
  };
}
