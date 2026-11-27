// TEST ONLY: synthetic private vocabulary; academic values remain unchanged.
const english='f3d30d67-d8cb-4995-a37c-1b2c6f8bed1a',fallback='bab49362-f891-440a-8e70-bc5acc124c61',
  off='cd7af69c-1f8b-4c1a-aa11-1b1fd42bb962',noGrant='f759c5f8-bed4-4603-9c13-3cc0befc8e24',
  localeChange='5dcacf2e-97c5-428b-91a2-a9f67b6f4e4d';
const year='6e86e327-dd64-4d67-93eb-49f2057bf087',classId='c8ced789-ec4f-443c-b1ec-413460579149';
const campuses=[english,fallback,off,noGrant,localeChange];
const defaultProfile={classTerm:'CLASS',sectionTerm:'SECTION'};
const savedProfile={classTerm:'COHORT',sectionTerm:'GROUP'};
const classes={CLASS:['Class','Classes'],GRADE:['Grade','Grades'],YEAR_GROUP:['Year group','Year groups'],COHORT:['Cohort','Cohorts']};
const sections={SECTION:['Section','Sections'],DIVISION:['Division','Divisions'],GROUP:['Group','Groups']};
const full=school=>school===english||school===localeChange;
export function createStaffTerminologyFixture(){
  const trace=[];
  const members=new Map(campuses.map(school=>[school,{revision:school===fallback?2:0,gets:0,
    schoolLocale:school===fallback?'hi-IN':'en-IN',profile:school===fallback?savedProfile:defaultProfile}]));
  const memberSchools=campuses.map((id,i)=>({id,slug:'fictional-terminology-'+i,displayName:'Fictional Vocabulary School '+i,
    permissions:['academics.read','academics.manage',...(full(id)?['staff_terminology.configure']:id!==noGrant?['staff_terminology.read']:[])],
  }));
  function view(row){
    const appliesToLocale=row.schoolLocale==='en-IN';
    const profile=appliesToLocale?row.profile:defaultProfile;
    const [classSingular,classPlural]=classes[profile.classTerm],[sectionSingular,sectionPlural]=sections[profile.sectionTerm];
    return {revision:row.revision,schoolLocale:row.schoolLocale,appliesToLocale,profile:row.profile,
      labels:{classSingular,classPlural,sectionSingular,sectionPlural}};
  }
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(staff-terminology|academic-years(?:\/([0-9a-f-]+)\/classes)?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,op,selectedYear]=match,method=request.method,call={school,op,method};trace.push(call);
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(op==='academic-years'&&method==='GET')return reply(200,[{id:year,label:'Fictional 2090',startsOn:'2090-01-01',endsOn:'2090-12-31'}]);
    if(selectedYear&&method==='GET')return selectedYear===year?reply(200,[{id:classId,yearId:year,label:'Fictional Room 5',section:'A'}]):reply(404,{});
    if(school===off||school===noGrant)return reply(403,{});
    const current=members.get(school);
    if(op==='staff-terminology'&&method==='GET'){
      if(school===localeChange&&++current.gets>=2)current.schoolLocale='hi-IN';
      return reply(200,view(current));
    }
    if(op==='staff-terminology'&&method==='PUT'){
      if(!full(school))return reply(403,{});
      const body=JSON.parse(await read(request));call.body=body;
      if(body.expectedRevision!==current.revision||body.expectedSchoolLocale!==current.schoolLocale)return reply(409,{});
      if(!Object.hasOwn(classes,body.classTerm)||!Object.hasOwn(sections,body.sectionTerm))return reply(400,{});
      if(body.classTerm!==current.profile.classTerm||body.sectionTerm!==current.profile.sectionTerm){
        current.profile={classTerm:body.classTerm,sectionTerm:body.sectionTerm};++current.revision;
      }
      return reply(200,view(current));
    }
    return reply(405,{});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
