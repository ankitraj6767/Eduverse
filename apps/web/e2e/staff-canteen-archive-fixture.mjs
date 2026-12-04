// TEST ONLY. A separate ordinary synthetic OIDC staff reader with one immutable menu archive.
const marker='fixture-staff-canteen-archive=';
export const archiveSchool='363cd405-0f9a-499d-8f45-3a6ac6842a5a',archiveCategory='6e5ae19f-cdb5-407c-89ee-5f088a7aca13';
const menuId=n=>'564fab24-8794-4259-b55f-'+String(n).padStart(12,'0');
export const archiveCursor=menuId(20),archiveMenu=menuId(21),archiveDate='2091-04-06';
export const archiveTrace='/health/isolated-staff-canteen-archive';
export const archiveCookie=marker+'reader';
const root='/api/v1/schools/'+archiveSchool, canteen=root+'/canteen';
const category=canteen+'/categories/'+archiveCategory,menu=category+'/menus';
const label='Fictional Archive Lunch',timezone='Asia/Kolkata';
const caps={canRead:true,canConfigureCategories:false,canDraft:false,canPublish:false,schoolToday:archiveDate,
  timezone,guidance:'Fictional scheduled menus only.'};
const exactCategory={id:archiveCategory,label,enabled:true};
const withdrawn={id:archiveMenu,categoryLabel:label,servingOn:archiveDate,startsAt:'11:30',endsAt:'12:30',
  timezone,foods:['Fictional private menu content'],state:'WITHDRAWN',revision:2};
const rows=[...Array.from({length:20},(_,i)=>({...withdrawn,id:menuId(i+1),state:'PUBLISHED',revision:1,
  servingOn:new Date(Date.UTC(2091,2,i+1)).toISOString().slice(0,10)})),withdrawn];

export function createStaffCanteenArchiveFixture(){
  const member={subject:'synthetic-staff-canteen-archive',token:'synthetic-staff-canteen-archive-'+crypto.randomUUID()};
  const trace=[];
  function selected(request){
    const matches=(request.headers.cookie??'').split(/;\s*/).filter(value=>value.startsWith(marker));
    return matches.length===0?undefined:matches.length===1&&matches[0]===archiveCookie?true:null;
  }
  function route(path,request,response,json){
    const reply=(status,body)=>{response.setHeader('Cache-Control','no-store');json(status,body);return true;};
    if(path.pathname===archiveTrace)return request.method==='GET'?reply(200,trace):reply(405,{});
    if(request.headers.authorization!=='Bearer '+member.token){
      return path.pathname===root||path.pathname.startsWith(root+'/')?reply(403,{}):false;
    }
    if(!path.pathname.startsWith('/api/v1/'))return false;
    if(path.pathname==='/api/v1/me/schools')return request.method==='GET'
      ?reply(200,[{id:archiveSchool,slug:'fixture-staff-canteen-archive',displayName:'Fixture Canteen Archive School',permissions:['canteen.read']}])
      :reply(405,{});
    if(path.pathname!==root&&!path.pathname.startsWith(root+'/'))return reply(404,{});
    if(!path.pathname.startsWith(canteen+'/'))return reply(404,{});
    trace.push({method:request.method,path:path.pathname.slice(canteen.length),query:path.search});
    if(request.method!=='GET')return reply(405,{});
    if(path.pathname===canteen+'/capabilities'&&!path.search)return reply(200,caps);
    if(path.pathname===category+'/context'&&!path.search)return reply(200,exactCategory);
    if(path.pathname===menu+'/' + archiveMenu&&!path.search)return reply(200,withdrawn);
    if(path.pathname===menu){
      const after=path.searchParams.get('after');
      if(path.searchParams.get('limit')!=='21'||[...path.searchParams].length!==(after===null?1:2)||
        (after!==null&&after!==archiveCursor))return reply(400,{});
      return reply(200,after===null?rows:[withdrawn]);
    }
    if(path.pathname===menu+'/'+archiveMenu+'/archived-disposition'){
      const day=path.searchParams.get('day');
      if([...path.searchParams].length!==1||!/^\d{4}-\d{2}-\d{2}$/.test(day??''))return reply(400,{});
      if(day!==archiveDate)return reply(404,{});
      return reply(200,{schoolId:archiveSchool,categoryId:archiveCategory,menuId:archiveMenu,
        servingOn:archiveDate,revision:2,disposition:'PUBLISHED_THEN_WITHDRAWN'});
    }
    return reply(404,{});
  }
  return {selected,identity:flag=>flag===true?member:null,route};
}
