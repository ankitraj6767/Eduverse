// TEST ONLY: synthetic staff categories and menu snapshots. No member routes.
const publisher='bda0b535-3670-4830-87f9-efe6c106b116';
const author='f619ddf3-c66e-4f17-9fc4-e2dae331a491';
const blindAuthor='c5675fe5-61a2-40e6-a430-fb2021545138';
const blindPublisher='84b8acf8-1f67-46eb-887c-d528a906a6e2';
const off='51b0f7bc-3a8d-4368-9ccc-edb14d8a4447';
const category='65bf68b5-45be-424f-980b-f788529bc787';
const initial='cfd89597-0897-4044-958c-38168b468eed';
const other='efb7aa2c-eb4b-47aa-ba0b-bb435a8a905f';
const created='36278839-78f9-4749-803b-4cb773b14b23';
const added='210a6953-99bc-461b-9ad9-54bfef4998c1';
const campuses=[publisher,author,blindAuthor,blindPublisher,off];
const timezone='Asia/Kolkata',schoolToday='2090-01-10',servingOn='2090-01-11';
const label='Fictional lunch';
const guidance='Enter food names only. Do not add prices, ordering details, personal information, or dietary, allergy, or health claims.';
const permissions=school=>({canRead:[publisher,author,off].includes(school),canConfigureCategories:school===publisher,
  canDraft:school===author||school===blindAuthor,canPublish:school===publisher||school===blindPublisher});
export function createStaffCanteenFixture(){
  const trace=[];
  const memberSchools=campuses.map((id,i)=>{
    const {canRead,canConfigureCategories,canDraft,canPublish}=permissions(id);
    return {id,slug:'fictional-canteen-'+i,displayName:'Fictional Canteen School '+i,permissions:[
      ...(canRead?['canteen.read']:[]),...(canConfigureCategories?['canteen.categories.manage']:[]),
      ...(canDraft?['canteen.menus.manage']:[]),...(canPublish?['canteen.menus.publish']:[]),
    ]};
  });
  const buckets=new Map(campuses.map(id=>[id,new Map([[category,{id:category,code:'LUNCH',label,enabled:true,revision:0}]])]));
  const menus=new Map(campuses.map(id=>[id,new Map([[initial,{id:initial,categoryLabel:label,servingOn,startsAt:'11:10',endsAt:'13:20',
    timezone,foods:['Fictional <b>soup</b>','Fictional bread'],state:'DRAFT',revision:0}],
    [other,{id:other,categoryLabel:label,servingOn:'2090-01-12',startsAt:'10:00',endsAt:'12:00',
      timezone:'Europe/London',foods:['Fictional rice'],state:'PUBLISHED',revision:3}]])]));
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/canteen\/(capabilities|categories(?:\/([0-9a-f-]+)(?:\/(context|menus(?:\/([0-9a-f-]+)(?:\/(actions|state))?)?))?)?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,op,categoryId,kind,id,action]=match,method=request.method,call={school,op,categoryId,kind,id,action,method};
    trace.push(call);
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(school===off)return reply(403,{});
    const caps=permissions(school),categories=buckets.get(school),parent=categories.get(categoryId),rows=menus.get(school);
    const page=items=>{
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??30);
      return [...items].filter(row=>row.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,limit);
    };
    if(op==='capabilities')return reply(200,{...caps,schoolToday,timezone,guidance});
    if(op==='categories'){
      if(method==='GET')return caps.canRead||caps.canConfigureCategories?reply(200,page(categories.values())):reply(403,{});
      if(!caps.canConfigureCategories)return reply(403,{});
      const body=JSON.parse(await read(request));call.body=body;
      if(categories.has(added))return reply(409,{});
      categories.set(added,{...body,id:added,enabled:true,revision:0});
      return reply(201,{id:added,revision:0});
    }
    if(!parent)return reply(404,{});
    if(kind==='context')return caps.canRead||caps.canConfigureCategories||caps.canDraft?
      reply(200,{id:parent.id,label:parent.label,enabled:parent.enabled}):reply(403,{});
    if(!kind&&method==='PUT'){
      if(!caps.canConfigureCategories)return reply(403,{});
      const body=JSON.parse(await read(request));call.body=body;
      if(body.expectedRevision!==parent.revision)return reply(409,{});
      const saved={...parent,label:body.label,enabled:body.enabled,revision:parent.revision+1};
      categories.set(categoryId,saved);
      return reply(200,{id:categoryId,revision:saved.revision});
    }
    const row=categoryId===category?rows.get(id):null;
    if(method==='GET'){
      if(!caps.canRead)return reply(403,{});
      if(!id)return reply(200,categoryId===category?page(rows.values()):[]);
      if(!row)return reply(404,{});
      if(action==='actions'){
        if(!caps.canDraft&&!caps.canPublish)return reply(403,{});
        const draft=row.state==='DRAFT';
        return reply(200,{canEdit:draft&&caps.canDraft,canPublish:draft&&caps.canPublish&&parent.enabled&&row.timezone===timezone,
          canAbandon:draft&&caps.canDraft,canWithdraw:row.state==='PUBLISHED'&&caps.canPublish});
      }
      return reply(200,row);
    }
    const input=JSON.parse(await read(request));call.body=input;
    const receipt=({id,state,revision})=>({id,state,revision});
    if(method==='POST'&&!id){
      if(!caps.canDraft)return reply(403,{});
      if(!parent.enabled||rows.has(created))return reply(409,{});
      const saved={id:created,categoryLabel:parent.label,timezone,state:'DRAFT',revision:0,...input};
      rows.set(created,saved);return reply(201,receipt(saved));
    }
    if(method!=='PUT'||!row)return reply(404,{});
    if(row.revision!==input.expectedRevision||row.state==='WITHDRAWN')return reply(409,{});
    if(action==='state'){
      if(input.state==='PUBLISHED'&&(!caps.canPublish||row.state!=='DRAFT'||!parent.enabled))return reply(409,{});
      if(input.state==='WITHDRAWN'&&!(row.state==='DRAFT'?caps.canDraft:caps.canPublish))return reply(403,{});
      const saved={...row,state:input.state,revision:row.revision+1,
        categoryLabel:input.state==='PUBLISHED'?parent.label:row.categoryLabel};
      rows.set(id,saved);return reply(200,receipt(saved));
    }
    if(!caps.canDraft||row.state!=='DRAFT')return reply(409,{});
    const saved={...row,startsAt:input.startsAt,endsAt:input.endsAt,foods:input.foods,timezone,revision:row.revision+1};
    rows.set(id,saved);return reply(200,receipt(saved));
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
